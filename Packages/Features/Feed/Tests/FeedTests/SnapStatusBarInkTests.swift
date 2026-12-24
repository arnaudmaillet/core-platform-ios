import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The status bar's ink over the reader (#3154): said outright while a flight
/// opens a post, UIKit's to pick at any other time. Nothing a finger does
/// says it.
@MainActor
struct SnapStatusBarInkTests {

    // MARK: - The opening

    /// White over a media page, black over a light text page, from the first
    /// lend to the flight's end, whether the screen has appeared by then or
    /// not: then nobody's but UIKit's.
    @Test(arguments: [true, false], [true, false])
    func aFlightSaysTheInkUntilItLands(media: Bool, appearedFirst: Bool) {
        let reader = Reader([media ? Self.media("m") : Self.text("t")])
        reader.feed.flight.isAwaitingZoomPresentation = true
        let outright: UIStatusBarStyle? = media ? .lightContent : .darkContent
        let flying = [outright], landed = [outright, nil]
        reader.feed.beginAppearanceTransition(true, animated: false)
        #expect(reader.stack.told == flying, "the ink was left to UIKit under the card")

        if appearedFirst {
            reader.feed.endAppearanceTransition()
            #expect(reader.stack.told == flying, "the ink was given up under the card")
        }
        reader.feed.flight.isAwaitingZoomPresentation = false
        if !appearedFirst { reader.feed.endAppearanceTransition() }
        #expect(reader.stack.told == landed)
    }

    /// UIKit's own push flies nothing.
    @Test func aPushSaysNoInk() {
        let reader = Reader([Self.media("m")])
        reader.appear()
        #expect(reader.stack.navigationBar.traitCollection.userInterfaceStyle == .dark, "the premise: the look is lent")
        #expect(reader.stack.told.isEmpty)
    }

    // MARK: - Once landed

    /// ⚠️ A LOOK IS LENT AGAIN ON A SETTLED PAGE: at each settle, and as
    /// UIKit hosts glass late. Each used to say the white again.
    @Test func aLookLentAgainSaysNoInk() {
        let reader = Reader([Self.media("m")])
        reader.flyIn()
        reader.feed.barGlassJoined()
        reader.feed.applyChromeTheme(hasMedia: true)
        #expect(reader.stack.told.isEmpty, "the settled page's ink was said again")
    }

    /// From a media page and from a text one, the pager moved by its own pan.
    @Test(arguments: [true, false])
    func aSwipeSaysNoInk(fromMedia: Bool) {
        let pages = [Self.media("m"), Self.text("t")]
        let reader = Reader(fromMedia ? pages : pages.reversed())
        reader.flyIn()
        reader.feed.scrollViewWillBeginDragging(reader.pager)
        reader.land(on: 1)
        #expect(reader.feed.activePostID == PostID(fromMedia ? "t" : "m"), "the premise: the other page is settled")
        #expect(reader.stack.told.isEmpty)
    }

    /// A text page is moved by its drive, not by the pager's own pan.
    @Test func aTextPagesDriveSaysNoInk() throws {
        let reader = Reader([Self.text("t"), Self.media("m")])
        reader.flyIn()
        reader.feed.debugRunStagedPanels()
        try #require(reader.feed.commentsEngagedID == PostID("t"), "the premise: the text page is engaged")
        let drive = reader.feed.pagerDrive
        drive.settleMotion.stepsItself = false
        drive.drivePageSwipe(.began, translation: 0, velocity: 0)
        drive.drivePageSwipe(.changed, translation: -300, velocity: -3000)
        drive.drivePageSwipe(.ended, translation: -300, velocity: -3000)
        let start = try #require(drive.settleMotion.startTime, "nothing settles the page")
        drive.settleMotion.step(at: start + 5)
        #expect(reader.feed.activePostID == PostID("m"), "the premise: the drive landed")
        #expect(reader.stack.told.isEmpty)
    }

    /// A cancelled grab: the screen appears again, and lends its look again.
    @Test func aCancelledGrabSaysNoInk() {
        let reader = Reader([Self.media("m")])
        reader.flyIn()
        var decide: ((Bool) -> Void)?
        reader.feed.handBackChromeTheme(interactive: true) { decide = $0 }
        decide?(false)
        reader.feed.chromeThemeLender.resumeLending()
        reader.feed.applyChromeTheme(hasMedia: true)
        #expect(reader.stack.navigationBar.traitCollection.userInterfaceStyle == .dark, "the premise: the look is lent")
        #expect(reader.stack.told.isEmpty)
    }

