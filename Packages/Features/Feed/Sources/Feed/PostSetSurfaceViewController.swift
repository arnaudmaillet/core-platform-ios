import CoreContracts
import CoreModels
import CoreStorage
import DesignSystem
import FeedInterface
import LaunchArguments
import MediaPlayback
import PostGrid
import MediaCore
import PostSurfaces
import UIKit

/// A `PostGridPageView` over an arbitrary set of post ids, vended across the
/// feature seam.
///
/// # Why this is thin
///
/// Everything it does already existed. `PostGridPageView` is the component both
/// For You tabs were (until #2453) — one type, two styles — and
/// `PlaceProfileViewController` already drives it over a fixed id set with
/// `render(.content(posts))` and no view model behind it. The hydration is the
/// same one the place profile
/// runs: a fixed-set provider through `DiscoverRepository`, then one batched
/// counter read, so every member is a cache hit against what the feed already
/// holds.
///
/// ⚠️ IT PLAYS, AND IT DID NOT. `PostGridPageView` takes an optional
/// `VideoPlaybackController`, and this passed `nil` on the argument that the
/// player pool is app-wide, that its budget is the tightest thing the hero
/// suite measures, and that one tab of a pushed screen is not where the
/// remaining loans belong.
///
/// That was the wrong trade to make quietly. These pages ARE the grid For
/// You's tabs were: a viewer scrolling search results read the same rows they
/// read on the feed, and clips that stay frozen there make the surface look
/// broken rather than frugal. The pool is handed over now, and the page's own
/// autoplay reconcile — the same one For You ran, with the same fling gate and
/// the same visibility rules — decides what plays.
///
/// ⚠️ WHAT THIS COSTS IS REAL AND IS NOT PAID HERE. The pool is shared, and
/// `HeroSoak`'s `players<=6` is already red on develop for reasons that predate
/// this screen (the profile gallery holds loans for a tab nobody opened). Two
/// more grids that can borrow makes a tight budget tighter. The honest position
/// is that the surface should behave like the feed and the pool accounting is a
/// separate, already-open problem — not that this screen should be the one to
/// go without.
@MainActor
final class PostSetSurfaceViewController: UIViewController, PostSetSurface {
    var viewController: UIViewController { self }

    private let page: PostGridPageView
    /// The page's warm of its visible posts' first comments (#2002).
    var postOpenWarm: PostOpenWarm? {
        get { page.postOpenWarm }
        set { page.postOpenWarm = newValue }
    }
    private let style: PostSetSurfaceStyle
    private let hydrate: ([PostID]) async -> [GalleryPost]

    // MARK: Discover (#629)

    /// `.discover`'s leading header: For You's own rows view, with only its
    /// card row ("Following" there, the caller's title here) and the list's
    /// title under it. Nil for the other styles.
    /// The lead (`.discover` only, #1271): one shelf of posts over the list's
    /// title.
    private var shelf: PostShelfSection?
    private var lead: GridLeadStack?
    /// The lead row's ids, so an identical re-show is not a re-fetch.
    private var leadIDs: [PostID] = []
    private var leadTask: Task<Void, Never>?
    /// See `PostSetSurface.onLeadRowTitleTapped`.
    var onLeadRowTitleTapped: (() -> Void)? {
        // The shelf's title, and the chevron card ending its rows, act only
        // while the host gives them something to do (#1296).
        didSet {
            shelf?.onViewAll = onLeadRowTitleTapped.map { _ in { [weak self] in self?.onLeadRowTitleTapped?() } }
        }
    }
    /// The media gallery "View all" pushes — For You's own, made by the
    /// builder, which holds what its header needs.
    var makeGallery: (() -> DiscoverGalleryViewController)?
    /// The gallery while it is up, so later pages reach it.
    private weak var gallery: DiscoverGalleryViewController?
    private var loadTask: Task<Void, Never>?
    /// The ids currently on screen, so an identical re-show is not a re-fetch.
    private var shownIDs: [PostID] = []
    /// The posts hydrated for `shownIDs`, in their order — what a next page
    /// is appended to (#579).
    private var shownPosts: [GalleryPost] = []

    /// The cards' like chips and live counts (#896): For You's own binding,
    /// so a post liked in the feed opened from a search result shows the
    /// same count on the result, and a like on a result's card is the
    /// rail's stake. Nil: the cards keep the counts they loaded.
    var staking: PostCardStaking? {
        didSet {
            page.staking = staking
            shelf?.staking = staking
        }
    }

