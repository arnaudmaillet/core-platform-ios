import CoreModels
import CoreNavigation
import Transitions
import CoreStorage
import DesignSystem
import EntityStore
import FeedInterface
import PlaceInterface
import HeroPage
import LaunchArguments
import MediaCore
import MediaPlayback
import PostGrid
import PostSurfaces
import ShareSheet
import UIKit

/// A PLACE's page, opened from a shared place link (#985).
///
/// The page is a PROFILE's (the hero page, #1656 — the owner 2026-10-23):
/// - a band card wearing the place's TOP media post (highest engagement — the
///   same ranking the Gallery leads with, so banner, pin face and first tile
///   are one post) — or, with none, exactly what a bannerless profile shows;
/// - the flag where a profile's avatar stands, the name over its region, and
///   its aggregated LIKES — likes, not views (product call, 2026-09-30). No
///   bio, no edit — a place is not an account;
/// - ONE page under the metrics, For You's own layout (the owner,
///   2026-10-16 — the Activity/Discover pair and its strip are gone): a
///   **Popular** row of cards (For You's Following row — the place's most
///   liked posts), then **Recent** (For You's list — cards with mosaic
///   stretches and their "View all", ordered by a light For You rule rather
///   than strictly by date: `recent`). Each title pushes its screen.
/// Under the identity, the profile's tray: "Add to Map Favourites" (#2703)
/// and its QR code; the balance keeps the top-right slot.
///
/// An ordinary navigation citizen — tab bar visible, the native back swipe —
/// that says where a post opened from one of its own tiles or cards closes
/// (`CardCloseLanding`). The map's route that put it under a cluster's feed,
/// with its flight home to the marker, went with #2689 and #2700.
final class PlaceProfileViewController: HeroPageViewController<PlaceProfileTab> {
    /// The page: For You's own list (`.discover` — cards and mosaic
    /// stretches) over the place's posts in the `recent` order, led by
    /// `lead`. Not a bespoke list: a place's activity is posts, and a viewer
    /// who reads them as For You's cards must read them as the same cards
    /// here.
    private let activityPage: PostGridPageView
    /// The page's warm of its visible posts' first comments (#2002).
    var postOpenWarm: PostOpenWarm? {
        get { activityPage.postOpenWarm }
        set { activityPage.postOpenWarm = newValue }
    }
    /// The list's leading header (#1271): a shelf of posts — "Popular" here —
    /// and the list's title, "Recent", under it (the hashtag page's
    /// arrangement, `PostSetSurfaceViewController`).
    private let shelf: PostShelfSection
    private let lead: GridLeadStack
    /// How many of the place's most liked posts the Popular row carries.
    static let popularRowCount = 10
    /// Pushes the Popular row's whole list, and "Recent"/"View all"'s media
    /// gallery — made by the builder, which holds what their headers need.
    /// Nil: the titles open nothing (a test's page).
    var makePostList: (() -> PushedPostListViewController)?
    var makeGallery: (() -> DiscoverGalleryViewController)?

    /// The place's flag, where a profile's avatar stands (`HeroHeaderAvatar
    /// .custom`) — a city's is its country's; a neutral disc without one.
    private let flagView: UIImageView
    /// What the header shows: the name over the region, the Likes, the
    /// banner's picture — re-applied whenever one of them moves.
    private var headerContent: HeroHeaderContent
    /// The heart every tile of this page counts, summed — what the Likes
    /// column shows. It used to sit beside a "Views" total and be called
    /// "Reactions"; the views went (2026-09-30).
    private var likesTotal: Int64 = 0


    /// The place's display title ("Paris • City Cluster") — worn as the HERO
    /// TITLE on the banner, and nowhere else.
    ///
    /// ⚠️ THE NAME DOES NOT DOCK, and that is a consequence rather than a
    /// preference. A leading selector had to overwrite `titleView` with a
    /// zero-sized view: a nil or sized title keeps a central reservation that
    /// collapses the leading group into a `•••` below 440pt. So the docked
    /// name and the docked selector cannot both exist, and the profile screen
    /// faced the identical choice and made the identical call — once the
    /// selector docks, a name up there is competing with the one control the
    /// chrome exists to hold.
    private let placeName: String
    /// Whether Popular had posts last time (#1773, `SectionPresenceStore`).
    private let presence: SectionPresenceStore
    /// The page's presence key: the place's name, nil when it has none.
    private var presenceScreen: String? { placeName.isEmpty ? nil : "place.\(placeName)" }
    /// ⚠️ THE KIND LINE WAS DELETED, not hidden. "CITY CLUSTER" whispered
    /// above the name was a taxonomy label competing with the identity — and
    /// the map the viewer just came from had already said which kind of
    /// cluster this is. The SPLITTER stays: `placeName` still arrives as the
    /// gallery's "Paris • City Cluster", so stripping the kind is the only way
    /// to draw the name alone (`heroTitleComponents`).
    /// The page the header rides: the only one (`heroPager`'s).
    private var hostedPages: [PostGridPageView] { [activityPage] }
    private let activeIndex = 0

    private let postIDs: [PostID]
    private let imagePipeline: ImagePipeline
    private let loadPosts: () async throws -> [GalleryPost]

    // MARK: The place's posts past the pins (#643)