    /// A close hands nothing back that UIKit does not already have, and the
    /// screen, which is reused, says the ink of the next flight.
    @Test func aCloseSaysNoInkAndTheNextFlightDoes() {
        let reader = Reader([Self.media("m")])
        reader.flyIn()
        reader.feed.beginAppearanceTransition(false, animated: false)
        reader.feed.endAppearanceTransition()
        #expect(reader.stack.navigationBar.overrideUserInterfaceStyle == .unspecified, "the premise: the bars are handed back")
        #expect(reader.stack.told.isEmpty)

        reader.feed.flight.isAwaitingZoomPresentation = true
        reader.feed.beginAppearanceTransition(true, animated: false)
        let white: [UIStatusBarStyle?] = [.lightContent]
        #expect(reader.stack.told == white)
        reader.feed.endAppearanceTransition()
    }

    /// A flight caught and thrown back takes the screen away: the presenter
    /// has its status bar back, told once.
    @Test func aFlightThrownBackHandsTheInkBackOnce() {
        let reader = Reader([Self.media("m")])
        reader.feed.flight.isAwaitingZoomPresentation = true
        reader.appear()
        reader.feed.zoomTransitionWillDepart()
        reader.feed.zoomTransitionDidEnd()
        let once: [UIStatusBarStyle?] = [.lightContent, nil]
        #expect(reader.stack.told == once)
        #expect(reader.stack.statusBarStartingLook == nil, "the page's look was left to the presenter")
    }

    // MARK: - Where UIKit starts from

    /// The landing hands the ink over in the page's own look: from the
    /// stack's, light here, the white clock went out over a dark picture.
    @Test(arguments: [true, false])
    func theLandingLeavesTheInkInThePagesLook(media: Bool) throws {
        let reader = Reader([media ? Self.media("m") : Self.text("t")])
        reader.feed.flight.isAwaitingZoomPresentation = true
        reader.appear()
        #expect(reader.stack.statusBarStartingLook == nil, "the ink is still said")
        reader.feed.flight.isAwaitingZoomPresentation = false
        #expect(reader.stack.statusBarStartingLook == (media ? .dark : .light))
        #expect(reader.stack.childForStatusBarStyle != nil)
    }

    @Test func aPushLeavesTheStacksOwnLook() {
        let reader = Reader([Self.media("m")])
        reader.appear()
        #expect(reader.stack.statusBarStartingLook == nil)
    }

    /// ⚠️ ONE ANSWER FOR THE WHOLE VISIT. Another one would have UIKit start
    /// again, and the clock fade, over a page that only settled.
    @Test func theAnswerHoldsThroughASwipeALendAndACancelledGrab() throws {
        let reader = Reader([Self.media("m"), Self.text("t")])
        reader.flyIn()
        let answer = try #require(reader.stack.childForStatusBarStyle)
        reader.feed.barGlassJoined()
        reader.land(on: 1)
        #expect(reader.feed.activePostID == PostID("t"), "the premise: the text page is settled")
        #expect(reader.stack.childForStatusBarStyle === answer, "a swipe asked again")
        reader.land(on: 0)
        var decide: ((Bool) -> Void)?
        reader.feed.handBackChromeTheme(interactive: true) { decide = $0 }
        #expect(reader.stack.childForStatusBarStyle === answer, "the grab asked again before it was decided")
        decide?(false)
        reader.feed.chromeThemeLender.resumeLending()
        reader.feed.applyChromeTheme(hasMedia: true)
        #expect(reader.stack.childForStatusBarStyle === answer, "a cancelled grab asked again")
    }

    /// Every way off the page.
    enum Leaving: CaseIterable { case back, thrownClose, otherTab, pushedScreen, fullScreenPresent }

