import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import EntityStore
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import ThreadKit
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// **The layout of the full-screen media page (#2651).**
///
/// ```
///   TOP     [‹] alone
///   COLUMN  ◉ alone
///   PAGE    (◉) name (Follow) ♥ ☆ ↗ over the caption, the strip 16 pt in
///   BAR     [ Add a comment… ][💬→ 27], the stack's toolbar (#3090)
/// ```
///
/// No balance in the bars, no emote wheel,
/// one comment surface above the author line (#2759), no like pill (the ❤️
/// is the like). A text page has its own column (the other suites hold it).
@MainActor
struct SnapLayoutsTests {
    static let frame = CGRect(x: 0, y: 0, width: 390, height: 844)
    static let heart = SnapQuickComment.heartID

    // MARK: - Fixtures

    private struct Screen {
        let feed: SnapFeedViewController
        let graph: LayoutsFollowGraph
        let window: UIWindow?
    }

    /// `wholePage`: the picture under the bar, as before #2748 made the
    /// picture area the default (`SnapMediaArea`).
    private static func screen(
        onScreen: Bool = false, wholePage: Bool = false, wallet: WalletStore? = nil,
        entities: EntityStore? = nil
    ) -> Screen {
        let graph = LayoutsFollowGraph()
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: LayoutsProvider(), entities: entities,
                                     unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            wallet: wallet,
            reporting: LayoutsReporter(),
            socialGraph: graph,
            followRelations: graph,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { ProfileID("me") }
        )
        if wholePage { feed.mediaAboveBar = false }
        let nav = UINavigationController(rootViewController: UIViewController())
        nav.pushViewController(feed, animated: false)
        var window: UIWindow?
        if onScreen {
            let made = UIWindow(frame: frame)
            made.rootViewController = nav
            made.isHidden = false
            made.layoutIfNeeded()
            window = made
        }
        feed.loadViewIfNeeded()
        feed.view.frame = frame
        return Screen(feed: feed, graph: graph, window: window)
    }

    /// `pages` past one: a gallery.
    private static func model(
        id: String = "p1", authorID: String = "tessa", comments: Int64? = 0, likes: Int64 = 0, media: Bool = true,
        pages: Int = 1
    ) -> FeedItemDisplayModel {
        let extra = (1..<max(pages, 1)).map { page in
            GalleryPost.MediaPage(thumbnailURL: URL(string: "https://example.test/\(id)-\(page).jpg"), videoURL: nil)
        }
        return FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(authorID), authorName: "Tessa Lima",
            metaText: "@\(authorID) · 2h", avatarURL: nil, caption: "c",
            mediaURL: media ? URL(string: "https://example.test/\(id).mp4") : nil, mediaKind: .video,
            thumbnailURL: nil, audioText: nil, likeCount: likes,
            cardMetrics: PostCardMetrics(reactions: 3, comments: comments), extraMedia: extra, authorHandle: authorID
        )
    }

    /// The page settled: the bars as the screen draws them for it.
    private static func settle(_ feed: SnapFeedViewController, on models: [FeedItemDisplayModel]) {
        feed.seedProjection(models)
        feed.settledPageChrome.updateBarChrome(at: 0)
    }

    /// The feed scrolled onto its second page, settled there: the bars
    /// follow that page's cell, not the first one's (`activeSnapCell`).
    private static func settleOnNextPage(_ feed: SnapFeedViewController) {
        let collection = feed.collectionView!
        collection.contentOffset.y = collection.bounds.height
        collection.layoutIfNeeded()
        feed.updateActiveItem()
        feed.settledPageChrome.updateBarChrome(at: 1)
    }

    private static func streams(_ texts: [String]) -> FeedViewModel.CommentStreams {
        FeedViewModel.CommentStreams(
            reactions: texts.enumerated().map { TickerCommentModel(id: "c\($0.offset)", text: $0.element) },
            subtitles: [], commentCount: texts.count
        )
    }

    private static func toolbarIDs(_ feed: SnapFeedViewController) -> [String] {
        (feed.toolbarComposer.readerBar.items ?? []).compactMap(\.identifier)
    }

    private static func chrome(media: Bool = true) -> SnapChromeView {
        let chrome = SnapChromeView(frame: frame)
        chrome.setFixedInsets(UIEdgeInsets(top: 103, left: 0, bottom: 83, right: 0))
        chrome.actionColumn.standColumn(forMedia: media)
        chrome.configure(with: model(media: media))
        chrome.setSoundFace(SnapSoundFace(coverURL: nil, isAvailable: true))
        chrome.setSlotSharesPost(media)
        chrome.layoutIfNeeded()
        return chrome
    }

    /// A media page's chrome as the screen lays it out, its footer in place.
    private static func page(
        _ feed: SnapFeedViewController, _ model: FeedItemDisplayModel = model()
    ) throws -> (SnapChromeView, SnapPageFooterView) {
        let chrome = Self.chrome(media: model.mediaURL != nil)
        feed.applyColumnLayout(to: chrome, for: model)
        chrome.layoutIfNeeded()
        return (chrome, try #require(SnapPageFooter.installed(in: chrome)))
    }

    // MARK: - The column

    /// The column keeps the sound alone (#3044): ♥, ☆ and ↗ are the author
    /// line's icons; no like pill and no emote wheel.
    @Test func theColumnKeepsTheSoundAlone() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        typealias Item = SnapChromeActionColumn.ColumnItem
        #expect(chrome.debugColumnItems == [[Item.sound]])
        #expect(chrome.boostButton.isHidden, "the like pill stayed in the column")
        #expect(chrome.actionColumn.saveBubble.isHidden && chrome.actionColumn.shareBubble.isHidden)
        #expect(!chrome.debugWheelInstalled, "the emote wheel is still in the column")
        let roots = chrome.actionColumn.mediaInteractionRoots
        for view in [chrome.actionColumn.authorLine, footer.actionGroup] as [UIView] {
            #expect(roots.contains(view), "the cell's play/pause takes \(type(of: view))'s taps")
        }
    }

    /// A text page keeps its own column: the wheel, and none of a media
    /// page's controls.
    @Test func aTextPageKeepsTheWheel() {
        let text = Self.chrome(media: false)
        #expect(text.debugWheelInstalled)
        #expect(!text.actionColumn.standsForMedia, "a text page took a media page's column")
        #expect(text.actionColumn.mediaInteractionRoots.isEmpty)
        #expect(text.actionColumn.saveBubble.isHidden)
    }

    // MARK: - The bars, the danmaku, the band

    /// The toolbar holds the field and the read item over a media page
    /// (#3090), no pill; the top bar's trailing end is empty, no balance.
    @Test func theToolbarHoldsTheFieldAndTheComments() {
        let feed = Self.screen().feed
        Self.settle(feed, on: [Self.model()])
        #expect(Self.toolbarIDs(feed) == Self.mediaItems, "the toolbar holds \(Self.toolbarIDs(feed))")
        #expect(feed.ownTrailingBarItems.isEmpty, "the top bar's trailing end holds \(feed.ownTrailingBarItems)")
        #expect(feed.walletBadgeItem == nil)
    }

    private static let mediaItems = [SnapPageToolbar.ID.write, SnapPageToolbar.ID.read]

    // MARK: - One bar on every page (#3090)

    /// The screen's bar is up on a media page and on a text page alike, with
    /// the page's items; the field is on both, the jump out until it can be
    /// used (#3020).
    @Test func everyPageShowsItsBar() throws {
        for media in [true, false] {
            let screen = Self.screen(onScreen: true)
            let stack = try #require(screen.feed.navigationController)
            Self.settle(screen.feed, on: [Self.model(media: media)])
            screen.feed.toolbarComposer.presentToolbar()
            #expect(screen.feed.toolbarComposer.readerBar.superview === stack.view, "media \(media): no bar")
            #expect(stack.isToolbarHidden, "media \(media): two bars")
            let ids = Self.toolbarIDs(screen.feed)
            #expect(ids.contains(SnapPageToolbar.ID.write) && !ids.contains(SnapPageToolbar.ID.jump), "\(ids)")
            #expect(!media || ids == Self.mediaItems, "the media page's toolbar holds \(ids)")
            withExtendedLifetime(screen.window) {}
        }
    }

    /// The bar is up, with its items, before the screen knows its post (a
    /// cold open): nothing to show later.
    @Test func theBarHasItsItemsBeforeThePageIsKnown() {
        let feed = Self.screen().feed
        #expect(Self.toolbarIDs(feed) == Self.mediaItems, "\(Self.toolbarIDs(feed))")
        feed.pageToolbar.debugWrite()
        #expect(feed.layoutBars.debugCommentOpenings.isEmpty, "a page with no post opened a composer")
    }

    /// Text ↔ media, handed over at half a page then settled, in every order
    /// (#2667, #2855): the bar never hides, the field is the same
    /// instance on both kinds (R3), one read item tells the post's count, and the page's bottom safe area
    /// never moves.
    @Test func aPageChangeNeverHidesTheBarNorMovesTheBottom() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        let stack = try #require(feed.navigationController)
        let pages = [Self.model(id: "t1", media: false), Self.model(id: "m1", comments: 27),
                     Self.model(id: "t2", media: false), Self.model(id: "m2", comments: 3)]
        feed.seedProjection(pages)
        feed.settledPageChrome.updateBarChrome(at: 1)
        feed.toolbarComposer.presentToolbar()
        stack.view.layoutIfNeeded()
        let bottom = feed.view.safeAreaInsets.bottom
        #expect(bottom > (screen.window?.safeAreaInsets.bottom ?? 0), "the page holds no zone")
        func item(_ id: String) -> UIBarButtonItem? { feed.toolbarComposer.readerBar.items?.first { $0.identifier == id } }
        let write = try #require(item(SnapPageToolbar.ID.write))

        let steps: [(handed: Int, settled: Int?)] = [
            (0, 0), (1, 1), (2, 2), (3, 3), (2, nil), (3, 3), (0, 0), (1, nil), (1, 1), (2, nil), (3, nil), (3, 3),
        ]
        for (handed, settled) in steps {
            feed.toolbarComposer.refreshPage(for: pages[handed], animated: false)
            stack.view.layoutIfNeeded()
            if let settled { feed.settledPageChrome.updateBarChrome(at: settled) }
            stack.view.layoutIfNeeded()
            let page = pages[handed].id.rawValue
            #expect(feed.toolbarComposer.readerBar.superview === stack.view, "\(page): the bar went")
            #expect(item(SnapPageToolbar.ID.write) === write, "\(page): another field")
            #expect(abs(feed.view.safeAreaInsets.bottom - bottom) < 0.5, "\(page): the bottom moved")
            guard let count = pages[handed].cardMetrics?.comments, pages[handed].mediaURL != nil else { continue }
            let reads = (feed.toolbarComposer.readerBar.items ?? []).filter { $0.identifier == SnapPageToolbar.ID.read }
            let titles = reads.map { ($0.customView as? StretchedBarLabel)?.title }
            #expect(titles == ["\(count)"], "\(page): counts \(titles)")
        }
        withExtendedLifetime(screen.window) {}
    }

    /// While UIKit turns one count into another, no page is built (#3263): what
    /// it costs held the bar mid-blur, then it jumped (the owner, 2027-01-02).
    @Test func noPageIsBuiltWhileTheBarChanges() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        let composer = feed.toolbarComposer
        var time: CFTimeInterval = 100
        composer.now = { time }
        let pages = [Self.model(id: "m1", comments: 27), Self.model(id: "m2", comments: 3), Self.model(id: "m3", comments: 3)]
        feed.seedProjection(pages)
        feed.settledPageChrome.updateBarChrome(at: 0)
        composer.presentToolbar()
        time += 1
        #expect(!composer.isChanging && feed.commentsCoordinator.isQuietForPanelBuilds)
        composer.refreshPage(for: pages[1], animated: true)
        #expect(composer.isChanging && !feed.commentsCoordinator.isQuietForPanelBuilds)
        time += 1
        #expect(!composer.isChanging && feed.commentsCoordinator.isQuietForPanelBuilds)
        // The same words: the bar does not move, and nothing waits.
        composer.refreshPage(for: pages[2], animated: true)
        #expect(!composer.isChanging)
        withExtendedLifetime(screen.window) {}
    }

    /// The foot stays blurred while a text page comes or goes (#3263): the page's
    /// own blur slides away with it. Nothing at rest, nothing between two media
    /// pages, whose foot is their own picture.
    @Test func theFootStaysBlurredBetweenTwoPages() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        let composer = feed.toolbarComposer
        feed.seedProjection([Self.model(id: "t", media: false)])
        composer.presentToolbar()
        func strength(at page: CGFloat, _ texts: Set<Int>) -> CGFloat {
            composer.pagesSlid(offset: page * 800, pageHeight: 800) { texts.contains($0) }
            return composer.slideBlur?.strength ?? 0
        }
        #expect(strength(at: 1, [0, 1, 2]) == 0 && composer.slideBlur == nil, "made before a page moved")
        #expect(strength(at: 1.5, [0, 1, 2]) == 1)
        #expect(composer.slideBlur?.superview === composer.readerBar.superview)
        #expect(abs(strength(at: 1.03, [1]) - 0.5) < 0.001, "24 pt of 48")
        #expect(strength(at: 1.5, [2]) == 1 && strength(at: 1.5, [1]) == 1)
        #expect(strength(at: 1.5, [0, 3]) == 0, "two media pages")
        #expect(strength(at: 1.5, [1]) == 1 && strength(at: 2, [1]) == 0)
        _ = strength(at: 1.5, [1])
        composer.concealToolbar()
        #expect(composer.slideBlur?.strength == 0, "left over the screen that comes")
        withExtendedLifetime(screen.window) {}
    }

    /// The bar's look follows the page in front through its style alone: the
    /// hand-over at half a page leaves it, the settle turns it, once.
    @Test func theBarsLookTurnsAtTheSettle() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        let toolbar = feed.toolbarComposer.readerBar
        let text = Self.model(id: "t", media: false), media = Self.model(id: "m")
        feed.seedProjection([text, media])
        feed.settledPageChrome.updateBarChrome(at: 0)
        feed.toolbarComposer.presentToolbar()
        let ink = toolbar.tintColor
        #expect(toolbar.overrideUserInterfaceStyle != .dark || feed.readerTheme == .dark)
        let onText = toolbar.overrideUserInterfaceStyle
        feed.toolbarComposer.refreshPage(for: media, animated: false)
        #expect(toolbar.overrideUserInterfaceStyle == onText, "the look turned mid-swipe")
        #expect(toolbar.tintColor == ink, "the ink turned mid-swipe")
        // The field's placeholder turns with the glass (#3136): there and
        // back, never as the page is handed over.
        let field = try #require(feed.pageToolbar.debugField)
        #expect(field.ink == PlaceholderInk.color(on: .page), "the placeholder turned mid-swipe")
        feed.settledPageChrome.updateBarChrome(at: 1)
        #expect(toolbar.overrideUserInterfaceStyle == .dark)
        #expect(field.ink == PlaceholderInk.color(on: .media))
        feed.toolbarComposer.refreshPage(for: text, animated: false)
        #expect(field.ink == PlaceholderInk.color(on: .media), "the placeholder turned mid-swipe, back")
        feed.settledPageChrome.updateBarChrome(at: 0)
        #expect(field.ink == PlaceholderInk.color(on: .page))
        withExtendedLifetime(screen.window) {}
    }

    /// The danmaku and all the page draws stand over the bar's glass, on
    /// the zone the toolbar takes (#3090).
    @Test func thePagesContentStandsAboveTheBarsGlass() throws {
        let feed = Self.screen().feed
        let (chrome, _) = try Self.page(feed, Self.model(comments: 12))
        chrome.updateCommentStreams(Self.streams(["so good", "GG"]))
        chrome.layoutIfNeeded()
        let glass = Self.frame.height - 83 + SnapActionColumn.glassBelowMargins() - SnapActionColumn.bottomBreath
        #expect(chrome.debugCommentTicker.frame.maxY < glass)
        #expect(chrome.debugCaptionFrame.maxY < glass && chrome.mediaPageBar.frame.maxY < glass)
    }

    /// The zone's rule: the page adds only what UIKit leaves out.
    @Test func theZoneAddsOnlyWhatTheBarDoesNotGive() {
        let rule = SnapToolbarZone.extraInset
        #expect(rule(true, 34, 34, 49) == 49, "the bar down: the zone")
        #expect(rule(true, 83, 34, 49) == 0, "the bar up: nothing")
        #expect(rule(false, 34, 34, 49) == 0, "a text page reserves nothing")
        #expect(rule(true, 0, 0, 49) == 49, "no home indicator")
    }

    /// A text page's author is in its post's card (#2704): not in the top
    /// bar, and no toolbar to hold a pill.
    @Test func aTextPagesAuthorIsInItsCardNotTheBars() {
        let feed = Self.screen().feed
        Self.settle(feed, on: [Self.model(media: false)])
        #expect(!feed.ownTrailingBarItems.contains { $0.customView is SnapAuthorIdentityView })
        #expect(!(feed.toolbarComposer.readerBar.items ?? []).contains { $0.customView is SnapAuthorIdentityView })
    }

    /// One comment surface above the post's block (#2759, #3157): the band for
    /// these reactions, seated on the caption.
    @Test func oneCommentSurfaceSitsAboveTheCaption() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed, Self.model(comments: 12))
        chrome.updateCommentStreams(Self.streams(["so good", "GG"]))
        chrome.layoutIfNeeded()
        #expect(chrome.commentSurfaces.shown == .band && !chrome.debugCommentTicker.isHidden)
        #expect(chrome.subtitleView.isHidden, "the stream shows beside the band")
        let block = chrome.captionLabel.isHidden ? chrome.actionColumn.authorLine.frame : chrome.captionLabel.frame
        #expect((0...12).contains(block.minY - chrome.debugCommentTicker.frame.maxY), "the band is not on the block")
        #expect(footer.subviews.isEmpty, "the footer draws something under the toolbar")
    }

    /// The band over a picture that runs under the bar (`wholePage`): from
    /// the strip's top to the bottom, over the scrim, every row composing to
    /// `target`, or to the scrim alone where it is darker, under a caption that
    /// stands higher (#3157); a text page has none. The picture
    /// area's solid band, the default since #2748, is `SnapMediaAreaTests`'.
    @Test func mediaPagesSitTheFooterOnAnEvenDarkBand() throws {
        let feed = Self.screen(wholePage: true).feed
        func ground(_ chrome: SnapChromeView) -> SnapBarGround.GroundView? {
            chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first
        }
        let (media, _) = try Self.page(feed)
        let band = try #require(ground(media))
        #expect(!band.isHidden)
        let order = media.subviews
        let scrim = order.firstIndex(of: media.scrimClip) ?? -2
        // Over the scrim, with Instagram's gradient between the two (#3012).
        #expect(order.indices.contains(scrim + 1) && order[scrim + 1] is SnapInstagramScrimView, "no gradient over the scrim")
        #expect(order.firstIndex(of: band) == scrim + 2, "not over the scrim and its gradient")
        #expect(abs(band.frame.minY - media.mediaPageBar.frame.minY) < 0.5, "the band does not start at the strip")
        #expect(abs(band.frame.maxY - media.bounds.maxY) < 0.5, "the band stops short of the bottom")
        let rows = Array(stride(from: CGFloat(0), through: band.bounds.height, by: 4))
        let scrims = rows.map { band.scrimAlpha(atBandY: $0) }
        let composites = zip(rows, scrims).map { 1 - (1 - $1) * (1 - band.bandAlpha(atBandY: $0)) }
        #expect(zip(composites, scrims).allSatisfy { abs($0 - max(SnapBarGround.target, $1)) < 0.001 }, "uneven: \(composites)")
        feed.applyColumnLayout(to: media, for: Self.model(media: false))
        #expect(band.isHidden, "a text page kept the band")
    }

    /// The page strip runs across the screen on these pages, 16 pt from each
    /// edge as Instagram's (#3012); a text page keeps it inside the content's
    /// insets.
    @Test func thePageStripStandsSixteenPointsFromEachEdge() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        #expect(footer.hasFullWidthStrip)
        let strip = chrome.mediaPageBar.frame
        #expect(abs(strip.minX - 16) < 0.5 && abs(strip.maxX - (Self.frame.width - 16)) < 0.5,
                "the strip is not 16 pt from each edge: \(strip)")
        feed.applyColumnLayout(to: chrome, for: Self.model(media: false))
        chrome.layoutIfNeeded()
        #expect(!footer.hasFullWidthStrip, "a text page kept the edge-to-edge strip")
    }

    // MARK: - The side list's reveal

    /// The band fades with the side list's progress: 1 − smoothstep(0, 0.35),
    /// back the same way. The strip stays 16 pt in.
    @Test func theFootFadesWithTheSideListsReveal() throws {
        #expect(SnapFooterReveal.amount(0) == 0)
        #expect(abs(SnapFooterReveal.amount(0.175) - 0.5) < 0.001)
        #expect(SnapFooterReveal.amount(0.35) == 1 && SnapFooterReveal.amount(1) == 1)
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        let ground = try #require(chrome.subviews.compactMap { $0 as? SnapBarGround.GroundView }.first)
        SnapFooterReveal.apply(0.175, to: chrome)
        #expect(abs(ground.alpha - 0.5) < 0.001 && footer.stripInset == 16)
        chrome.layoutIfNeeded()
        #expect(abs(chrome.mediaPageBar.frame.minX - 16) < 0.5, "the strip moved: \(chrome.mediaPageBar.frame)")
        SnapFooterReveal.apply(1, to: chrome)
        #expect(ground.alpha == 0 && footer.stripInset == SnapFooterReveal.narrowInset)
        SnapFooterReveal.apply(0, to: chrome)
        #expect(ground.alpha == 1 && footer.stripInset == 16)
        // A settle replays the mapping on its timing: early on open, late on close.
        let open = try #require(SnapFooterReveal.timing(from: 0, to: 1))
        #expect(open.start == 0 && open.end < 0.2)
        let close = try #require(SnapFooterReveal.timing(from: 1, to: 0))
        #expect(close.start > 0.2 && close.end == 1)
        #expect(SnapFooterReveal.timing(from: 0.5, to: 1) == nil, "a move past the range animated the foot")
    }

    // MARK: - The comment items (#3056, #3090)

    /// Over a media page the field opens the quick composer over the post
    /// (#2783, the owner 2026-12-07) and the read item the comments sheet,
    /// each its own; the item counts every comment, the loaded ones once in.
    @Test func theBarComposesAndOpensTheSheet() throws {
        let feed = Self.screen().feed
        Self.settle(feed, on: [Self.model(comments: 12)])
        let read = try #require(feed.toolbarComposer.readerBar.items?.last?.customView as? StretchedBarLabel)
        #expect(read.title == "12")
        feed.pageToolbar.debugField?.debugTap()
        #expect(feed.layoutBars.debugCommentOpenings == [PostID("p1")])
        #expect(feed.layoutBars.debugSheetOpenings.isEmpty, "the field opened the sheet")
        read.debugTap()
        #expect(feed.layoutBars.debugSheetOpenings == [PostID("p1")])
        #expect(feed.layoutBars.debugCommentOpenings.count == 1, "the item opened the composer")
    }

    // MARK: - The actions

    /// The quick composer's emotes: the wheel's reaction emotes, most counted
    /// first (stable: ties keep the wheel's order), without the ❤️ — the like
    /// is the author line's ♥, counted by the post's real likes.
    @Test func theComposersEmotesAreSortedByCountAndTheLikeIsTheHeart() throws {
        let payload = SnapShortcutRailView.payload(for: PostID("p1"))
        try #require(payload.count >= 5)
        let counts = [payload[1].id: 5, payload[2].id: 5, payload[4].id: 9]
        let ordered = ReactionPool.ordered(Array(payload.prefix(5))) { counts[$0.id] ?? 0 }
        #expect(ordered.map(\.id) == [payload[4], payload[1], payload[2], payload[0], payload[3]].map(\.id))
        #expect(payload.contains { $0.id == Self.heart }, "the wheel has no ❤️ to be the like")
        let emotes = SnapQuickComment.emotes(for: PostID("p1"))
        #expect(!emotes.contains { $0.id == Self.heart }, "the composer kept a ❤️ beside the ♥")
        #expect(Set(emotes.map(\.id)) == Set(payload.map(\.id)).subtracting([Self.heart]), "an emote was added or lost")

        let feed = Self.screen().feed
        let (_, footer) = try Self.page(feed, Self.model(likes: 1_000_000))
        #expect(footer.actionGroup.count(for: .like) == 1_000_000)
        footer.setLikeCount(1_240_000)
        #expect(footer.actionGroup.count(for: .like) == 1_240_000, "the live count did not reach the ♥")
    }

    /// A post the viewer already liked opens with its ♥ on, the first page a
    /// cell shows included (#3253): it was pink in the list, empty here.
    @Test func aLikedPostOpensWithItsHeartOn() throws {
        let defaults = try #require(UserDefaults(suiteName: "liked-opens-\(UUID().uuidString)"))
        let wallet = WalletStore(defaults: defaults, scope: StorageScope())
        wallet.stake(.likes(1), on: "p1")
        let screen = Self.screen(onScreen: true, wallet: wallet)
        Self.settle(screen.feed, on: [Self.model(id: "p1"), Self.model(id: "p2")])
        screen.feed.collectionView.layoutIfNeeded()
        let cell = try #require(screen.feed.activeSnapCell)
        let heart = try #require(SnapPageFooter.installed(in: cell.chrome)?.actionGroup.debugButton(.like))
        #expect(heart.configuration?.image?.renderingMode == .alwaysOriginal, "liked, its ♥ is an outline")
    }

    /// ☆ and ↗ say in full screen what the post's card says in a list (#3253):
    /// nothing more for the viewer's own first like, and the same numbers once
    /// the real like count lands, a link's post having opened on 0.
    @Test func theOutwardCountsFollowTheOthersLikes() throws {
        let id = try #require((0..<200).map { PostID("p\($0)") }.first { id in
            ["save", "share"].allSatisfy { FakeEmoteCounts.count(key: $0, on: id) > 1 }
        })
        let defaults = try #require(UserDefaults(suiteName: "outward-\(UUID().uuidString)"))
        let scope = StorageScope(owner: .unscoped)
        let wallet = WalletStore(defaults: defaults, scope: scope)
        let entities = EntityStore()
        entities.setLikeCount(0, for: id)
        let bridge = WalletStakeLikes(wallet: wallet, entities: entities, scope: scope)
        let feed = Self.screen(onScreen: true, wallet: wallet, entities: entities)
        Self.settle(feed.feed, on: [Self.model(id: id.rawValue), Self.model(id: "other")])
        feed.feed.collectionView.layoutIfNeeded()
        let cell = try #require(feed.feed.activeSnapCell)
        let group = try #require(SnapPageFooter.installed(in: cell.chrome)?.actionGroup)
        #expect(group.count(for: .save) == 0 && group.count(for: .share) == 0)

        _ = wallet.stake(.likes(1), on: id.rawValue)
        feed.feed.postEntityChanged(id)
        #expect(entities.post(id)?.likeCount == 1, "precondition: the like is counted")
        #expect(group.count(for: .save) == 0 && group.count(for: .share) == 0, "the viewer's own like made them appear")

        entities.setLikeCount(33_000, for: id)
        feed.feed.postEntityChanged(id)
        #expect(group.count(for: .save) == FakeEmoteCounts.count(key: "save", on: id))
        #expect(group.count(for: .share) == FakeEmoteCounts.count(key: "share", on: id))
        withExtendedLifetime(bridge) {}
    }

    /// The author line's ♥ opens no stake menu on a long press (#3076: the
    /// like-points leave it, for now) — no menu, no context-menu
    /// interaction, so no lift and no menu haptic — and its tap still likes,
    /// through the pill's stake.
    @Test func theHeartsLongPressOpensNoStakeMenuAndItsTapStillLikes() throws {
        let feed = Self.screen().feed
        let (chrome, footer) = try Self.page(feed)
        let button = try #require(footer.actionGroup.debugButton(.like))
        #expect(!(button is StakeMenuButton), "the ♥ is still a stake-menu button")
        #expect(button.menu == nil, "the ♥ still carries a menu")
        #expect(!button.isContextMenuInteractionEnabled)
        #expect(!button.interactions.contains { $0 is UIContextMenuInteraction }, "the ♥ still lifts a menu")
        var spends: [WalletStakeSpend] = []
        chrome.onBoostRequested = { spends.append($0) }
        button.sendActions(for: .primaryActionTriggered)
        #expect(spends == [.likes(WalletStore.Policy.defaultStakeAmount)], "the ♥'s tap no longer likes")
    }

    /// The flight's replica carries the same foot, ♥ ☆ ↗ on its author line,
    /// its row, caption, date and cover at the page's places (#3157), and no comment row of its own: the bar comes in with UIKit (#3090).
    @Test func theReplicaCarriesTheFooter() throws {
        let feed = Self.screen().feed
        let (page, pageFooter) = try Self.page(feed, Self.model(comments: 12))
        let (replica, replicaFooter) = try Self.page(feed, Self.model(comments: 12))
        #expect(replicaFooter.subviews.isEmpty)
        #expect(replica.actionColumn.authorLine.actions === replicaFooter.actionGroup)
        func block(_ chrome: SnapChromeView) -> [CGRect] {
            chrome.layoutIfNeeded()
            let line = chrome.actionColumn.authorLine
            return [chrome.captionLabel, line, line.face, line.nameLabel, line.contextLine, chrome.soundStation]
                .map { $0.convert($0.bounds, to: chrome) }
        }
        #expect(block(replica) == block(page))
        #expect(replica.captionLabel.attributedText?.string == page.captionLabel.attributedText?.string)
        #expect(replica.actionColumn.authorLine.contextLine.drawnText == page.actionColumn.authorLine.contextLine.drawnText)
        feed.applyColumnLayout(to: page, for: Self.model(id: "p2", comments: 3))
        #expect(page.actionColumn.authorLine.actions === pageFooter.actionGroup)
    }

    // MARK: - The author line

    @Test(arguments: [FollowRelation.notFollowing, .followedBy])
    func theAuthorLineOffersFollow(_ relation: FollowRelation) throws {
        let feed = Self.screen().feed
        feed.followStore.setRelation(relation, for: ProfileID("tessa"))
        let chrome = Self.chrome()
        chrome.setActionsOnAuthorLine(true)
        feed.bindAuthorLine(of: chrome, to: Self.model())
        chrome.layoutIfNeeded()
        let line = chrome.actionColumn.authorLine
        #expect(!line.isHidden)
        #expect(line.nameLabel.name == "Tessa Lima")
        #expect(line.face.showsBadge && !line.followBadge.isHidden, "no Follow on the author's face")
        #expect(line.followBadge.accessibilityLabel == "Follow Tessa Lima", "Follow over media says more than Follow (#3035)")
        let lineFrame = line.convert(line.bounds, to: chrome)
        let caption = chrome.captionLabel.convert(chrome.captionLabel.bounds, to: chrome)
        #expect(caption.maxY <= lineFrame.minY + 0.5, "the caption is not above the line: \(caption) \(lineFrame)")
        #expect(line.avatarView.bounds.width == SnapAuthorLineView.Metrics.faceSide)
        #expect(chrome.actionColumn.mediaInteractionRoots.contains(line), "the line takes no taps")
        #expect(!line.subviews.contains { $0 is SnapAuthorIdentityView }, "the line wears a pill")
    }

    /// A request pending: no Follow, and the line under the name says
    /// "Requested" (the owner, 2026-12-19: one state for the button).
    @Test func aRequestedAuthorsLineSaysRequestedAndShowsNoFollow() {
        let feed = Self.screen().feed
        feed.followStore.setRelation(.requested, for: ProfileID("tessa"))
        let chrome = Self.chrome()
        feed.bindAuthorLine(of: chrome, to: Self.model())
        chrome.layoutIfNeeded()
        let line = chrome.actionColumn.authorLine
        #expect(!line.face.showsBadge && line.followBadge.isHidden, "a badge on an author already asked")
        #expect(line.contextLine.text == "Requested", "the line does not say Requested")
    }

    /// Followed, or the viewer's own post: no button; the face and the name
    /// stay. A follow from the line flips it at once.
    @Test func aFollowedAuthorsLineKeepsTheFaceAndTheName() throws {
        let feed = Self.screen().feed
        feed.followStore.setRelation(.notFollowing, for: ProfileID("tessa"))
        let chrome = Self.chrome()
        feed.bindAuthorLine(of: chrome, to: Self.model())
        let line = chrome.actionColumn.authorLine
        #expect(line.face.showsBadge)
        line.followBadge.sendActions(for: .primaryActionTriggered)
        #expect(feed.followStore.relation(for: ProfileID("tessa")) == .following, "the tap did not follow")
        #expect(!line.face.showsBadge, "the badge stayed after the follow")
        #expect(!line.isHidden && line.nameLabel.name == "Tessa Lima")
        feed.followStore.setRelation(.viewer, for: ProfileID("me"))
        feed.bindAuthorLine(of: chrome, to: Self.model(id: "p2", authorID: "me"))
        #expect(!line.face.showsBadge, "a Follow on the viewer's own post")
    }

    /// A text page has no author line, and a page reused for one puts its
    /// line away.
    @Test func onlyAMediaPageHasTheAuthorLine() {
        let text = Self.chrome(media: false)
        #expect(!text.actionColumn.mediaInteractionRoots.contains { $0 is SnapAuthorLineView })
        let page = Self.chrome()
        let line = page.actionColumn.authorLine
        #expect(!line.isHidden && page.actionColumn.mediaInteractionRoots.contains(line))
        page.actionColumn.standColumn(forMedia: false)
        #expect(line.isHidden, "the line stayed for a text page")
    }

    /// No bar carries Repost: it is the share sheet's, and Unfollow joins it.
    @Test func theShareSheetHoldsRepostAndUnfollow() {
        let feed = Self.screen().feed
        feed.seedProjection([Self.model()])
        feed.followStore.setRelation(.following, for: ProfileID("tessa"))
        #expect(feed.shareSheetActions(for: PostID("p1")).map(\.title) == ["Repost", "Unfollow", "Not interested", "Report"])
    }

    // MARK: - The gallery's counter: a post morphs, a page does not (#2878)

    /// ANOTHER POST, ANOTHER ITEM, HANDED OVER ANIMATED; A PAGE TURNED, THE
    /// SAME ITEM, ITS WORDS IN PLACE (#2878, the owner's device recording
    /// 2026-12-12). The bar morphs only a new item it matches by its place
    /// (no identifier): a word changed in place swaps in one frame.
    @Test func aNewPostsCounterIsANewItemTheBarMorphsAndAPageTurnKeepsIt() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        Self.settle(feed, on: [Self.model(pages: 3), Self.model(id: "p2", pages: 12)])
        let counter = feed.layoutBars.pageCounter
        let first = counter.item
        #expect(feed.ownTrailingBarItems.contains(first), "no counter over the gallery")
        #expect(counter.text == "1/3")

        // A page turned in the carousel: the strip tells it.
        let page = Self.chrome()
        page.setMediaPageCount(3, current: 0)
        feed.layoutBars.followGallery(of: page.mediaStrip)
        let runs = feed.layoutBars.debugNavigationRuns.count
        page.mediaStrip.setMediaPage(2)
        #expect(counter.text == "3/3")
        #expect(counter.item === first, "a page turn made a new item: the bar would morph it")
        #expect(feed.layoutBars.debugNavigationRuns.count == runs, "a page turn ran the bar")

        // The next post, a gallery too.
        Self.settleOnNextPage(feed)
        #expect(counter.text == "1/12")
        #expect(counter.item !== first, "the next post's counter is the same item: it changes in one frame")
        #expect(feed.ownTrailingBarItems.contains(counter.item) && !feed.ownTrailingBarItems.contains(first))
        #expect(counter.item.identifier == nil, "an identifier: the bar swaps the counters in one frame, no morph")
        #expect(feed.layoutBars.debugNavigationRuns.last == true, "the new counter was handed over unanimated")
        withExtendedLifetime(screen.window) {}
    }

    /// Reduce Motion: the next post's value lands at once — a new item, but
    /// the bar handed it over unanimated.
    @Test func underReduceMotionTheNextPostsCounterLandsWithoutAMorph() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        feed.layoutBars.reducesMotion = { true }
        Self.settle(feed, on: [Self.model(pages: 3), Self.model(id: "p2", pages: 4)])
        let first = feed.layoutBars.pageCounter.item
        Self.settleOnNextPage(feed)
        #expect(feed.layoutBars.pageCounter.text == "1/4")
        #expect(feed.layoutBars.pageCounter.item !== first)
        #expect(feed.layoutBars.debugNavigationRuns.last == false, "the bar morphed under Reduce Motion")
        withExtendedLifetime(screen.window) {}
    }

    /// The bubble keeps its width through a post's pages: as wide as its
    /// widest value, in monospaced digits.
    @Test func theCounterKeepsItsWidthThroughAPostsPages() {
        let counter = SnapPageCounterItem()
        counter.set(page: 0, of: 12, on: PostID("p1"))
        let width = counter.width
        for page in [8, 9, 11] {
            counter.set(page: page, of: 12, on: PostID("p1"))
            #expect(abs(counter.width - width) < 0.5, "\(counter.text ?? "") is \(counter.width) pt, 1/12 was \(width)")
        }
    }

    // MARK: - Dark from the first frame

    /// The bars are lent the dark style before the page is known: a cold
    /// open (from the map, `-open-post`) has no arrival model, and a page
    /// not known yet is a media post.
    @Test func theBarsAreDarkBeforeThePageIsKnown() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        #expect(feed.arrivalModel == nil)
        #expect(feed.arrivalHasMedia, "an unknown page is not a media post")
        let nav = try #require(feed.navigationController)
        feed.toolbarComposer.presentToolbar()
        nav.view.layoutIfNeeded()
        feed.applyChromeTheme(hasMedia: feed.arrivalHasMedia)
        #expect(feed.toolbarComposer.readerBar.overrideUserInterfaceStyle == .dark)
        #expect(nav.navigationBar.overrideUserInterfaceStyle == .dark)
        #expect(feed.overrideUserInterfaceStyle == .dark)
        withExtendedLifetime(screen.window) {}
    }

    /// …unless the route said TEXT (#2723): a map text marker's cold push.
    /// Lent dark, the text ground it slides in on resolved to black and its
    /// loading page drew white on black; it is lent the text page's theme.
    @Test func aColdTextOpeningLendsTheTextThemeBeforeThePageIsKnown() throws {
        let screen = Self.screen(onScreen: true)
        let feed = screen.feed
        SnapFeedAssembly.groundColdOpening(feed, opening: .text)
        #expect(feed.arrivalModel == nil)
        #expect(!feed.arrivalHasMedia)
        let nav = try #require(feed.navigationController)
        feed.toolbarComposer.presentToolbar()
        nav.view.layoutIfNeeded()
        feed.applyChromeTheme(hasMedia: feed.arrivalHasMedia)
        #expect(feed.overrideUserInterfaceStyle == SnapChromeTheme.style(hasMedia: false, reader: .followsPage))
        #expect(nav.navigationBar.overrideUserInterfaceStyle == SnapChromeTheme.style(hasMedia: false, reader: .followsPage))
        withExtendedLifetime(screen.window) {}
    }
}

private extension CGPoint {
    func with(y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }
}


/// A follow graph that answers at once.
@MainActor
private final class LayoutsFollowGraph: SocialGraphReading, SocialGraphWriting {
    private(set) var follows: [ProfileID] = []
    func followRelation(to profileID: ProfileID) async throws -> FollowRelation { .notFollowing }
    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {
        if following { follows.append(profileID) }
    }
    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        follows.append(profileID)
        return .following
    }
    func withdrawFollowRequest(to profileID: ProfileID) async throws {}
}

private struct LayoutsReporter: ContentReporting {
    func report(_ subject: ReportSubject, reason: ReportReason, surface: String) async throws {}
}

/// No pages: the tests seed them.
private final class LayoutsProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw URLError(.fileDoesNotExist) }
}