    /// The place's next page — geo_discovery.v1 `ListPlacePosts`, past the
    /// map's pins. Nil: the pins are the whole page, as before.
    private let loadMore: ((String?) async throws -> PlacePostsPage)?
    /// Opened with no pins — a shared place link (#985): its first posts are
    /// the place's first page.
    private var opensAlone: Bool { postIDs.isEmpty }
    private var hasAppeared = false
    /// The posts those pages brought, in the server's order, after the
    /// ranked pins: appended, so no tile on screen ever moves for one.
    private var extraPosts: [GalleryPost] = []
    private enum MoreCursor: Equatable { case start, token(String), exhausted }
    private var moreCursor: MoreCursor = .start
    private var moreLoad: Task<Void, Never>?
    /// Pages in a row that brought nothing new (a POPULAR page re-reads the
    /// ranking and can repeat): this many are walked before waiting for the
    /// next approach.
    private var emptyPagesInARow = 0
    static let maxEmptyPagesInARow = 5
    /// The grid a feed was opened from, whose order its continuation follows.
    private weak var continuationGrid: PostGridPageView?
    private lazy var feedContinuation = GridFeedContinuation(
        ids: { [weak self] in self?.continuationGrid?.posts.map(\.id) ?? [] },
        hasMore: { [weak self] in self?.hasMorePosts ?? false },
        askMore: { [weak self] in self?.loadMorePosts() }
    )
    /// Whether the place has posts past those shown.
    private var hasMorePosts: Bool { loadMore != nil && moreCursor != .exhausted }
    /// Opens a tapped tile's post over this profile — wired by the builder to
    /// `presentSnapFeedHero`, so a tile-opened post gets the full hero pair
    /// (flight up, grab back to this very tile) with no new machinery.
    private let openPost: (UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void

    /// The bar's one trailing item: the balance, when there is a wallet. The
    /// star and the QR code moved back under the identity (#1598).
    private var walletItem: UIBarButtonItem?
    // The row under the identity — the header's action row, the profile's
    // tray for a place (#1598, the owner 2026-10-22): `[Add to Map Favourites]
    // [QR code]`, each shown only with its seam (`configureActionRow`).
    /// Adds the place to the map's favourites (`dockPin`, #2703): a tile in
    /// the map's row, a tap flies the map back here.
    private let dockPinButton = AppButton(
        aspect: .pill(.quiet), size: .header, content: PlaceProfileViewController.dockPinContent(docked: false)
    )
    /// The place's share link as a QR code.
    private let qrButton = AppIconButton(style: .bubble(.quiet), content: .symbol("core.qrcode"))
    /// The map dock's pin for this place; nil, no pin capsule.
    private let dockPin: ClusterGalleryFollowing?
    private var isDocked = false
    /// What the QR code carries; nil, no bubble.
    private let shareURL: URL?
    /// The viewer's spendable balance, in the same face it wears on the map,
    /// For You, the profile and the post screen.
    private let walletBadge = WalletBadgeButton()
    private let wallet: (any WalletStaking)?
    /// Whether the bar wears the balance: not for a guest (#1146). The wallet
    /// still backs the cards' likes.
    private let showsBalance: Bool
    /// Vends the wallet/claim sheet the badge presents — shell-owned, because
    /// it is the same sheet every other badge opens and the five must never
    /// diverge. Nil leaves the badge display-only.
    private let makeWalletSheet: (@MainActor () -> UIViewController)?
    /// The wallet's changes, heard for this screen's lifetime: the
    /// observation stops by itself when it goes (#2376).
    private var walletObservation: StoreObservation?
    private var loadTask: Task<Void, Never>?
    /// A hydration is in flight — what coalesces a pull (`refresh`).
    private var isLoading = false
    /// The members last fanned out to the page — what a refresh compares its
    /// answer against. Nil until a hydration has landed.
    private var renderedMembers: [GalleryPost]?
    /// How many hydrations actually reached the page.
    private var renders = 0

    // MARK: - The close home to this page

    /// The feed's reveal down onto one of this page's text cards: the
    /// reader's own (`FeedFeatureBuilding.textRevealGeometry`), handed in by
    /// the builder. Nil: such a close falls back to the plain slide.
    var revealGeometry: ((UIViewController, TextRevealOrigin) -> RevealGeometry?)?
    /// Where a flight left THIS page from — nil whenever the open post did
    /// not come from here: such a close has nowhere on this page to land.
    private var departure: Departure?

    private enum Departure {
        /// A post of the Recent list — a card or a mosaic tile.
        case list(PostID)
        /// A card of the Popular row, closed through the window its origin
        /// described (`PostShelfOrigins.card`).
        case card(TextRevealOrigin)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A page opened alone (a link, #985) starts at its header.
        if opensAlone, !hasAppeared { activityPage.restAtTop() }
        hasAppeared = true
        // The BACKSTOP, on UIKit's own animation like every other install
        // (native chrome is UIKit's — see `TabBarRevealPolicy`). A tab switch
        // and a committed close install from `viewWillAppear` and find nothing
        // to do here.
        assertAppTabBar()
        // ⚠️ THE ONE INSTANT THE BAR IS BOTH PRESENT AND LAID OUT on this
        // screen: `assertAppTabBar` has just restored its state (UIKit commits
        // the frame as a model value even while it animates it in). The
        // layout pass is forced for the measurement's sake.
        view.layoutIfNeeded()
        restingBarCover = floatingBarCover
        applyLandingOcclusion()
        // ⚠️ THE BELT FOR A CONCEALED ROW, and it has to live here.
        //
        // A window opened from a row hides that row for as long as it is in
        // the air, and only the reveal's own completion pays it back. Every
        // other way off the pushed post — an unwind, a `popToRoot`, a
        // `setViewControllers` — leaves the row invisible for the rest of the
        // session. Whatever happened above, nothing on THIS page may be hidden while it
        // is the screen: the same blanket rule the map applies to its markers.
        clearLandingConcealment()
        // The tap's playback claim (`PostGridPageView.open` focuses the tapped
        // post) ends with the round trip, as the other grid hosts end it in
        // their own `viewDidAppear`. This page never did, so the last post
        // opened from it stayed pinned first in the ranking for good.
        activityPage.endPlaybackHandoff()
        shelf.endPlaybackHandoff()
        shelf.clearConcealments()
        // The flight that left here is over, whichever way it ended. A stale
        // departure would answer for the NEXT close.
        departure = nil
        syncAutoplay()
        #if DEBUG
        scheduleDebugPopIfRequested()
        scheduleDebugDrivesIfRequested()
        #endif
    }

    /// This screen shows the app's dock, so it says so itself — the rule the
    /// map root and the profile already follow. In `viewDidAppear`, never
    /// `viewWillAppear`: UIKit runs the latter at interactive-pop BEGIN, so a
    /// restore there would raise the dock over a feed still on screen and
    /// strand it there when the grab is released short of the threshold.
    ///
    /// Through UIKit, on its animation, never an alpha (see
    /// `TabBarRevealPolicy`) — and normally a no-op: the feed's own close
    /// has shown the bar by the time this page appears.
    private func assertAppTabBar() {
        tabBarController?.showTabBarNatively()
    }

    #if DEBUG
    /// Internal (not private) only for the +QA hooks.
    var didScheduleDebugPop = false
    private var didScheduleDebugDrives = false

    /// `-maps-place-pop-demo`: pops this page ~1.5s after it becomes top —
    /// the sim can't tap the back button, and the non-interactive pop is
    /// exactly the leg that proves the hero return animator is installed.
    /// `-maps-place-scroll <pt>` drives the page's offset — the gesture this
    /// screen is read by, which the simulator cannot inject.
    private func scheduleDebugDrivesIfRequested() {
        guard !didScheduleDebugDrives else { return }
        didScheduleDebugDrives = true
        let arguments = ProcessInfo.processInfo.arguments
        func value(_ flag: LaunchArgument) -> Double? { flag.doubleValue(in: arguments) }
        // `-place-ink-audit`: the WCAG contrast of the name and the counters
        // against the pixels rendered behind them, once the banner's picture
        // is in (it lands after the posts, and dissolves over 0.25s).
        if LaunchArgument.placeInkAudit.isPassed(in: arguments) {
            QAWait.until("place-ink-audit", { [weak self] in
                guard let self else { return false }
                return !showsBanner || heroHeader.debugBannerHasPicture
            }) { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                    guard let self else { return }
                    view.layoutIfNeeded()
                    guard let identity = heroHeader.debugIdentityContrast() else { return }
                    let style = traitCollection.userInterfaceStyle == .dark ? "dark" : "light"
                    let body = (heroHeader.debugBodyContrast() ?? []).map { "\($0.0)=[\($0.1)]" }.joined(separator: " ")
                    let format = heroHeader.bannerFormat
                    print("PLACE-INK-AUDIT format=\(format) style=\(style) name=[\(identity.name)] region=[\(identity.handle)] \(body)")
                }
            }
        }
        // ⚠️ WAITS FOR THE PAGE'S POSTS, not for 2s. The line below used to
        // print "scrolled to X" whatever happened: on a cold run the page was
        // still empty, the offset clamped to the minimum travel (or went
        // nowhere) and the run still said it had scrolled. It now waits for
        // the active page to hold posts, and reports where it actually ended.
        if let offset = value(.mapsPlaceScroll) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                QAWait.until("-maps-place-scroll \(offset)", { [weak self] in
                    guard let self else { return false }
                    let grid = self.activityPage
                    return !grid.posts.isEmpty
                }) { [weak self] in
                    guard let self else { return }
                    debugScrollActivePage(to: CGFloat(offset))
                    let actual = hostedPages[activeIndex].verticalOffset
                    print("[place] scrolled to \(offset) (actual \(Int(actual)), tab \(activeIndex))")
                }
            }
        }
        // `-place-scroll-sweep`: once the page holds posts and its picture,
        // scrolls it from the top to 240pt and back, frame by frame, 3s each
        // way — the profile's `-profile-scroll-sweep` — and says what each
        // frame cost (`HERO-SCROLL place …` on standard error, see
        // `HeroScrollFrameProbe`).
        if LaunchArgument.placeScrollSweep.isPassed(in: arguments) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                QAWait.until("-place-scroll-sweep", { [weak self] in
                    guard let self else { return false }
                    let grid = self.activityPage
                    return !grid.posts.isEmpty && (!self.showsBanner || self.heroHeader.debugBannerHasPicture)
                }) { [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                        guard let self else { return }
                        debugSweepStep(
                            began: CACurrentMediaTime(), probe: HeroScrollFrameProbe(name: "place", root: headerHost)
                        )
                    }
                }
            }
        }
        // `-place-stretch-sweep`: the profile's `-profile-stretch-sweep` —
        // the page pulled past its top, the banner stretching, held, let go
        // and settled (`HERO-SCROLL place-stretch/<phase> …`). No refresh:
        // a refresh is asked by a FINGER reaching the threshold (#2235),
        // which a scripted offset never has — `-place-pull-refresh` does.
        if LaunchArgument.placeStretchSweep.isPassed(in: arguments) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
                QAWait.until("-place-stretch-sweep", { [weak self] in
                    guard let self else { return false }
                    let grid = self.activityPage
                    return !grid.posts.isEmpty && (!self.showsBanner || self.heroHeader.debugBannerHasPicture)
                }) { [weak self] in
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                        guard let self else { return }
                        debugStretchStep(
                            began: CACurrentMediaTime(),
                            probe: HeroScrollFrameProbe(name: "place-stretch", root: headerHost), phase: nil
                        )
                    }
                }
            }
        }
        // `-place-pull-refresh`: a finger's pull past the threshold, through
        // the screen's own pull path and the app's rule (#2235), and says
        // how long the spinner ran — or `[qa] GAVE UP`, which is
        // what a release through the stock control did while nothing
        // answered it.
        if LaunchArgument.placePullRefresh.isPassed(in: arguments) {
            QAWait.until("-place-pull-refresh ready", { [weak self] in
                guard let self else { return false }
                return !renderedActivity.isEmpty && !isLoading
            }) { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { [weak self] in
                    guard let self else { return }
                    let began = CACurrentMediaTime()
                    let rendersBefore = renders
                    debugReleasePull()
                    print("[place] pull released refreshing=\(debugIsRefreshing)")
                    QAWait.until("-place-pull-refresh spinner", timeout: 10, { [weak self] in
                        self?.debugIsRefreshing == false
                    }) { [weak self] in
                        guard let self else { return }
                        print("[place] pull settled after"
                            + " \(Int((CACurrentMediaTime() - began) * 1000))ms"
                            + " renders=\(renders - rendersBefore)")
                    }
                }
            }
        }
        // `-maps-place-open-tile <index>`: opens a post from whichever tab is
        // up, which is the gesture that decides where a dismissal has to come
        // BACK to. Runs after the tab drive so a run can ask for "open the
        // third post of the Activity list" — the case where the departure
        // screen and the landing screen can disagree, and the only way to see
        // that disagreement is to leave from the tab that is not the default.
        //
        // ⚠️ WAITS FOR THE TILE TO EXIST, not for 2.6s: a cold page had no
        // posts yet and the open below was a silent no-op (only `posts=-1` or
        // `post=nil` in the line hinted at it). It also remembers which flight
        // was the latest BEFORE it opened, so `-maps-place-tile-dismiss` can
        // tell this tile's flight from the one before it.
        if let index = value(.mapsPlaceOpenTile).map(Int.init) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 2.6) { [weak self] in
                QAWait.until("-maps-place-open-tile \(index)", { [weak self] in
                    guard let self else { return false }
                    let grid = self.activityPage
                    return grid.posts.indices.contains(index)
                }) { [weak self] in
                    guard let self else { return }
                    debugFlightBeforeTileOpen = ZoomTransitionController.debugMostRecent
                    debugDidOpenTile = true
                    let grid: PostGridPageView? = activityPage
                    // The ELECTION, not just the tap: a text row that opens with
                    // no window is a plain push, and a plain push looks like a
                    // perfectly good animation. Only the line says which happened.
                    let post = grid?.posts.indices.contains(index) == true
                        ? grid?.posts[index] : nil
                    let window = post.flatMap { p in grid.flatMap { textTileReveal(for: p, in: $0) } }
                    let postCount = grid?.posts.count ?? -1
                    let postName = post?.id.rawValue ?? "nil"
                    let hasHero = post.flatMap { grid?.heroAppearance(for: $0.id) } != nil
                    print("[place] opening tile \(index) from tab \(activeIndex) posts=\(postCount) post=\(postName) hero=\(hasHero) window=\(window != nil)")
                    // ⚠️ THROUGH THE DELEGATE, NOT THE HOST'S OWN METHOD. Calling
                    // `openTile` directly skips `didSelectItemAt` and therefore
                    // `PostGridPageView.open(at:)`, which is where a tap REMEMBERS
                    // the row to settle clear of the chrome. So the one thing this
                    // hook exists to exercise — where a dismissal comes back to —
                    // was the one thing it could not reach, and a run showed a card
                    // returning still half behind the tab bar whether the code was
                    // right or wrong. `PostGridPageView.debugSelectItem` carries the
                    // same warning about `-foryou-open`, which made this mistake
                    // first.
                    if grid?.debugSelectItem(at: index) != true {
                        openTile(at: index, in: grid)
                    }
                }
            }
        }
        // `-maps-place-tile-dismiss <seconds>`: grabs the feed that tile just
        // opened, back to this page. The flight is `presentSnapFeedHero`'s, not
        // this screen's, so the harness reaches it the only way anything can —
        // `debugMostRecent`, which is exactly the "present one screen and
        // dismiss that one" usage it exists for. Delay is absolute rather than
        // chained off the open so a run can settle a page first.
        if let after = value(.mapsPlaceTileDismiss) {
            // ⚠️ ITS OWN AXIS, not the process-wide `-zoom-demo-grab-vertical`.
            // A run that reaches this page by a VERTICAL grab and then leaves
            // the post above it HORIZONTALLY needs both in one process, and a
            // single global flag cannot say that — which is how the escape leg
            // went unscripted while the flag was set for the leg before it.
            // Horizontal by default: that is the escape this hook exists for.
            let axis: ZoomDismissAxis =
                LaunchArgument.mapsPlaceTileDismissVertical.isPassed(in: arguments) ? .vertical : .horizontal
            // ⚠️ THE TILE'S OWN FLIGHT, LANDED — not whatever is most recent
            // at `after` seconds. If the open failed or came late,
            // `debugMostRecent` was still the PREVIOUS flight (the one that
            // brought this page up), and the grab dismissed the wrong screen
            // while the line said it had scripted the tile's. The delay stays
            // as the floor; past it the grab waits for a controller NEWER than
            // the one the open hook saw, with a screen above this page and no
            // transition running.
            let requiresTileOpen = LaunchArgument.mapsPlaceOpenTile.isPassed(in: arguments)
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in
                QAWait.until("-maps-place-tile-dismiss", { [weak self] in
                    guard let self, let nav = self.navigationController,
                          nav.topViewController !== self, nav.transitionCoordinator == nil,
                          let recent = ZoomTransitionController.debugMostRecent
                    else { return false }
                    guard requiresTileOpen else { return true }
                    return self.debugDidOpenTile && recent !== self.debugFlightBeforeTileOpen
                }) {
                    if !requiresTileOpen {
                        print("[qa] -maps-place-tile-dismiss: no -maps-place-open-tile in this run;"
                            + " grabbing the most recent flight, unverified")
                    }
                    print("[place] scripting tile-feed dismissal axis=\(axis)")
                    ZoomTransitionController.debugMostRecent?.debugScriptedGrab(axis: axis)
                }
            }
        }
    }

    /// The latest flight controller at the moment `-maps-place-open-tile`
    /// fired — WEAK, so remembering it keeps nothing alive; a controller that
    /// has since gone reads as nil, which is still "not the tile's".
    private weak var debugFlightBeforeTileOpen: ZoomTransitionController?
    private var debugDidOpenTile = false
    #endif
    /// How many posts seed a feed opened from a tile — the same window (and
    /// the same reason) as For You's.
    private static let seedWindow = 40

    init(
        postIDs: [PostID],
        placeName: String = "",
        identity: PlaceIdentity? = nil,
        imagePipeline: ImagePipeline,
        videoPlayback: VideoPlaybackController?,
        wallet: (any WalletStaking)? = nil,
        makeWalletSheet: (@MainActor () -> UIViewController)? = nil,
        showsBalance: Bool = true,
        entities: (any EntityReading & EntityWriting)? = nil,
        heldMembers: [GalleryPost] = [],
        loadPosts: @escaping () async throws -> [GalleryPost],
        loadMore: ((String?) async throws -> PlacePostsPage)? = nil,
        presence: SectionPresenceStore,
        bookmarks: PostBookmarkStore,
        withheldPosts: UnavailablePosts,
        openPost: @escaping (UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void
    ) {
        self.presence = presence
        self.loadMore = loadMore
        self.heldMembers = heldMembers
        self.postIDs = postIDs
        self.placeName = placeName
        self.shareURL = identity?.shareURL
        self.dockPin = identity?.dockPin
        // The flag fills the disc a profile's avatar stands in — or, for a
        // place with none, the disc's own neutral fill.
        let flag = UIImageView(image: identity?.flag)
        flag.contentMode = .scaleAspectFill
        flag.accessibilityIdentifier = "place.identity.flag"
        self.flagView = flag
        // The Likes (the owner, 2026-10-23): a dash until the posts arrive
        // (`renderCorpus`).
        // The banner's skeleton until the posts say which picture, if any
        // (the owner, 2026-10-26, #1752).
        headerContent = HeroHeaderContent(
            title: Self.heroTitleComponents(of: placeName).name, subtitle: identity?.subtitle ?? "",
            counterValues: ["—"], bannerPending: true
        )
        self.imagePipeline = imagePipeline
        self.wallet = wallet
        self.makeWalletSheet = makeWalletSheet
        self.showsBalance = showsBalance
        self.loadPosts = loadPosts
        self.openPost = openPost
        let page = PostGridPageView(
            imagePipeline: imagePipeline, style: .discover, videoPlayback: videoPlayback,
            bookmarks: bookmarks, withheldPosts: withheldPosts
        )
        self.activityPage = page
        let shelf = PostShelfSection(imagePipeline: imagePipeline, videoPlayback: videoPlayback, bookmarks: bookmarks)
        self.shelf = shelf
        self.lead = GridLeadStack(sections: [shelf])
        // The profile's header with the place's identity (#1656): the flag in
        // the disc and the Likes; the action row is `configureActionRow`'s.
        let header = HeroHeaderView(imagePipeline: imagePipeline, counters: ["Likes"], avatar: .custom(flag))
        header.bannerVideoPool = videoPlayback
        // A place's band card rests COLLAPSED (the owner, 2026-10-23): the
        // height a profile's shrinks to, its flag just under the bar.
        header.bandRestsCollapsed = true
        // The header closes with the posts' hairline (#2289).
        header.drawsFootHairline = true
        // One page, so no selector is ever placed: the strip is the
        // container's, titled for the day a place has tabs.
        // ⚠️ NO DOCKED SLOT: with no selector the WHOLE header climbs under
        // the bar, the tray included — stopping a strip's height short left
        // the Pin and the QR code floating over the posts.
        super.init(
            header: header, pager: HeroPagePager(tabs: [PlaceProfileTab.posts], pages: [page]),
            selectorBar: PagedTabBar(titles: ["Posts"], style: .navigationTitle),
            dockedSlot: 0
        )
        header.configure(with: headerContent)
        shelf.title = "Popular"
        // Its title over skeleton cards until the place's posts land (#1296)
        // — ⚠️ only for a place whose Popular had posts last time (#1773):
        // never seen, or empty then, it fades in rather than shimmer.
        shelf.isLoading = (presenceScreen.flatMap { presence.count(screen: $0, section: "popular") } ?? 0) > 0
        lead.listTitle = "Recent"
        // The list and the row draw the same cards For You does, and their
        // like chips stake the same way.
        let staking = wallet.map { PostCardStaking(wallet: $0, entities: entities, saves: bookmarks) }
        activityPage.staking = staking
        shelf.staking = staking
    }

    /// The cards' author bands' relation mark and "+" (#2300): the app's one
    /// binding, as For You's cards wear it.
    var authorMarks: PostAuthorMarks? {
        didSet {
            activityPage.authorMarks = authorMarks
            shelf.authorMarks = authorMarks
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    deinit {
        loadTask?.cancel()
        moreLoad?.cancel()
    }

    override func viewDidLoad() {
        // The hero page's layout: the pages, the header over them, the
        // banner behind, the pull's indicator (#1655).
        super.viewDidLoad()
        activityPage.render(.loading)
        // "Try Again" and a released pull reload the whole place
        // (`heroPageRefresh`).
        // Near the list's end: the place's next page (#643).
        if loadMore != nil {
            activityPage.onNearEnd = { [weak self] in self?.loadMorePosts() }
        }
        activityPage.onItemTapped = { [weak self] index in
            self?.openTile(at: index, in: self?.activityPage)
        }
        wireRails()
        // The comment chip opens the post, not the thread — deliberately, for
        // now. Landing ON the comments needs the pushed feed itself
        // (`openComments(for:revealingFrom:)`), and this screen never holds
        // it: `openPost` hands an origin across the feature seam and the
        // builder constructs the destination. Widening that seam for a
        // secondary affordance is the wrong trade; a chip that opens the post
        // is honest, where a chip that did nothing would not be.
        // ⚠️ THE COUNT OPENS THE THREAD, not just the post.
        //
        // It used to open the post and stop there, and the note that stood here
        // argued the seam was not worth widening for "a secondary affordance".
        // It is the only way to ask for a media post's thread directly — the
        // page opens onto its photograph and the thread is a second surface —
        // and For You's identical chip has done this all along. One control,
        // two screens, one behaviour.
        activityPage.onItemCommentsTapped = { [weak self] index in
            self?.openTile(at: index, in: self?.activityPage, showingComments: true)
        }
        // No author rows here: the reporting and social-graph seams are not
        // threaded into this screen, and a row that cannot act is worse than
        // none. The "..." still offers the post's own rows and View Profile
        // (#1498 §3), which the page services itself.
        activityPage.authorMenuActions = { _ in [] }
        configureNavigationItems()
    }

    // MARK: - Popular and Recent

    /// For You's coupling of its rows and its list (the tab is gone since
    /// #2453; the post sets' `wireDiscover` is the other copy): the titles'
    /// pushes, the cards' flights, and ONE player budget the two share — the
    /// list leaves the players the row has claimed.
    private func wireRails() {
        shelf.visibleBand = { [weak self] in self?.visibleBand() }
        lead.onHeightChange = { [weak self] in self?.updateLeadHeight() }
        // A card's flight is the SHELF's (#1271).
        shelf.heroContext = .init(page: activityPage, host: view, seedWindow: Self.seedWindow)
        shelf.shouldOpen = { [weak self] in
            guard let self else { return false }
            return navigationController.map { PostOpening.canOpen(from: self, on: $0) } ?? true
        }
        shelf.onOpen = { [weak self] open in
            guard let self else { return }
            departure = open.origin.textReveal.map(Departure.card)
            openPost(self, open.origin, open.stream.map(\.id))
        }
        shelf.onViewAll = { [weak self] in self?.pushPopularList() }
        lead.onListTitleTapped = { [weak self] in self?.pushGallery() }
        lead.listTitleAccessibilityHint = "Shows every post"
        activityPage.onViewAllTapped = { [weak self] in self?.pushGallery() }
        activityPage.onAutoplayReconcile = { [weak self] allowingStarts in
            self?.shelf.updateAutoplay(allowingStarts: allowingStarts, notifiesClaimChange: false)
        }
        activityPage.playerReserve = { [weak self] in self?.shelf.claimedPlayers ?? 0 }
        shelf.onPlayerClaimChange = { [weak self] in self?.activityPage.updateAutoplay() }
    }

    /// Sizes the list's leading header to the rows it holds.
    ///
    /// ⚠️ THE PAGER'S WIDTH, not the page's: the page hangs in the pager's
    /// scroll view, one viewport wide, and is placed only in the pager's own
    /// layout pass — after this screen's. Read off the page, the width was
    /// still zero when a landing staged the page off screen, the Popular row
    /// was never sized, and every close fell back to Recent's head with the
    /// header docked.
    private func updateLeadHeight() {
        let width = heroPager.bounds.width
        guard width > 0 else { return }
        activityPage.setLead(lead, height: lead.preferredHeight(forWidth: width))
    }

    /// The part of the screen the viewer can see, in the rows' space — what a
    /// row's card must be half inside to play.
    private func visibleBand() -> CGRect? {
        guard shelf.window != nil, view.window != nil else { return nil }
        let band = view.bounds.inset(by: UIEdgeInsets(
            top: view.safeAreaInsets.top, left: 0, bottom: barCover, right: 0
        ))
        return shelf.convert(band, from: view)
    }

    /// The Popular row's posts, in its order.
    private var popularPosts: [GalleryPost] { shelf.cards }

    /// "Popular": the place's posts by popularity, in the pushed post list
    /// (`PushedPostListViewController`), the screen For You's Following list
    /// was until #2453.
    private func pushPopularList() {
        guard let makePostList, let navigationController,
              navigationController.transitionCoordinator == nil,
              PostOpening.canOpen(from: self, on: navigationController)
        else { return }
        let list = makePostList()
        list.render(.content(Self.popular(self.corpus, limit: nil)), newPosts: [])
        navigationController.pushViewController(list, animated: true)
    }

    /// "Recent" and every "View all": Discover's media gallery
    /// (`DiscoverGalleryViewController`) over the place's media, in the list's
    /// order.
    private func pushGallery() {
        guard let makeGallery, let navigationController,
              navigationController.transitionCoordinator == nil,
              PostOpening.canOpen(from: self, on: navigationController)
        else { return }
        let gallery = makeGallery()
        gallery.render(.content(GalleryFilter.Format.media.filtering(activityPage.posts)))
        navigationController.pushViewController(gallery, animated: true)
    }

    /// A Popular card opens the way For You's Following cards did
    /// (`PostShelfOrigins.card`), and its close comes home through the window
    /// the origin describes.
    private func openCard(at index: Int) { shelf.openCard(at: index) }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        // No accessory any more (one page, no strip): the tab bar is the
        // app's, asserted from `viewDidAppear` (`assertAppTabBar`).

        // A plain screen popping off this one (#1914): the clips come back as
        // it uncovers half, on the pop's own frames. A post's flight home, a
        // tab switch, a first appearance: now, as before.
        if viewportShare.screenWillAppear(self) == .now {
            viewportShare.report(1)
            syncAutoplay()
        }
    }

    /// ⚠️ NOT AT THE PUSH'S FIRST FRAME (#1914): a plain screen pushed over
    /// this one (the Popular list, the gallery) pauses its clips once it
    /// covers half of it — the rule of every screen covered by another
    /// (`ViewportShare`) — and a drag abandoned before half never pauses them.
    ///
    /// ⚠️ NOR AT ITS OWN BACK SWIPE'S (the owner 2026-10-31): the slide
    /// carries this live page under the finger, so its clips play while it
    /// holds half the viewport on its way out.
    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        // A post opened from here: off screen, this page holds no claim on
        // the shared player pool — the feed pushed above it is about to want
        // every loan. At once, as before.
        if viewportShare.screenWillDisappear(self) == .flight {
            stopAutoplay()
        }
    }

    /// The share of this page on screen — under a plain pushed screen, as
    /// one pops off it, or on its own way out (#1914): its clips play at half
    /// and above.
    private lazy var viewportShare: ViewportShare = {
        let share = ViewportShare(host: view)
        share.onPlaysChange = { [weak self] plays in
            guard let self else { return }
            if plays { syncAutoplay() } else { stopAutoplay() }
            // The banner follows a transition's half only: with none, its own
            // rule stops it once the page is gone (#1399).
            if plays || transitionCoordinator != nil { viewportAllowsBanner = plays }
        }
        return share
    }()

    private func stopAutoplay() {
        for hosted in hostedPages { hosted.setAutoplayActive(false) }
        shelf.setAutoplayActive(false)
    }

    /// The share now, for tests.
    var debugViewportShare: ViewportShare { viewportShare }
    var debugAutoplayIsActive: Bool { viewportShare.plays }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // ⚠️ THE REVEAL THIS PAGE ARMED AND NEVER APPLIED.
        //
        // `PostGridPageView.open(at:)` remembers the tapped post on EVERY tap, on
        // every host, so that the row can be settled clear of the chrome once
        // the post is covering the grid — where the move costs nothing to look
        // at. For You and the profile both spend it from their own
        // `viewDidDisappear`. This page never did, so a card tapped while it
        // was half behind the tab bar departed from that rect and, because a
        // flight's landing deliberately does not scroll (see
        // `GridZoomSource`), came home to it. Filmed: a card cut off at
        // the foot, opened, closed, and cut off in exactly the same way.
        //
        // ⚠️ THE COVER IS ALREADY ON THE PAGE, and it has to be. This used to
        // hand over `floatingBarCover` here — but the bar was taken down before
        // the push, so what it measured was the safe area's 34 against a bar
        // covering 83, and the top was left to the content inset, which on this
        // page is the header's whole reserved range rather than anything
        // covering the list. The page is told both, from `viewDidAppear`, while
        // the bar is still up.
        //
        // The MOMENT stays. It is where For You and the profile spend the same
        // reveal: hidden behind the covering post, settled before the
        // dismissal reads the cell's rect, and — unlike a pre-grab hook — it
        // still runs when the viewer leaves by the chevron or a system pop
        // rather than by a drag that may never come.
        for hosted in hostedPages {
            let page = hosted
            page.applyPendingReveal()
        }
    }

    /// The bar's cover as measured while it was still on screen.
    ///
    /// ⚠️ THE ONE MOMENT THIS NUMBER IS NEEDED IS THE ONE MOMENT IT CANNOT BE
    /// READ. `presentSnapFeedHero` takes the tab bar down BEFORE it pushes, and
    /// it is only restored when the source returns — so every reveal on this
    /// screen, the departure reveal and all four landing reveals alike, runs
    /// while the bar is gone and `floatingBarCover` degrades to the safe area's
    /// 34 against a bar that really covers 83. A card "revealed" against 34 is
    /// a card left 37pt behind the bar, which is one of the three filmed
    /// reports. For You caches the same number in its own `viewDidAppear`, for
    /// the same reason, in the same words.
    private var restingBarCover: CGFloat = 0

    /// `max` rather than the cache alone, so a landing staged on a page that
    /// has never appeared still gets the best number available.
    private var barCover: CGFloat { max(restingBarCover, floatingBarCover) }

    /// The foot chrome moved at rest — the tab bar collapsed, or the strip
    /// re-sized — so the cached cover is stale.
    ///
    /// ⚠️ AT REST ONLY. Mid-flight the chrome is being animated by a driver
    /// that will put it back, and re-publishing then hands the pages a number
    /// from the middle of an animation.
    private func chromeDidMove() {
        guard view.window != nil,
              navigationController?.topViewController === self,
              transitionCoordinator == nil
        else { return }
        let cover = floatingBarCover
        guard abs(cover - restingBarCover) > 0.5 else { return }
        restingBarCover = cover
        applyLandingOcclusion()
    }

    /// Exactly one page may drive playback: two grids competing for one pool
    /// is how a working set of six turns into a queue nobody wins. For You's
    /// pager makes the same call from the same three places (settle, tab tap,
    /// appearance).
    private func syncAutoplay() {
        for (index, hosted) in hostedPages.enumerated() {
            hosted.setAutoplayActive(index == activeIndex)
        }
        shelf.setAutoplayActive(true)
    }

    // MARK: - The header (the hero page's, #1656)

    /// Re-applies the header's content: the name and region, the Likes, the
    /// banner's picture.
    private func applyHeaderContent() {
        heroHeader.configure(with: headerContent)
    }

    /// The row under the identity — the profile's tray for a place (#1598):
    /// the pin capsule takes the width the bubbles leave, the bubbles are
    /// circles (`HeroHeaderView.setActions`). With no pin, the bubbles stand
    /// at the leading edge and a spacer takes the rest.
    private func configureActionRow() {
        var actions: [HeroHeaderAction] = []
        if dockPin != nil {
            dockPinButton.accessibilityIdentifier = "place.dockPin"
            dockPinButton.addAction(UIAction { [weak self] _ in self?.dockPinTapped() }, for: .primaryActionTriggered)
            actions.append(.capsule(dockPinButton))
            renderDockState(dockPin?.isFollowing() ?? false, animated: false)
        }
        if shareURL != nil {
            qrButton.accessibilityIdentifier = "place.qrCode"
            qrButton.accessibilityLabel = "QR code"
            qrButton.addAction(UIAction { [weak self] _ in self?.presentQRCode() }, for: .primaryActionTriggered)
            actions.append(.bubble(qrButton))
        }
        if dockPin == nil, !actions.isEmpty { actions.append(.capsule(UIView())) }
        heroHeader.setActions(actions)
        // Nothing to offer: no row, as on a conversation's info page.
        heroHeader.showsActionTray = !actions.isEmpty
    }

    /// The pin's two states: an offer, then the fact (#2703's words; the owner's pins, #2958).
    static func dockPinContent(docked: Bool) -> AppButton.Content {
        docked
            ? AppButton.Content(title: "In Map Favourites", symbol: AppSymbol.mappinCircle.name(role: .control, isOn: true))
            : AppButton.Content(title: "Add to Map Favourites", symbol: AppSymbol.mappin.name(role: .control))
    }

    private func dockPinTapped() {
        MemberGates.perform(.followPlace, from: self) { [weak self] in
            guard let self, let dockPin = self.dockPin else { return }
            let docked = dockPin.toggle()
            // A control in the content changes at once, its toast beside it
            // (`Feedback`, #1447) — one id, so a quick re-tap replaces it.
            self.renderDockState(docked, animated: true)
            self.confirmDock(self, docked)
        }
    }

    /// Shows the pin's toast; a seam so tests can see it fired.
    var confirmDock: (UIViewController, Bool) -> Void = { screen, docked in
        Feedback.success(
            PlaceProfileViewController.dockToast(docked: docked),
            symbol: (docked ? AppSymbol.mappinCircle : .mappinSlash).name(role: .mark),
            from: screen, id: "place.dockPin"
        )
    }

    /// The toast confirming a pin or an unpin.
    static func dockToast(docked: Bool) -> String {
        docked ? "Added to Map Favourites" : "Removed from Map Favourites"
    }

    private func renderDockState(_ docked: Bool, animated: Bool) {
        isDocked = docked
        dockPinButton.setContent(Self.dockPinContent(docked: docked), animated: animated)
        dockPinButton.accessibilityLabel = docked ? "Remove from Map Favourites" : "Add to Map Favourites"
    }

    /// The place's share sheet — the PROFILE'S OWN (`ShareSheet`, shared):
    /// its QR card with the place's flag punched in, its name and country,
    /// and the actions tray. No row of people to send it to: the page has no
    /// source of them, and a row with nobody in it is not drawn.
    private func presentQRCode() {
        guard let sheet = makeShareSheet() else { return }
        // The system sheet opens once this one is gone — the profile's
        // hand-off (presenting from a sheet would stack two).
        sheet.onSystemShare = { [weak self] card, image in
            guard let self else { return }
            let activity = UIActivityViewController(
                activityItems: [ShareItemSource(card: card, icon: image), image], applicationActivities: nil
            )
            activity.popoverPresentationController?.sourceItem = self.qrButton
            self.present(activity, animated: true)
        }
        present(sheet, animated: true)
    }

    private func makeShareSheet() -> ShareSheetViewController? {
        guard let shareURL else { return nil }
        let card = ShareCard(
            displayName: headerContent.title,
            handle: headerContent.subtitle,
            avatarURL: nil,
            avatarImage: flagView.image,
            url: shareURL
        )
        return ShareSheetViewController(
            card: card,
            imagePipeline: imagePipeline,
            targeting: nil,
            deviceCornerRadius: ScreenGeometry.cornerRadius(behind: view),
            fallbackWidth: view.bounds.width
        )
    }
    /// What actually COVERS the hosted list right now, top and bottom.
    ///
    /// Not the content inset: this page reserves the header's whole height as
    /// scrollable range, and most of that is room the content scrolls INTO
    /// rather than chrome it hides behind. What genuinely hides a row is the
    /// header band wherever it currently sits — its own height at rest, the
    /// docked selector once it has climbed — and the tab bar at the foot.
    ///
    /// ⚠️ THE TAB BAR IS MEASURED, NOT ASSUMED. It floats: it draws over the
    /// content without insetting it, so `safeAreaInsets.bottom` understates it
    /// by the height of the bar itself (34 against 83 on an iPhone 17 Pro).
    /// Taking the larger of the two means a landing clears whichever is really
    /// in the way.
    private var landingOcclusion: UIEdgeInsets {
        // Measured AT REST (see `restingBarCover`), because at the instant any
        // reveal on this screen asks, the bar has already been taken down.
        let bottom = barCover
        // ⚠️ THE DOCKED BAND, NOT THE HEADER WHERE IT HAPPENS TO BE STANDING.
        //
        // The header is not a permanent occluder: the list scrolls UNDER it and
        // it climbs away, so the room a landing can actually reach is the room
        // left once it has docked. Measured at rest instead — its full height,
        // some 520pt of a 874pt screen — the visible band came out at ~270pt,
        // every Activity card was "taller than the gap", and `offset(toReveal:)`
        // took its align-to-the-top branch and moved nothing. Which is exactly
        // the report: a card left cut off by the tab bar with no scroll at all.
        //
        // The docked band is the navigation bar alone now — no selector lands
        // in it any more. That is what still covers the list once the header
        // has gone.
        // The chrome, not the safe area: a landing stages this page off a
        // window, where the safe area is still zero (`chromeTop`).
        return UIEdgeInsets(top: chromeTop, left: 0, bottom: bottom, right: 0)
    }

    /// Hands both tabs what actually covers them.
    ///
    /// ⚠️ BOTH, not just Activity. The Discover grid has the identical defect —
    /// a 268pt portrait brick also overruns a 163pt band — so fixing the list
    /// alone would leave the grid parking its tapped tile off the screen.
    private func applyLandingOcclusion() {
        let cover = landingOcclusion
        for hosted in hostedPages {
            hosted.setChromeOcclusion(cover)
        }
    }

    /// The header height the pages were last inset by (#1599).
    private var laidOutHeaderHeight: CGFloat = 0

    override func viewDidLayoutSubviews() {
        // The container's pass: the header measured, the pages inset by it,
        // the travel, the detents.
        super.viewDidLayoutSubviews()
        let header = headerHeight
        // ⚠️ A LIST AT REST AT ITS TOP STAYS THERE when the header changes
        // height under it (#1599): the banner going for a text-only place, a
        // page opened alone growing its header as its first posts land. The
        // offset was the old header's; left alone the list opened scrolled
        // by the difference, the identity under the bar.
        let restedAtTop = activityPage.verticalOffset.magnitude < 1 && header != laidOutHeaderHeight
        laidOutHeaderHeight = header
        if restedAtTop { activityPage.restAtTop() }
        // Derived from the safe area, so a rotation or a size change is a
        // different answer. Idempotent — a plain assignment — and
        // deliberately NOT re-measuring `restingBarCover`, which runs during
        // the push when the bar is already down. After the container's
        // occlusion, which it refines with the bar's resting cover.
        applyLandingOcclusion()
        // The rows' height depends on the WIDTH (a card is a fraction of it).
        updateLeadHeight()
        // The foot chrome may have moved at rest (the tab bar collapsing).
        chromeDidMove()
    }

    /// A released pull, or "Try Again": the whole place again.
    override func heroPageRefresh() {
        refresh()
    }

    /// Splits the gallery title's "Name • Kind Cluster" shape into the hero
    /// title's two lines: the name big, the kind whispered above it. A title
    /// with no separator is all name — the hero simply has no kind line.
    static func heroTitleComponents(of title: String) -> (name: String, kind: String?) {
        guard let range = title.range(of: " • ") else { return (title, nil) }
        let name = String(title[..<range.lowerBound])
        let kind = String(title[range.upperBound...])
        return (name, kind.isEmpty ? nil : kind)
    }

    /// Starts the one hydration this screen ever does. Called by the builder
    /// at CREATION, not on first appearance, so the first page is on its way
    /// while the push runs. Idempotent; re-entry is a no-op.
    func beginLoading() {
        guard loadTask == nil else { return }
        loadViewIfNeeded()
        // What the app already holds of every member is drawn now (#1863):
        // the posts, Popular, Recent and the banner, before the hydration —
        // which then lands as a revalidation (an identical corpus publishes
        // nothing).
        if !heldMembers.isEmpty, renderedMembers == nil {
            isShowingHeld = true
            render(heldMembers)
        }
        load()
    }

    /// Every member, as the app held them when the page was made (#1863);
    /// empty unless ALL were held — a partial corpus would draw a partial
    /// Likes total that then jumps.
    private let heldMembers: [GalleryPost]
    /// The page shows `heldMembers`, not yet the hydration: its later pages
    /// wait for the real corpus, and a Likes total it cannot know is a dash.
    private var isShowingHeld = false

    /// Pull-to-refresh, and the failed state's "Try Again" — the profile's
    /// rule (`ProfileViewModel.refresh`): the page REVALIDATES IN PLACE.
    ///
    /// ⚠️ BOTH PAGES CARRIED A `UIRefreshControl` THAT NOTHING ANSWERED. A
    /// release through it started a spinner that never stopped (measured:
    /// still spinning 10s on, `-place-pull-refresh`), a real drag never even
    /// tripped it under the floating header, and "Try Again" was a button
    /// that did nothing. A place's posts move — likes tick, a member is
    /// deleted — so the pull is kept and given the profile's behaviour, its
    /// indicator included (`HeroPullToRefreshView`), rather than removed:
    /// - what is on screen stays until the new hydration lands (no bones);
    /// - an answer identical to the one on screen publishes nothing;
    /// - the spinner stops when the load SETTLES, however it settled —
    ///   landed, identical, failed or superseded.
    ///
    /// Coalesced: a pull while a load is in flight starts nothing, and that
    /// load's settle ends its spinner — including the first hydration's.
    func refresh() {
        guard !isLoading else { return }
        // A page with nothing to keep (it failed) shows that it is trying
        // again.
        if renderedMembers == nil {
            activityPage.render(.loading)
        }
        load()
    }

    /// The one hydration path: the builder's first load and every refresh.
    private func load() {
        isLoading = true
        loadTask = Task { [weak self] in
            guard let self else { return }
            defer { settleLoad() }
            do {
                let members = try await loadPosts()
                guard !Task.isCancelled else { return }
                let wasHeld = isShowingHeld
                isShowingHeld = false
                render(members)
                // Identical to what was held: nothing re-rendered, but the
                // counters and the pages it held back are due now.
                if wasHeld, members == renderedMembers { renderCorpus(reset: false) }
            } catch {
                guard !Task.isCancelled else { return }
                // A revalidation that failed leaves the place it already
                // showed: those posts are still the place's, and replacing
                // them with an error over a pull would trade a stale page for
                // an empty one.
                guard renderedMembers == nil else { return }
                // Say so plainly rather than rendering a dead end.
                activityPage.render(.failed(message: "Couldn't load this place's posts."))
                endBannerWait()
            }
        }
    }

    /// Where every load ends, and so where the spinner stops — a refresh that
    /// brought nothing new publishes nothing, so no render can be the thing
    /// that stops it.
    private func settleLoad() {
        isLoading = false
        pullIndicator.endRefreshing()
    }

    /// One place fans the hydrated corpus out to every surface of the page,
    /// so they can never disagree about what the place contains.
    ///
    /// ⚠️ THE SAME CORPUS AGAIN IS NO NEWS. Compared before anything is
    /// touched: re-rendering identical members would re-rank the Activity
    /// list, reset the counter and fetch and cross-dissolve the banner again
    /// — a landing's worth of work for a refresh that changed nothing.
    private func render(_ members: [GalleryPost]) {
        guard members != renderedMembers else { return }
        // ⚠️ A REFRESH IS A RE-RANKED CORPUS, NOT A PAGE APPENDED. The grid
        // reads a delivery that only ADDS posts as pagination and inserts
        // them at the tail — so a new post more popular than everything on
        // screen landed last (caught by `aRefreshThatBringsNewPostsLandsThemInPlace`).
        // For You says the same on a corpus reset (`onCorpusReset`).
        let isRefresh = renderedMembers != nil
        renderedMembers = members
        renders += 1
        // The place's later pages stay (#643): a refresh is the pins again,
        // and a pin a page had brought is the pin's now.
        let pinned = Set(members.map(\.id))
        extraPosts.removeAll { pinned.contains($0.id) }
        renderCorpus(reset: isRefresh)
        // No pins yet more pages to come (a page opened alone): the banner
        // keeps its skeleton for the first page's top post.
        if !members.isEmpty || !hasMorePosts {
            renderBanner(for: Self.bannerPost(in: Self.gallery(members)), shows: Self.showsBanner(for: members))
        }
    }

    /// Whether the page wears a banner (#1599): not when the place's most
    /// popular post is words.
    private(set) var showsBanner = true

    /// Whether a place with these posts wears a banner: not when its most
    /// popular post — `ranked`'s first — is text-only.
    static func showsBanner(for posts: [GalleryPost]) -> Bool {
        ranked(posts).first.map { $0.kind != .text } ?? true
    }

    /// The pins, then the place's later pages in the server's order (#643),
    /// fanned out to the Popular row, the Recent list and the counters.
    ///
    /// ⚠️ A LATER PAGE IS APPENDED, NOT RE-ORDERED IN: the pins take the
    /// `recent` order and the pages follow in the server's, so a page landing
    /// never moves a card or a tile already on screen.
    private func renderCorpus(reset: Bool) {
        let members = renderedMembers ?? []
        if reset { activityPage.invalidateIncrementalUpdates() }
        // The last stretch of tiles is planned whole only once the place has
        // no page left (`MosaicChunkPlanner`).
        activityPage.setCorpusComplete(!hasMorePosts)
        let recent = Self.recent(members) + extraPosts
        // ⚠️ A PAGE OPENED ALONE HAS NO PINS (a shared link, #985): its first
        // posts are the place's first page, asked for now, behind the
        // skeleton — never the empty state before the server has answered.
        if recent.isEmpty, hasMorePosts, emptyPagesInARow < Self.maxEmptyPagesInARow {
            activityPage.render(.loading)
            loadMorePosts()
        } else {
            activityPage.render(recent.isEmpty
                ? .empty(.init(title: "Nothing has happened here yet"))
                : .content(recent))
        }
        let popular = Self.popularShelf(self.corpus)
        shelf.apply(popular)
        if let presenceScreen { presence.remember(popular.posts.count, screen: presenceScreen, section: "popular") }
        updateLeadHeight()
        // ⚠️ THE WHOLE CORPUS. These are the PLACE's numbers, and a check-in
        // with no photograph is still something that happened here. As many
        // as are loaded: the pins, and the pages read so far.
        let corpus = self.corpus
        likesTotal = Self.aggregatedLikes(of: corpus)
        // A held corpus with a count the app does not know says a dash rather
        // than a total that would then jump (#1863).
        let likesKnown = !isShowingHeld || corpus.allSatisfy { $0.reactionCount != nil }
        headerContent.counterValues = [likesKnown ? CountFormatter.compactString(for: likesTotal) : "—"]
        applyHeaderContent()
    }

    /// The place's next page, once the pins have landed, one at a time: its
    /// new posts appended in place, a failure retried on the next approach.
    /// Internal, not private, for the tests that page a place.
    func loadMorePosts() {
        guard let loadMore, moreLoad == nil, renderedMembers != nil, !isShowingHeld else { return }
        let token: String?
        switch moreCursor {
        case .exhausted: return
        case .start: token = nil
        case .token(let next): token = next
        }
        activityPage.setPaging(true)
        moreLoad = Task { [weak self] in
            let answer = try? await loadMore(token)
            guard let self, !Task.isCancelled else { return }
            moreLoad = nil
            activityPage.setPaging(false)
            // Whatever the answer, a feed waiting on the next page hears it.
            defer { feedContinuation.answered() }
            guard let answer else {
                // Nothing on screen to keep (a page opened alone): say it.
                if corpus.isEmpty { activityPage.render(.failed(message: "Couldn't load this place's posts.")) }
                if (renderedMembers ?? []).isEmpty, extraPosts.isEmpty { endBannerWait() }
                return
            }
            moreCursor = answer.nextPageToken.map(MoreCursor.token) ?? .exhausted
            let known = Set((renderedMembers ?? []).map(\.id) + extraPosts.map(\.id))
            var seen = known
            let fresh = answer.posts.filter { seen.insert($0.id).inserted }
            extraPosts += fresh
            if fresh.isEmpty {
                emptyPagesInARow += 1
            } else {
                emptyPagesInARow = 0
            }
            // A page that ended the place re-plans the tail; one that brought
            // posts appends them. Neither moves a tile already shown.
            if !fresh.isEmpty || !hasMorePosts { renderCorpus(reset: false) }
            // No pins to lead the banner (a page opened alone): the first
            // page's top post does — and the first page, landing under a
            // header that grew with it, starts the list at its top.
            if (renderedMembers ?? []).isEmpty, !fresh.isEmpty {
                renderBanner(for: Self.bannerPost(in: Self.gallery(extraPosts)), shows: Self.showsBanner(for: extraPosts))
                if extraPosts.count == fresh.count, view.window != nil { activityPage.restAtTop() }
            } else if (renderedMembers ?? []).isEmpty, extraPosts.isEmpty,
                      !hasMorePosts || emptyPagesInARow >= Self.maxEmptyPagesInARow {
                // The place ran out with no post at all, or the pages stopped
                // being asked for: no banner is coming.
                endBannerWait()
            }
            // Nothing new but more behind: no row reaches the end to ask, so
            // the next page is asked now — a few times, not forever.
            if fresh.isEmpty, hasMorePosts, emptyPagesInARow < Self.maxEmptyPagesInARow {
                loadMorePosts()
            } else if fresh.isEmpty, hasMorePosts, corpus.isEmpty {
                // Empty pages ran out with nothing shown: the empty state,
                // not a skeleton for ever.
                renderCorpus(reset: false)
            }
        }
    }

    /// The banner wears the TOP media post's cover, as a profile's band card
    /// (`HeroHeaderView`, #1656).
    ///
    /// ⚠️ NO BANNER WHEN THE TOP POST IS WORDS (#1599, the owner 2026-10-22):
    /// the place's most popular post is a text-only one, so the page shows no
    /// picture at all — not the photograph of a post that is not its best —
    /// and the header is a bannerless profile's. A refresh whose top post
    /// kept its cover keeps the picture on screen.
    private func renderBanner(for post: GalleryPost?, shows: Bool) {
        let url = shows ? post?.thumbnailURL : nil
        let showsChanged = shows != showsBanner
        showsBanner = shows
        let wasPending = headerContent.bannerPending
        headerContent.bannerPending = false
        guard url != headerContent.bannerImageURL || wasPending else { return }
        headerContent.bannerImageURL = url
        applyHeaderContent()
        // The header changed height: the list starts again at its top, under
        // the new header (never while the viewer is moving it).
        guard showsChanged, isViewLoaded else { return }
        view.setNeedsLayout()
        view.layoutIfNeeded()
        activityPage.restAtTop()
    }

    /// The posts settled with no banner to show (failed, or none at all):
    /// the banner's skeleton leaves for the bannerless layout.
    private func endBannerWait() {
        guard headerContent.bannerPending else { return }
        headerContent.bannerPending = false
        applyHeaderContent()
    }

    // MARK: - The page's pure rules (tested directly)

    /// The profile's ordering — Discover's AND Activity's: POPULARITY
    /// descending, which on this page means REACTIONS — the place leads
    /// with what it is known for, not what happened last. The trending rule
    /// verbatim (reactions, then recency, then id, so ties are stable),
    /// applied HERE so the screen owns its ordering contract. Client-side
    /// because no ranking RPC exists (`dev/BACKEND_GAPS.md` §14/§18); it
    /// matches the map above by construction — the cluster's pin wears its
    /// most-liked member's face, which is this page's banner AND its first
    /// Gallery tile.
    static func ranked(_ posts: [GalleryPost]) -> [GalleryPost] {
        // Most-reacted first; ties break on publication, then id, so a page
        // append never reshuffles cards already on screen (`sorted(by:)` is
        // not stable).
        posts.sorted {
            ($0.reactionCount ?? 0, $0.publishedAtMS, $0.id.rawValue)
                > ($1.reactionCount ?? 0, $1.publishedAtMS, $1.id.rawValue)
        }
    }

    /// Discover's corpus: the ranking, minus what a GRID cannot draw.
    ///
    /// ⚠️ MEDIA ONLY (product call). A text post has no cover, so as a tile it
    /// is a coloured rectangle with a caption at a size nobody reads — and this
    /// grid is the place's shop window. Its words are not lost: Activity shows
    /// every kind, as cards, at a size where they are the point.
    ///
    /// Kept as a filter over `ranked` rather than a filter at the source,
    /// because the ORDER is the same contract either way — and because the
    /// numbers and the Activity column are still drawn from the whole corpus.
    static func gallery(_ posts: [GalleryPost]) -> [GalleryPost] {
        ranked(posts).filter { $0.kind != .text }
    }

    /// The banner's subject: the top post of the GALLERY — "the previous
    /// cycle's top post" once cycles exist on the wire; until then the
    /// highest-engagement member IS the standing cycle winner.
    ///
    /// ⚠️ Asked of the gallery rather than of the whole corpus, so that the
    /// three faces this page and the map show for one place stay the same
    /// picture: the cluster's pin wears its most-liked MEDIA member, which is
    /// this banner and Discover's first tile. Passed the full corpus instead,
    /// a place whose loudest post is a check-in would show a neutral banner
    /// over a grid whose first tile is the photograph the pin is wearing.
    static func bannerPost(in ranked: [GalleryPost]) -> GalleryPost? {
        ranked.first
    }

    /// Everything loaded: the pins, then the pages read so far.
    private var corpus: [GalleryPost] { (renderedMembers ?? []) + extraPosts }

    /// The Popular row: the place's most liked posts — `ranked`, the rule
    /// the banner and the map's pin already lead with — every kind, the first
    /// `limit` (all of them for the pushed list).
    /// The Popular shelf over `corpus` (the shelf contract, #1671): the
    /// `popularRowCount` most liked posts, its rows ending on "View all" only
    /// when the Popular list holds more than those — a place with three
    /// posts shows three, and no chevron.
    static func popularShelf(_ corpus: [GalleryPost]) -> PostShelfSection.Model {
        let ranked = popular(corpus, limit: nil)
        return PostShelfSection.Model(
            title: "Popular",
            posts: Array(ranked.prefix(popularRowCount)),
            hasMore: ranked.count > popularRowCount
        )
    }

    static func popular(_ posts: [GalleryPost], limit: Int?) -> [GalleryPost] {
        let ordered = ranked(posts)
        return limit.map { Array(ordered.prefix($0)) } ?? ordered
    }

    /// How much a day of age weighs against engagement in `recent`.
    static let recentDayWeight = 0.5

    /// The Recent list: a light For You rule rather than a strict date order
    /// (the owner, 2026-10-16 — a For You in disguise, not called one).
    /// Engagement (likes, comments counted twice) on a log scale, less half a
    /// point per day older than the place's newest post: a post a few days
    /// old with far more engagement climbs over yesterday's quiet one, a week
    /// old needs a great deal. Ties go to the newer, then the id, so the
    /// order is stable.
    static func recent(_ posts: [GalleryPost]) -> [GalleryPost] {
        guard let newest = posts.map(\.publishedAtMS).max() else { return [] }
        func score(_ post: GalleryPost) -> Double {
            let ageDays = Double(newest - post.publishedAtMS) / 86_400_000
            let engagement = log1p(Double(post.reactionCount ?? 0) + 2 * Double(post.commentCount ?? 0))
            return engagement - ageDays * recentDayWeight
        }
        return posts.map { ($0, score($0)) }.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            if lhs.0.publishedAtMS != rhs.0.publishedAtMS { return lhs.0.publishedAtMS > rhs.0.publishedAtMS }
            return lhs.0.id.rawValue < rhs.0.id.rawValue
        }.map(\.0)
    }

    /// The place's likes: every member's, summed — client-side, since
    /// counter.v1 has no place entity to ask (`dev/BACKEND_GAPS.md`). Missing
    /// values count as zero rather than poisoning the sum — a counter the
    /// read-model never projected is absence, not information.
    static func aggregatedLikes(of posts: [GalleryPost]) -> Int64 {
        posts.reduce(0) { $0 + ($1.reactionCount ?? 0) }
    }

    /// The Recent list as rendered — for the tests that pin its order
    /// without reaching into the page.
    var renderedActivity: [GalleryPost] { activityPage.posts }
    /// The Popular row as rendered, same purpose.
    var renderedPopular: [GalleryPost] { shelf.cards }

    // MARK: - The navigation bar

    /// The bar, left to right: back chevron · selector (docked only) ·
    /// dynamic space · points balance. The star and the QR code are the row
    /// under the identity again (#1598).
    private func configureNavigationItems() {
        configureActionRow()
        configureWalletBadge()
        applyTrailingItems()
    }

    /// ⚠️ IN ITS OWN BUBBLE: `sharesBackground = false` (#1304).
    private func applyTrailingItems() {
        let items = [walletItem].compactMap { $0 }
        for item in items { item.sharesBackground = false }
        // Through the toasts' door (#1420, #1679).
        setOwnTrailingBarItems(items, animated: false)
    }

    /// The viewer's spendable points, in the toolbar — the fifth host of one
    /// badge (the map, For You, the profile, the post screen, and here).
    ///
    /// Built in this package rather than through the shell's
    /// `WalletBadgeInstaller`, for the reason the post screen is: a pushed
    /// screen owns its own navigation item, and what the installer exists to
    /// share — the freshness rules — is two closures here.
    private func configureWalletBadge() {
        guard let wallet, showsBalance else { return }
        // A badge with no sheet behind it is a read-out, not a control.
        walletBadge.isUserInteractionEnabled = makeWalletSheet != nil
        walletBadge.addAction(
            UIAction { [weak self] _ in
                guard let self, let sheet = self.makeWalletSheet?() else { return }
                self.present(sheet, animated: true)
            },
            for: .primaryActionTriggered
        )
        // ⚠️ A GROWN COUNT NEEDS A FRESH WRAPPER. Re-assigning the same item
        // hands the bar the same wrapper at the same frozen size (measured on
        // the post screen: "120" still came back wrapped), so a new item is
        // the only thing a bar measures anew.
        walletBadge.onFittedWidthChange = { [weak self] in
            guard let self else { return }
            self.walletItem = self.makeWalletItem()
            self.applyTrailingItems()
        }
        walletItem = makeWalletItem()
        refreshWalletBadge()
        // Spends and claims wherever they happen — a boost in the feed pushed
        // over this page, a claim taken on the map beneath it.
        walletObservation = wallet.changes.observeOnMain { [weak self] in
            self?.refreshWalletBadge()
        }
    }

    private func makeWalletItem() -> UIBarButtonItem {
        let item = BarItems.container(id: BarItems.SharedID.walletBalance, view: walletBadge)
        item.accessibilityLabel = "Likes balance"
        return item
    }

    private func refreshWalletBadge() {
        guard let wallet else { return }
        let snapshot = wallet.snapshot()
        walletBadge.update(
            balance: snapshot.balance,
            // A badge with no sheet to open must not advertise a claim the
            // viewer has no way to take from here.
            claimAvailable: makeWalletSheet != nil && snapshot.claimAvailable,
            claimProgress: snapshot.claimCountdown.map {
                WalletBadgeButton.ClaimProgress(fraction: $0.fraction, remaining: $0.remaining)
            }
        )
    }

    // MARK: - Opening a tile

    private func openTile(
        at index: Int, in grid: PostGridPageView?, showingComments: Bool = false
    ) {
        // One opening at a time — before anything below claims the tile.
        guard let grid,
              navigationController.map({ PostOpening.canOpen(from: self, on: $0) }) ?? true
        else { return }
        let posts = grid.posts
        guard posts.indices.contains(index) else { return }
        let tapped = posts[index]
        let stream = Array(posts[index...].prefix(Self.seedWindow))
        // On past the window into the place's next pages (#643); nil when
        // the pins are the whole place.
        var continuation: SnapFeedContinuation?
        if loadMore != nil {
            continuation = { [weak self] after in await self?.feedContinuation.postIDs(after: after) }
        }
        // ⚠️ THE ONE TILE CONTRACT (#1270, epic #1269): the page describes its
        // tile — take-off playing, the playhead continued on a same-post
        // close, the tile's own parked clip after paging on, the words faded
        // in on a close. Closed by `viewDidAppear`'s `endPlaybackHandoff`.
        let origin = grid.heroOrigin(
            opening: tapped, stream: stream, in: view,
            // A tile of words opens through its window; a row of words pushes
            // natively and needs none (#2243, #2290).
            textReveal: textTileReveal(for: tapped, in: grid),
            // A TEXT post's page IS its thread — see `opensComments`.
            opensComments: showingComments && tapped.kind != .text,
            // This page manages its own freeze (`clearLandingConcealment`).
            pinsBeforeClose: false,
            continuation: continuation
        )
        continuationGrid = grid
        // Remembered for the CLOSE: a flight opened from this page has a tile
        // to go home to — see `cardCloseGeometry`. Cleared when this page is
        // the screen again (`viewDidAppear`), so a stale departure can never
        // answer for a later flight that came from somewhere else.
        departure = .list(tapped.id)
        openPost(self, origin, stream.map(\.id))
    }

    /// Which posts on this screen are even CANDIDATES for a window.
    ///
    /// Pure and apart from the view for the reason the other two rules on this
    /// screen are: both ways of getting it wrong are silent. A media row handed
    /// a window would open a card onto a photograph the card does not draw; a
    /// text row denied one keeps the plain push, which is a perfectly good
    /// slide and looks like nothing is broken — which is exactly how it went
    /// unnoticed on this surface in the first place.
    ///
    /// `onListTab` rather than "which tab is up": Discover is a GRID, whose
    /// text posts are tiles with no caption to open out of, and a future third
    /// tab must not inherit a window by sitting at the right index.
    static func textWindowIsAvailable(for post: GalleryPost, onListTab: Bool) -> Bool {
        onListTab && post.kind == .text
    }

    /// The window a text TILE of the Activity list opens through, or nil for
    /// anything else — which keeps the plain push (or the flight) as the
    /// honest floor.
    ///
    /// Only the Activity tab can produce one: Discover is `.grid`, whose text
    /// posts are tiles with no caption to open out of. Asked of the page that
    /// was actually tapped rather than assumed, so a future third tab cannot
    /// inherit a window it cannot draw.
    ///
    /// ⚠️ NO WINDOW FOR A ROW since #2290. A text ROW opened through a
    /// marker-shaped window grown from its card; a list's row of words opens
    /// with the native push now (`PostGridPageView.opensWithNativePush`), whose
    /// close is the native pop (`presentSnapFeedHero` ignores the window for
    /// it), so the row's window was built for nothing. A media row's
    /// flight-opened close lands through this page's own `CardCloseLanding`.
    private func textTileReveal(
        for post: GalleryPost, in grid: PostGridPageView
    ) -> TextRevealOrigin? {
        // ⚠️ THE MODEL SAYS WHAT THE POST IS, the page only says whether it can
        // be described. Asking `heroAppearance` for the first half conflates
        // "has no media" with "has no realized cell", and an off-screen MEDIA
        // row would answer the same as a text one. The rect stays a question
        // for the page — a window needs somewhere to open from, and nil there
        // is the documented plain-push floor.
        guard Self.textWindowIsAvailable(for: post, onListTab: grid === activityPage),
              grid.rowFrame(for: post.id, in: grid) != nil
        else { return nil }
        let anchor = post.id
        // A TILE of the list's mosaic (or a paired card) opens through its
        // own window — its shape and ground, nothing to align.
        if grid.drawsAsTile(anchor) {
            return grid.tileWindow(
                for: post,
                willStageDismissal: { [weak self] in
                    guard let self else { return }
                    view.layoutIfNeeded()
                    activityPage.beginHeroFreeze()
                    activityPage.revealPost(anchor, clearing: landingOcclusion)
                    view.layoutIfNeeded()
                },
                dismissalDidEnd: { [weak self] committed in
                    guard let self else { return }
                    activityPage.endHeroFreeze()
                    if !committed { activityPage.clearRevealConcealment() }
                }
            )
        }
        // A row of words opens and closes natively (#2243, #2290): no window.
        return nil
    }
}