    /// ⚠️ THE NEXT SCREEN'S CLOCK IS NOT THE PAGE'S. On a real window, so it
    /// is UIKit that tells the screen it leaves,
    /// but for the full-screen present.
    @Test(arguments: Leaving.allCases)
    func leavingHandsTheLookBack(_ leaving: Leaving) async throws {
        let reader = Reader([Self.media("m")])
        let tabs = UITabBarController()
        tabs.viewControllers = [reader.stack, UIViewController()]
        reader.feed.flight.isAwaitingZoomPresentation = true
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.rootViewController = tabs
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        try await Self.until { reader.stack.lentStatusBarStyle != nil }
        reader.feed.flight.isAwaitingZoomPresentation = false
        try #require(reader.stack.statusBarStartingLook == .dark, "the premise: the page has landed")

        switch leaving {
        case .back:
            reader.stack.setViewControllers([reader.stack.viewControllers[0]], animated: false)
        case .thrownClose:
            reader.feed.handBackChromeTheme(interactive: true) { $0(true) }
        case .otherTab:
            tabs.selectedIndex = 1
        case .pushedScreen:
            reader.stack.pushViewController(UIViewController(), animated: false)
        case .fullScreenPresent:
            // UIKit presents nothing in a window with no scene, so the test
            // makes the calls it makes on the screens that go.
            tabs.beginAppearanceTransition(false, animated: false)
            tabs.endAppearanceTransition()
        }
        try await Self.until { reader.stack.statusBarStartingLook == nil }
        #expect(reader.stack.statusBarStartingLook == nil, "the page's look was left behind")

        guard leaving == .pushedScreen else { return }
        // Back on the page: nothing flew, so the ink is UIKit's as it finds it.
        reader.stack.setViewControllers(Array(reader.stack.viewControllers.dropLast()), animated: false)
        try await Self.until { reader.stack.navigationBar.overrideUserInterfaceStyle == .dark }
        #expect(reader.stack.navigationBar.overrideUserInterfaceStyle == .dark, "the premise: the look is lent again")
        #expect(reader.stack.statusBarStartingLook == nil)
        #expect(reader.stack.lentStatusBarStyle == nil)
    }

    /// Waits for UIKit's own turn, a second at most.
    private static func until(_ done: () -> Bool) async throws {
        for _ in 0..<100 where !done() { try await Task.sleep(for: .milliseconds(10)) }
    }

    // MARK: - Fixtures

    /// A stack that records every ink it is lent, nil for UIKit's.
    private final class Stack: ChevronBackNavigationController {
        var told: [UIStatusBarStyle?] = []
        private var last: UIStatusBarStyle?
        override func setNeedsStatusBarAppearanceUpdate() {
            super.setNeedsStatusBarAppearanceUpdate()
            // UIKit asks for updates of its own.
            guard lentStatusBarStyle != last else { return }
            last = lentStatusBarStyle
            told.append(lentStatusBarStyle)
        }
    }

    /// The reader on a light stack, appearing when the test says.
    @MainActor
    private final class Reader {
        let feed: SnapFeedViewController
        let stack: Stack
        var pager: UICollectionView { feed.collectionView }

        init(_ models: [FeedItemDisplayModel]) {
            feed = SnapFeedViewController(
                viewModel: FeedViewModel(
                    repository: InkSilentProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
                ),
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                makeCommentsPanelContent: { _ in UIViewController() },
                bookmarks: PostBookmarkStore(scope: StorageScope()),
                savedSounds: SavedSoundStore(scope: StorageScope()),
                viewer: { nil }
            )
            stack = Stack(rootViewController: UIViewController())
            stack.overrideUserInterfaceStyle = .light
            stack.pushViewController(feed, animated: false)
            feed.loadViewIfNeeded()
            feed.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
            feed.seedProjection(models)
            feed.view.layoutIfNeeded()
        }

        func appear() {
            feed.beginAppearanceTransition(true, animated: false)
            feed.endAppearanceTransition()
        }

        /// Opened by a flight, landed, and every ink told so far forgotten.
        func flyIn() {
            feed.flight.isAwaitingZoomPresentation = true
            appear()
            feed.flight.isAwaitingZoomPresentation = false
            stack.told = []
        }

        /// Page `index`, as a swipe's deceleration ends it.
        func land(on index: Int) {
            pager.setContentOffset(CGPoint(x: 0, y: pager.bounds.height * CGFloat(index)), animated: false)
            pager.layoutIfNeeded()
            feed.scrollViewDidEndDecelerating(pager)
        }
    }

    private static func media(_ id: String) -> FeedItemDisplayModel {
        model(id, media: URL(string: "mock://media/\(id)"))
    }

    private static func text(_ id: String) -> FeedItemDisplayModel { model(id, media: nil) }

    private static func model(_ id: String, media: URL?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: media, mediaKind: .image,
            thumbnailURL: nil, audioText: nil
        )
    }
}

private struct InkSilentProvider: FeedProviding {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw FeedError.transport(message: "unused") }
}