    /// The cards' menus' "Turn on / off notifications" (#2715): the app's
    /// one store. Nil: no row.
    var commentFollows: PostCommentFollowStore? {
        didSet {
            page.commentFollows = commentFollows
            shelf?.commentFollows = commentFollows
        }
    }

    /// The cards' author bands' relation mark and "+" (#2300): For You's
    /// own binding, the app's one.
    var authorMarks: PostAuthorMarks? {
        didSet {
            page.authorMarks = authorMarks
            shelf?.authorMarks = authorMarks
        }
    }

    /// See `PostSetSurface.onNearEnd`.
    var onNearEnd: (() -> Void)?
    /// See `PostSetSurface.onRetry`.
    var onRetry: (() -> Void)?

    /// See `PostSetSurface.setHasMore` — whether the caller has another page.
    private(set) var hasMore = false
    /// The answer to a feed opened from one of these tiles (#638).
    private lazy var feedContinuation = GridFeedContinuation(
        ids: { [weak self] in self?.shownIDs ?? [] },
        hasMore: { [weak self] in self?.hasMore ?? false },
        askMore: { [weak self] in self?.onNearEnd?() }
    )

    /// Opens a post WITH a flight. Supplied by the builder, which owns the
    /// snap feed and the transition — the same closure the place profile is
    /// handed, and for the same reason: this file describes a departure, and
    /// something else knows how to fly from one.
    var openPost: ((UIViewController, SnapFeedHeroOrigin, [PostID]) -> Void)?

    /// How many posts follow the tapped one into the feed. The place profile's
    /// number, because this is the same kind of doorway: enough to page
    /// through without a fetch, not so many that the seed costs more than the
    /// open saves.
    private static let seedWindow = 12

    init(
        style: PostSetSurfaceStyle,
        imagePipeline: ImagePipeline,
        videoPlayback: VideoPlaybackController?,
        bookmarks: PostBookmarkStore,
        withheldPosts: UnavailablePosts,
        held: @escaping @MainActor (PostID) -> GalleryPost? = { _ in nil },
        hydrate: @escaping ([PostID]) async -> [GalleryPost]
    ) {
        self.held = held
        page = PostGridPageView(
            imagePipeline: imagePipeline,
            style: Self.pageStyle(for: style),
            videoPlayback: videoPlayback,
            bookmarks: bookmarks,
            withheldPosts: withheldPosts
        )
        self.style = style
        self.hydrate = hydrate
        if style == .discover {
            let shelf = PostShelfSection(imagePipeline: imagePipeline, videoPlayback: videoPlayback, bookmarks: bookmarks)
            // The room is the skeleton's from the start, the bones only after
            // the gate's delay (#1773, #1770).
            shelf.bonesVisible = false
            self.shelf = shelf
            lead = GridLeadStack(sections: [shelf])
        }
        super.init(nibName: nil, bundle: nil)
    }

    /// A held post per id, synchronously, in `ids`' order (#1863): the feed's
    /// cache, then the app's store (`FeedFeatureBuilder.heldGalleryPost`).
    private let held: @MainActor (PostID) -> GalleryPost?

    private func knownPosts(_ ids: [PostID]) -> [GalleryPost] {
        ids.compactMap(held)
    }