// MARK: - The close home to this page

/// Where a post opened from THIS page closes: home to the tile or the card it
/// left. `RowCardCloseLanding.cardCloseLanding` asks the presenter first, so
/// this page answers for its own closes; a close with no departure here has
/// nowhere to land, and `nil` selects the plain slide.
extension PlaceProfileViewController: CardCloseLanding {
    func cardCloseGeometry(dismissing feed: UIViewController) -> RevealGeometry? {
        switch departure {
        case .list(let id):
            return tileCardCloseGeometry(dismissing: feed, departing: id)
        case .card(let origin):
            // Home to the Popular card it left, through the window its
            // origin described.
            return revealGeometry?(feed, origin)
        case nil:
            return nil
        }
    }

    func clearLandingConcealment() {
        // BOTH channels, on BOTH pages: the flight hid the departure at the
        // push and only its own return puts that back, so a visit that ends on
        // a text post — closed by the card driver — would leave it blank. Which
        // page held it depends on which tab the viewer opened from, and by the
        // time this runs that is no longer a question worth asking.
        for hosted in hostedPages {
            let grid = hosted
            grid.clearRevealConcealment()
            grid.clearHeroConcealment()
            grid.endHeroFreeze()
        }
        shelf.clearConcealments()
    }

    /// The close for a flight this page itself opened: home to the very tile
    /// the viewer tapped, on the tab they tapped it on.
    ///
    /// ⚠️ NO SUBSTITUTION: the viewer chose the tile, and the product rule for
    /// this screen is that the arrival is always the post the flight opened.
    /// A ranked list is also not free to be re-pointed into.
    ///
    /// ⚠️ THE FLIGHT'S CONCEALMENT COMES OFF FIRST, before anything is
    /// measured. The push hid the departure through the HERO channel
    /// (`setHeroHidden`), and only the flight's own return leg pays that back —
    /// a return this close is replacing. Left alone the window shrinks onto a
    /// hole, and the restore must land a beat BEFORE the window retires, never
    /// after: at the landing rect the cell and the window are identical, so
    /// swapping them inside one transaction is invisible while doing it in two
    /// is a flash of empty grid.
    ///
    /// The REVEAL's own channel then takes over and hides the same cell for the
    /// length of the close, which is what stops it showing beside the window.
    /// (That channel used to resolve a list-row cell only, so on the Discover
    /// grid both its hide and its restore landed on nothing — fixed in
    /// `setRevealConcealed`, which now switches on the cell like the hero
    /// channel beside it always has.)
    private func tileCardCloseGeometry(
        dismissing feed: UIViewController, departing anchor: PostID
    ) -> RevealGeometry? {
        let grid = activityPage
        grid.clearHeroConcealment()
        stageActivityLanding(for: anchor)
        guard let post = grid.post(for: anchor),
              grid.rowFrame(for: anchor, in: grid) != nil
        else {
            debugLogLanding("no realized departure for \(anchor.rawValue)")
            return nil
        }
        debugLogLanding("landing on its own departure \(anchor.rawValue)")
        let staged: () -> Void = { [weak self] in
            guard let self else { return }
            // And again, for the same reason: the pass that SETS an offset
            // does not realize the cells at it.
            activityPage.clearHeroConcealment()
            stageActivityLanding(for: anchor)
        }
        let ended: (Bool) -> Void = { [weak self] committed in
            guard let self else { return }
            activityPage.endHeroFreeze()
            if !committed { activityPage.clearRevealConcealment() }
        }
        // A mosaic TILE (or a paired card) closes as its own window — its
        // shape, its ground, its corner.
        let origin: TextRevealOrigin
        if grid.drawsAsTile(anchor),
           let window = grid.tileWindow(for: post, willStageDismissal: staged, dismissalDidEnd: ended) {
            origin = window
        } else {
            origin = TextRevealOrigin(
                rowFrame: { [weak self] space in self?.activityPage.rowFrame(for: anchor, in: space) },
                // No cut: a row's caption belongs to the DEPARTURE post while
                // the page being closed may be showing a different one.
                captionEnd: nil,
                depthView: { [weak self] in self?.activityPage },
                makeDismissStandIn: { [weak self] _ in
                    // The settled post is deliberately ignored — this window
                    // closes onto what the viewer opened.
                    self?.activityPage.makeDismissStandIn(for: anchor)
                },
                // ⚠️ FALSE: a caption measured on one post cannot align a
                // page showing another.
                alignsPageToSource: false,
                // The media fills the window, always — `RevealPageFit.covering`.
                pageFit: .covering,
                fill: PostGridListRowCell.cardFillColor,
                setConcealed: { [weak self] concealed in
                    self?.activityPage.setRevealConcealed(concealed, for: anchor)
                },
                willStageDismissal: { _ in staged() },
                dismissalDidEnd: ended
            )
        }
        return revealGeometry?(feed, origin)
    }
}

extension PlaceProfileViewController {
    /// `-grab-log`: why a text close did or did not get its card. The two
    /// outcomes are indistinguishable on screen — a plain slide is what a
    /// refusal looks like, and it is also a perfectly good animation — so the
    /// reason has to be said out loud or a regression here is invisible.
    private func debugLogLanding(_ message: @autoclosure () -> String) {
        #if DEBUG
        guard LaunchArgument.grabLog.isPassed() else { return }
        print("[place-landing] \(message())")
        #endif
    }

    /// Puts this page on its Activity tab with `anchor`'s card on screen —
    /// the landing a close aims at. Idempotent: it is run once to measure and
    /// again to land.
    private func stageActivityLanding(for anchor: PostID) {
        loadViewIfNeeded()
        // ⚠️ LAY OUT BEFORE REVEALING, and this ordering is the whole of it.
        // `revealPost` asks the collection view for the landing row's layout
        // attributes; on a page that has only just been given a size those
        // are nil, so the scroll goes nowhere and the row is never realized —
        // measured as "no realized row" on the FIRST ask and a correct row on
        // the second, which is what made the close silently fall back to a
        // slide every time.
        view.layoutIfNeeded()
        activityPage.beginHeroFreeze()
        activityPage.revealPost(anchor, clearing: landingOcclusion)
        // And again: cells at the landed offset are realized by the pass
        // AFTER it is set, never by the one that set it.
        view.layoutIfNeeded()
    }
}