    /// The lead row's bones on the kit's timing (#1770): none for posts that
    /// hydrate at once, held their minimum once up. Injectable so a test
    /// steps it.
    var skeletonClock: LoadingClock = .system
    private lazy var leadGate: SkeletonGate = {
        let gate = SkeletonGate(clock: skeletonClock)
        gate.onSkeletonChange = { [weak self] shows in self?.shelf?.bonesVisible = shows }
        return gate
    }()

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The page each surface style is. Pure, for tests.
    nonisolated static func pageStyle(for style: PostSetSurfaceStyle) -> PostGridPageView.Style {
        switch style {
        case .cards: .list
        case .gallery: .grid
        case .discover: .discover
        }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // The plain page the post lists lie on (#2243) — see `Surface`.
        view.backgroundColor = Surface.plainPage
        page.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(page)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: view.topAnchor),
            page.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            page.bottomAnchor.constraint(equalTo: view.bottomAnchor)
        ])
        page.onItemTapped = { [weak self] index in self?.openTile(at: index) }
        page.onNearEnd = { [weak self] in self?.onNearEnd?() }
        // ⚠️ The page's `onRefresh` is BOTH its failed state's Try Again and
        // its pull-to-refresh (#798). Unset, the Try Again was a button with
        // nothing behind it, and a pull left the spinner turning for good. The
        // caller decides whether there is anything to ask again for; the
        // spinner ends at once either way, because the answer, if one comes,
        // arrives through `show` like any other.
        page.onRefresh = { [weak self] in
            self?.page.endRefreshing()
            self?.onRetry?()
        }
        if style == .discover { wireDiscover() }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        // The rows' height depends on the WIDTH (a card is a fraction of it).
        updateLeadHeight()
    }

    // MARK: - Discover (#629)

    /// For You's coupling of its rows and its list, verbatim in shape (the
    /// tab is gone since #2453; the place page's `wireRails` is the other
    /// copy): the header's taps, the cards' flights, and ONE player budget the
    /// two share — the list leaves the players the row has claimed
    /// (`PostGridPageView.playerReserve`).
    private func wireDiscover() {
        guard let shelf, let lead else { return }
        shelf.visibleBand = { [weak self] in self?.visibleBand() }
        lead.onHeightChange = { [weak self] in self?.updateLeadHeight() }
        // A card's flight is the SHELF's (#1271). Pushed: the page pins from
        // the tap and hands the inset back in `viewDidAppear` (#924).
        shelf.heroContext = .init(page: page, host: view, thawsOnLanding: false, seedWindow: Self.seedWindow)
        shelf.shouldOpen = { [weak self] in
            guard let self, openPost != nil else { return false }
            return navigationController.map { FeedFeatureBuilder.canOpen(from: self, on: $0) } ?? true
        }
        shelf.onOpen = { [weak self] open in
            guard let self, let openPost else { return }
            #if DEBUG
            PushedListJumpTrace.mark("search card open", page: page, host: view)
            #endif
            page.openHoldingStill(from: stackScreen) { openPost(self, open.origin, open.stream.map(\.id)) }
        }
        lead.onListTitleTapped = { [weak self] in self?.pushGallery() }
        lead.listTitleAccessibilityHint = "Shows every post"
        page.onViewAllTapped = { [weak self] in self?.pushGallery() }
        page.onAutoplayReconcile = { [weak self] allowingStarts in
            self?.shelf?.updateAutoplay(allowingStarts: allowingStarts, notifiesClaimChange: false)
        }
        page.playerReserve = { [weak self] in self?.shelf?.claimedPlayers ?? 0 }
        shelf.onPlayerClaimChange = { [weak self] in self?.page.updateAutoplay() }
    }

    func setSectionTitles(row: String, list: String) {
        shelf?.title = row
        lead?.listTitle = list
    }

    func showLeadRow(_ state: PostSetSurfaceState, hasMore: Bool) {
        loadViewIfNeeded()
        guard let shelf else { return }
        guard case .posts(let ids) = state, !ids.isEmpty else {
            leadIDs = []
            leadTask?.cancel()
            leadGate.finish { [weak self] in
                self?.shelf?.isLoading = false
                self?.shelf?.render([])
                self?.updateLeadHeight()
            }
            return
        }
        // Said with every answer: a later page can turn it on for the same
        // posts.
        shelf.hasMore = hasMore
        guard ids != leadIDs else { return }
        leadIDs = ids
        leadTask?.cancel()
        // Its title over skeleton cards while the posts hydrate (#1296) — a
        // row whose posts are known (#1773), its bones on the gate (#1770).
        // Every post already held (#1863): the row is drawn now, no bones;
        // the hydration below still lands, for the counters.
        let known = knownPosts(ids)
        if known.count == ids.count {
            shelf.render(known)
            shelf.isLoading = false
        } else {
            shelf.isLoading = true
            leadGate.begin()
        }
        updateLeadHeight()
        leadTask = Task { [weak self] in
            guard let self else { return }
            let posts = await self.hydrate(ids)
            guard !Task.isCancelled, self.leadIDs == ids else { return }
            let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            // The posts land once the bones have had their minimum.
            self.leadGate.finish { [weak self] in
                guard let self, self.leadIDs == ids else { return }
                self.shelf?.render(ids.compactMap { byID[$0] })
                self.shelf?.isLoading = false
                self.updateLeadHeight()
                #if DEBUG
                self.openCardForQAIfRequested()
                #endif
            }
        }
    }

    #if DEBUG
    /// The lead row with nothing past its posts — tests' shorthand.
    func showLeadRow(_ state: PostSetSurfaceState) {
        showLeadRow(state, hasMore: false)
    }

    /// The lead row's posts as drawn, for tests.
    var debugLeadRowIDs: [PostID] { shelf?.cards.map(\.id) ?? [] }
    /// The posts the page shows — tests (#1863).
    var debugShownPostIDs: [PostID] { shownPosts.map(\.id) }
    /// The lead's shelf (#1296), for tests.
    var debugShelf: PostShelfSection? { shelf }
    /// Whether this surface has a lead header at all (`.discover` only).
    var debugHasLeadHeader: Bool { lead != nil }
    /// Taps item `index` through the page's own selection path, the one a
    /// finger reaches. False while that item is not loaded yet.
    func debugOpenTile(at index: Int) -> Bool { page.debugSelectItem(at: index) }
    /// Taps lead-row card `index` through the row's own tap handler. False
    /// while that card is not loaded yet.
    func debugOpenLeadCard(at index: Int) -> Bool {
        guard let shelf, shelf.cards.indices.contains(index) else { return false }
        shelf.openCard(at: index)
        return true
    }
    /// Whether the grid's inset is pinned rather than tracking the safe area.
    var debugIsGridInsetPinned: Bool { page.debugIsInsetPinned }
    #endif

    /// Sizes the list's leading header to the rows it holds.
    private func updateLeadHeight() {
        guard let lead else { return }
        let width = page.bounds.width
        guard width > 0 else { return }
        page.setLead(lead, height: lead.preferredHeight(forWidth: width))
    }

    /// The part of the screen the viewer can see, in the rows' space — what a
    /// row's card must be half inside to play.
    private func visibleBand() -> CGRect? {
        guard let shelf, shelf.window != nil, view.window != nil else { return nil }
        let band = view.bounds.inset(by: UIEdgeInsets(
            top: view.safeAreaInsets.top, left: 0, bottom: view.safeAreaInsets.bottom, right: 0
        ))
        return shelf.convert(band, from: view)
    }

    /// A lead-row card opens the way For You's Following cards did
    /// (`PostShelfOrigins.card`).
    ///
    /// ⚠️ **PINNED FROM THE TAP, AND HANDED BACK ONLY IN `viewDidAppear`
    /// (#924)** — the arrangement `openTile` got in #883, which this door
    /// missed. The row is the list's leading header, so it rides the list's
    /// inset, and For You's card origin hands that inset back as the card
    /// lands (`setConcealed(false)`, the window's `dismissalDidEnd`). On a
    /// pushed screen closed by a grab or a swipe, that is while the screen is
    /// still under the depth recede: the inset re-resolved against the SCALED
    /// frame (t116 → t94.1, b34 → b12.1), and once the screen was back at full
    /// size UIKit carried the difference into the offset (-116 → -138). The
    /// whole page dropped 22pt as the card landed, and stayed there —
    /// measured with `-list-jump-trace` on the hashtag page's Recent row, a
    /// picture card's grab and a words card's swipe alike.
    /// `thawsOnLanding: false` leaves the thaw to this screen's appearance.
    private func openCard(at index: Int) { shelf?.openCard(at: index) }

    /// "View all": Discover's media gallery (`DiscoverGalleryViewController`)
    /// over this page's media posts, fed
    /// the next pages as they land (#629).
    private func pushGallery() {
        guard let makeGallery, let navigationController,
              navigationController.transitionCoordinator == nil,
              FeedFeatureBuilder.canOpen(from: self, on: navigationController)
        else { return }
        let gallery = makeGallery()
        gallery.onNearEnd = { [weak self] in self?.onNearEnd?() }
        gallery.hasMore = { [weak self] in self?.hasMore ?? false }
        gallery.render(.content(GalleryFilter.Format.media.filtering(shownPosts)))
        self.gallery = gallery
        navigationController.pushViewController(gallery, animated: true)
    }

    /// Renders the list — telling a discover page first whether the set is
    /// whole, which is what lets its last mosaic slice be placed: an
    /// undecided slice holds back everything after it (`MosaicChunkPlanner`).
    private func renderContent() {
        if style == .discover { page.setCorpusComplete(!hasMore) }
        page.render(.content(shownPosts))
        gallery?.render(.content(GalleryFilter.Format.media.filtering(shownPosts)))
    }

    func setPaging(_ paging: Bool) {
        loadViewIfNeeded()
        page.setPaging(paging)
        gallery?.setPaging(paging)
        // A page that ended without growing the list (a failure) is an
        // answer too: the waiting feed hears it and asks again later.
        if !paging { feedContinuation.answered() }
    }

    func setHasMore(_ hasMore: Bool) {
        let changed = hasMore != self.hasMore
        self.hasMore = hasMore
        if !hasMore { feedContinuation.answered() }
        // A discover page told its set is whole places the slice it held back
        // — once every post shown is in. ⚠️ NOT WHILE A PAGE IS STILL BEING
        // HYDRATED: the caller says "no more" in the same turn it hands over
        // the last page's ids, and re-rendering then marked the set whole with
        // the previous page's posts, placed the tail slice early, and the
        // landed page re-planned the list — a reload that jumped the scroll
        // ~490pt under the viewer. The append renders with this answer itself.
        if changed, style == .discover, !shownPosts.isEmpty, shownPosts.count == shownIDs.count {
            renderContent()
        }
    }

    /// The ids after `id` in this surface's order, for a full-screen feed
    /// opened from it (#638) — see `GridFeedContinuation`.
    func postIDs(after id: PostID) async -> [PostID]? {
        await feedContinuation.postIDs(after: id)
    }

    /// The departure, described for the flight machinery.
    ///
    /// ⚠️ THIS IS `PlaceProfileViewController.openTile` WITH THE PLACE TAKEN
    /// OUT, deliberately and almost line for line. That screen is the other
    /// host of these two pages over a fixed set of posts, and every awkward
    /// answer in here was measured there: the card's style is ASKED of the page
    /// rather than assumed to be a tile (a list row's cover is a wide row, not
    /// a square), and the card takes off PLAYING by joining the row's own
    /// surface, because a row under the finger that tapped it is already a
    /// moving picture and carrying the still turns it into a photograph for the
    /// length of the opening.
    ///
    /// ⚠️ THE HANDOFF OPENS BEFORE THE FLIGHT, not after. It stops the page's
    /// own reconcile from starting or stopping the tapped post's player while
    /// that player is in the air — the grid is about to be covered, and its
    /// slots are what the feed needs.
    ///
    /// ⚠️ **THE INSET IS PINNED FROM THE TAP UNTIL THIS SCREEN IS BACK (#883)**
    /// — `PostGridPageView.openHoldingStill`, Discover's gallery's arrangement.
    /// This grid adds the safe area to its inset, and a close reinstalls it
    /// under the flight's depth recede — the page scaled to 0.95 about its
    /// centre — while the pop brings the screen's chrome back. The safe area
    /// re-resolved then is the SCALED frame's, 2.5% of the height in from
    /// each edge (874pt: `adjustedContentInset` t116 → t94, b34 → b12,
    /// measured with `-list-jump-trace`). The offset followed the inset, so
    /// every row slid 22pt up under the card; the grab re-reads its landing
    /// through that drift, the card came down 22pt above the tile, and the
    /// tile dropped into place once the screen was back. For You's
    /// own grid never did this — its flight source pins the page as the close
    /// stages (`GridZoomSource.zoomSourceWillStageDismissal`).
    ///
    /// ⚠️ **A TEXT POST OPENS AS A WINDOW (#924)**, and it did not: this
    /// origin carried no `textReveal`, a text row has no picture to fly
    /// (`hasHero` false), and the builder's floor for that is the stack's
    /// plain slide — so every text post on the hashtag page and its Recent
    /// list slid in and out sideways while the same post opened out of its
    /// card on For You and on the profile. See `textReveal(for:)`.
    private func openTile(at index: Int) {
        let posts = page.posts
        // One opening at a time — checked BEFORE the handoff begins, which a
        // refused second tap would otherwise leave open on another tile.
        guard posts.indices.contains(index), let openPost,
              navigationController.map({ FeedFeatureBuilder.canOpen(from: self, on: $0) }) ?? true
        else { return }
        let tapped = posts[index]
        let stream = Array(posts[index...].prefix(Self.seedWindow))
        let origin = page.heroOrigin(
            opening: tapped, stream: stream, in: view,
            textReveal: textReveal(for: tapped),
            // On past the window into what this surface holds, then into the
            // caller's next page (#638).
            continuation: { [weak self] after in await self?.postIDs(after: after) }
        )
        #if DEBUG
        PushedListJumpTrace.mark("search open", page: page, host: view)
        #endif
        page.openHoldingStill(from: stackScreen) { openPost(self, origin, stream.map(\.id)) }
    }

    /// The window a post closes through once the feed has paged onto words —
    /// the profile's description of the same rows (`ProfileViewController`'s
    /// `textReveal`), since these are For You's own rows: the close carries
    /// the post home (`RevealDismissCardView`) onto the row it opened from. A
    /// TILE (a mosaic brick, a paired card) answers with its own window
    /// (`PostGridPageView.tileWindow`), which a tile of words also OPENS
    /// through: its shape and ground, nothing to align. Nil for a row the page
    /// cannot find, the plain push then being the honest floor.
    ///
    /// ⚠️ A ROW OF WORDS NEVER READS IT: it opens with the native push and
    /// closes with its pop (#2243). A MEDIA row's flight-opened feed does:
    /// `hasHero` decides the opening; this decides whether a close that has
    /// nothing left to fly has anywhere to go (`RowCardCloseLanding`) — the
    /// rows' rule (`RowOrigins`).
    ///
    /// ⚠️ NO THAW HERE: `viewDidAppear` hands the inset back. A window's close
    /// ends before the pop has settled the chrome, and a thaw then re-bases
    /// the list on a mid-flight inset
    /// (`PushedPostListViewController.textRowReveal`).
    private func textReveal(for post: GalleryPost) -> TextRevealOrigin? {
        let anchor = post.id
        let staged: () -> Void = { [weak self] in
            guard let self else { return }
            // Pinned since the tap; the row brought back clear of the chrome
            // before the landing is measured.
            view.layoutIfNeeded()
            page.pinForPushedClose()
            page.revealPost(anchor, clearing: UIEdgeInsets(
                top: view.safeAreaInsets.top, left: 0, bottom: view.safeAreaInsets.bottom, right: 0
            ))
            view.layoutIfNeeded()
        }
        let ended: (Bool) -> Void = { [weak page] committed in
            if !committed { page?.clearRevealConcealment() }
        }
        return page.closeWindow(
            for: post, alignsPageToSource: true, willStageDismissal: staged, dismissalDidEnd: ended
        )
    }

    /// The screen this surface is hosted in that the navigation stack itself
    /// holds — what a push from here covers.
    ///
    /// ⚠️ NOT `self`: this surface is a CHILD (a page of the search results'
    /// pager), so the stack's top is never this controller, and
    /// `openHoldingStill`'s "did the push happen" check would read every push
    /// as refused or every refusal as a push, depending on how it is asked.
    private var stackScreen: UIViewController {
        var screen: UIViewController = self
        while let parent = screen.parent, !(parent is UINavigationController) { screen = parent }
        return screen
    }

    #if DEBUG
    /// `-search-open-post <index>` taps a tile, which is the only way to reach
    /// the flight offline — the simulator injects no touches. It goes through
    /// `openTile` rather than the opener directly, because everything worth
    /// checking (the handoff, the hero rect, the card's style) is decided in
    /// there.
    private func openTileForQAIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = LaunchArgument.searchOpenPost.intValue(in: arguments),
              !didOpenForQA
        else { return }
        didOpenForQA = true
        // ⚠️ WAITS FOR THE POSTS, not for 2s. `.posts` arrives with ids only;
        // the page is filled by the hydration below, and on a cold run that
        // took longer than the delay: `openTile` found no posts and returned
        // without a word, and the once-flag was already spent, so nothing ever
        // retried. The 2s stays as the floor (the tab's own settle); past it
        // the tap waits for the tile to exist and says so if it never does.
        let label = "-search-open-post \(index)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            QAWait.until(label, { [weak self] in
                guard let self else { return false }
                return self.page.posts.indices.contains(index) && self.openPost != nil
            }) { [weak self] in
                guard let self else { return }
                print("[qa] \(label): opening \(self.page.posts[index].id) of \(self.page.posts.count)")
                self.openTile(at: index)
            }
        }
    }

    /// ⚠️ ONCE. `show` is called on every republication and BOTH post tabs get
    /// it, so an unguarded hook would stage a flight per call and per tab.
    /// Set when the hook ARMS: the wait above then covers a slow hydration
    /// (and gives up out loud), so a republication never stacks a second tap.
    private var didOpenForQA = false

    /// `-search-open-card <index>` taps a card of the lead row (the hashtag
    /// page's Recent row) through `openCard`, the hook above's twin, so a
    /// close from the row can be filmed and traced without a finger (#924).
    private func openCardForQAIfRequested() {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = LaunchArgument.searchOpenCard.intValue(in: arguments),
              !didOpenCardForQA
        else { return }
        didOpenCardForQA = true
        let label = "-search-open-card \(index)"
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) { [weak self] in
            QAWait.until(label, { [weak self] in
                guard let self, let shelf = self.shelf else { return false }
                return shelf.cards.indices.contains(index) && shelf.window != nil && self.openPost != nil
            }) { [weak self] in
                guard let self, let shelf = self.shelf else { return }
                print("[qa] \(label): opening \(shelf.cards[index].id) of \(shelf.cards.count)")
                self.openCard(at: index)
            }
        }
    }

    private var didOpenCardForQA = false
    #endif

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        #if DEBUG
        // Followed frame by frame across a close: a drop at the landing is a
        // change in the first row's top edge (`-list-jump-trace`).
        PushedListJumpTrace.begin("search will-appear", page: page, host: view)
        #endif
    }

    /// ⚠️ THE PAGE PLAYS NOTHING UNTIL IT IS TOLD IT IS VISIBLE, and handing it
    /// the pool is not that. `PostGridPageView` gates its whole autoplay
    /// reconcile behind `setAutoplayActive` — measured before this existed: the
    /// grids had the pool, sat on screen, and every clip was a still, because
    /// nothing had ever said they were being looked at. For You drives the same
    /// call from its own appearance and from its pager's settle, and only for
    /// the page at the active index.
    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // Back: the inset tracks the safe area again, offset carried across —
        // here and not in `closeOpeningRoundTrip`, which the host can also ask
        // for while the pop is still settling the chrome.
        page.endHeroFreeze()
        #if DEBUG
        PushedListJumpTrace.mark("search did-appear", page: page, host: view)
        #endif
        closeOpeningRoundTrip()
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        // The screen left: what its like chips staked is final now, as a
        // post's stakes are once the feed pages away from it — the rule For
        // You kept (until #2453).
        staking?.endSession()
    }

    func setPlaybackActive(_ active: Bool) {
        loadViewIfNeeded()
        isPlaybackActive = active
        // Not while a push or pop is still running: the handoff belongs to the
        // flight until it lands, and appearance closes it then.
        if active, navigationController?.transitionCoordinator == nil { closeOpeningRoundTrip() }
        page.setAutoplayActive(active)
        shelf?.setAutoplayActive(active)
    }

    /// ⚠️ THE HANDOFF A TAP OPENED ENDS WHEN THIS SCREEN IS BACK, the sweep
    /// Discover and the post list make in `viewDidAppear`. This screen began
    /// one on every open and never ended it: the tapped post stayed out of the
    /// grid's ranking and out of its stop loop, so it kept its player frozen
    /// on the frame the feed paused and never autoplayed again. Idempotent,
    /// and asked from both doors back (appearance, and the host saying this
    /// grid is the visible one again), because either can come first.
    private func closeOpeningRoundTrip() {
        page.clearRevealConcealment()
        page.clearHeroConcealment()
        page.endPlaybackHandoff()
        // The rows' card too — active first, then the handoff closed. Closing
        // the handoff reconciles, and a reconcile of a row still inactive
        // stops EVERY card, the one the close just handed its player to
        // included: a thumbnail flash a beat after the landing. Learnt on For
        // You's root (removed in #2453).
        guard let shelf else { return }
        shelf.clearConcealments()
        if isPlaybackActive {
            page.setAutoplayActive(true)
            shelf.setAutoplayActive(true)
        }
        shelf.endPlaybackHandoff()
    }

    /// ⚠️ REMEMBERED, BECAUSE VISIBILITY ARRIVES BEFORE THE CONTENT DOES.
    /// The screen appears, says "you are the visible tab", and at that moment
    /// this page has no posts — the answer is still being hydrated. Measured:
    ///
    ///     [autoplay-probe] active=true posts=0 videos=0
    ///
    /// `setAutoplayActive(true)` on an empty page reconciles nothing and is
    /// never asked again, so every clip stayed a still on a screen that had
    /// been told twice over that it was visible. The flag is kept and
    /// re-asserted the moment there is something to reconcile.
    private var isPlaybackActive = false

    func show(_ state: PostSetSurfaceState) {
        loadViewIfNeeded()
        // Whatever the answer, a feed waiting on the next page hears it — it
        // re-reads `shownIDs`, which is set below before it gets to run.
        defer { feedContinuation.answered() }
        switch state {
        case .loading:
            shownIDs = []
            shownPosts = []
            page.render(.loading)

        case .posts(let ids):
            #if DEBUG
            openTileForQAIfRequested()
            #endif
            // ⚠️ AN IDENTICAL SET IS NOT A RELOAD. Both post tabs are shown the
            // same answer, and the screen re-publishes whenever anything about
            // it changes — without this, one search would hydrate the same ids
            // four times over.
            guard ids != shownIDs else { return }
            // A list that EXTENDS the one shown is the caller's next page
            // (#579): only the new posts are hydrated, and they are appended
            // — no skeleton, nothing already on screen moves.
            if !shownIDs.isEmpty, ids.count > shownIDs.count, ids.starts(with: shownIDs) {
                append(Array(ids.dropFirst(shownIDs.count)), completing: ids)
                return
            }
            shownIDs = ids
            shownPosts = []
            guard !ids.isEmpty else {
                page.render(.content([]))
                return
            }
            // What the app already holds is drawn now (#1863) — a hashtag
            // opened after its posts were seen in the feed shows them at once;
            // the hydration then replaces them, with their counters. Bones only
            // when nothing is known.
            let known = knownPosts(ids)
            if known.isEmpty {
                page.render(.loading)
            } else {
                shownPosts = known
                renderContent()
            }
            loadTask?.cancel()
            loadTask = Task { [weak self] in
                guard let self else { return }
                let posts = await self.hydrate(ids)
                guard !Task.isCancelled, self.shownIDs.starts(with: ids) else { return }
                // ⚠️ RE-ORDERED BACK INTO THE ANSWER'S ORDER. The hydration
                // reads a timeline, which returns what it returns; the ranking
                // the viewer picked lives in the id list, and handing the page
                // the provider's order would quietly replace their sort.
                let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                self.shownPosts = ids.compactMap { byID[$0] }
                self.renderContent()
                // ⚠️ RE-ASSERTED AFTER THE RENDER. See `isPlaybackActive`.
                // ⚠️ AFTER A LAYOUT PASS, not just after the snapshot. The
                // page's autoplay reconcile asks the collection view which
                // cells are VISIBLE, and a snapshot applied this turn has none
                // until the next pass. Measured, straight after the apply:
                //
                //     straightAfterSnapshot visible=0
                //     afterLayoutIfNeeded   visible=2
                //
                // So `setAutoplayActive(true)` here would walk an empty list
                // over a page holding 71 posts, 23 of them video. The layout
                // and the hop are what turn a correct call into an effective
                // one.
                guard self.isPlaybackActive else { return }
                self.page.layoutIfNeeded()
                DispatchQueue.main.async { [weak self] in
                    guard let self, self.isPlaybackActive else { return }
                    self.page.setAutoplayActive(true)
                }
            }

        case .empty(let message):
            shownIDs = []
            shownPosts = []
            loadTask?.cancel()
            page.render(.content([]))
            _ = message

        case .failed(let message):
            shownIDs = []
            shownPosts = []
            loadTask?.cancel()
            page.render(.failed(message: message))
        }
    }

    /// Hydrates `added` and appends it to what is shown, after whatever load
    /// is still running — so pages land in order, each on the last.
    private func append(_ added: [PostID], completing ids: [PostID]) {
        shownIDs = ids
        let previous = loadTask
        loadTask = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled else { return }
            let posts = await self.hydrate(added)
            // Still this list, or one that extends it further.
            guard !Task.isCancelled, self.shownIDs.starts(with: ids) else { return }
            let byID = Dictionary(posts.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let known = Set(self.shownPosts.map(\.id))
            self.shownPosts += added.compactMap { known.contains($0) ? nil : byID[$0] }
            self.renderContent()
        }
    }
}