#if DEBUG
extension PlaceProfileViewController {
    /// The header's top, from the screen's — negative while collapsed,
    /// positive under a pull-down. After a layout pass.
    var debugHeaderConstant: CGFloat {
        view.layoutIfNeeded()
        return headerHost.frame.minY
    }
    /// The dock line, as the coordinator computed it for this layout.
    var debugHeaderTravel: CGFloat { headerTravel }
    /// The detents the list rests on — the profile's (#1599, #1656).
    var debugSnapDetents: (all: [CGFloat], catching: [CGFloat]) {
        (activityPage.snapDetents, activityPage.catchDetents)
    }
    /// The identity's fade at the dock.
    var debugIdentityAlpha: CGFloat { heroHeader.alpha }
    var debugLandingOcclusion: UIEdgeInsets { landingOcclusion }
    var debugHeaderBottom: CGFloat { headerHost.frame.maxY }
    /// The hero header the page wears (#1656), for a test that reads it.
    var debugHeader: HeroHeaderView { heroHeader }
    /// What the header was last handed.
    var debugHeaderContent: HeroHeaderContent { headerContent }
    /// The flag standing in the header's disc.
    var debugFlag: UIImageView { flagView }
    /// The bar's trailing items, rightmost first (#1304).
    var debugTrailingItems: [UIBarButtonItem] { ownTrailingBarItems }
    /// The row's controls, each nil when its seam is (#1598).
    var debugQRButton: AppIconButton? { qrButton.superview == nil ? nil : qrButton }
    var debugDockPinButton: AppButton? { dockPinButton.superview == nil ? nil : dockPinButton }
    var debugActionRowFrame: CGRect { heroHeader.convert(heroHeader.debugTrayFrame, to: view) }
    var debugIsDocked: Bool { isDocked }
    /// The share sheet the QR bubble opens.
    func debugMakeShareSheet() -> ShareSheetViewController? { makeShareSheet() }
    var debugHasBannerPicture: Bool { heroHeader.debugBannerHasPicture }
    /// Drives the header the way a scroll does, which the simulator cannot.
    func debugApplyHeaderOffset(_ travelled: CGFloat) { applyHeaderOffsetNow(travelled) }
    /// The name's frame, in the view's space.
    var debugNameFrame: CGRect { heroHeader.convert(heroHeader.debugNameFrame, to: view) }
    /// The identity row — the flag and, beside it, the name over the
    /// counters — in the view's space.
    var debugIdentityFrame: CGRect {
        heroHeader.convert(heroHeader.debugAvatarFrame.union(heroHeader.debugStatsFrame), to: view)
    }
    var debugMetricsFrame: CGRect { heroHeader.convert(heroHeader.debugStatsFrame, to: view) }
    /// Where the list rests, from its top (#1610).
    var debugActivityOffset: CGFloat { activityPage.verticalOffset }
    var debugLikes: Int64 { likesTotal }
    /// How many hydrations reached the page — a refresh that brought the same
    /// members must leave it where it was.
    var debugRenderCount: Int { renders }
    /// A finger pulls the page `distance` past its top and lets go, through
    /// the screen's own pull path and the app's rule (#2235).
    func debugReleasePull(by distance: CGFloat = HeroPullToRefreshView.threshold + 40) {
        loadViewIfNeeded()
        debugFingerPull(by: distance)
    }
    /// Whether the page leads with the Popular row and titles its list
    /// Recent.
    var debugSectionTitles: (row: String, list: String) { (shelf.title, lead.listTitle) }
    /// The Popular shelf (#1296), for tests.
    var debugShelf: PostShelfSection { shelf }
    /// Taps Popular card `index` through the row's own handler.
    func debugOpenPopularCard(at index: Int) -> Bool {
        guard shelf.cards.indices.contains(index) else { return false }
        openCard(at: index)
        return true
    }
    /// Taps Recent item `index` through the page's selection path, the one
    /// a finger reaches. False while it is not loaded yet.
    func debugOpenTile(at index: Int) -> Bool {
        activityPage.debugSelectItem(at: index)
    }
    /// Taps a section title, as a finger does.
    func debugTapPopularTitle() { pushPopularList() }
    func debugTapRecentTitle() { pushGallery() }
    /// Whether the pull's spinner is still turning.
    var debugIsRefreshing: Bool { pullIndicator.debugIsRefreshing }
    /// Whether any page still carries a stock `UIRefreshControl`.
    var debugPagesCarryRefreshControl: Bool { activityPage.debugHasRefreshControl }
    var debugIsLoading: Bool { isLoading }
    var debugHeroName: String? { headerContent.title }
    /// Drives the active page to a travel offset through the same path a
    /// finger's scroll reports through.
    func debugScrollActivePage(to offset: CGFloat) {
        activityPage.setVerticalOffset(offset)
        applyHeaderOffsetNow(activityPage.verticalOffset)
    }
}
#endif

// MARK: - The hero page's tabs

/// A place page's tabs: one page today, its posts — Popular over Recent. The
/// container supports more, with a selector at the foot (#1656); no place has
/// any yet.
enum PlaceProfileTab: Equatable {
    case posts
}

// MARK: - How it is left (#1144)

extension PlaceProfileViewController: StackScreen {
    /// UIKit's back button and swipe: the page has no gesture of its own.
    var leaving: ScreenLeaving { .nativeBack }
}
