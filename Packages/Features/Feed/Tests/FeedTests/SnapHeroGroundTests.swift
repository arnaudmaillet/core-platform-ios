import CoreModels
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import Transitions
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The reader's side of the hero's ground (#3129): what it answers per page,
/// and the bars, their late glass and the replica that wear it.
@MainActor
struct SnapHeroGroundTests {

    // MARK: - What the page stands on

    /// The screen as a whole declares `.media` (#2901); a flight is told of
    /// the page it carries.
    @Test(arguments: [true, false])
    func theGroundIsTheArrivingPages(media: Bool) {
        let feed = Self.feed()
        feed.seedProjection([Self.model(media: media)])
        #expect((feed as any ZoomTransitionDestination).zoomGround == (media ? .media : .content))
    }

    /// A page not known yet is a media post (#2651), unless its route said
    /// text (#2723).
    @Test func anUnknownPagesGroundIsItsRoutes() {
        let feed = Self.feed()
        #expect(feed.zoomGround == .media)
        SnapFeedAssembly.groundColdOpening(feed, opening: .text)
        #expect(feed.zoomGround == .content)
    }

    // MARK: - The toolbar's glass, made late

    /// ⚠️ THE OWNER'S RECORDING (2026-12-23): UIKit hosted the toolbar's items
    /// after every lend of the push, and the bar flew in LIGHT over a
    /// photograph for 0.35 s. The glass takes the look as the item joins.
    @Test func glassMadeAfterTheLendTakesItAtOnce() {
        let stack = Stack()
        stack.lender.applyChromeTheme(hasMedia: true)

        let glass = stack.hostTheItem()
        #expect(glass.traitCollection.userInterfaceStyle == .light, "the fixture's glass is not late")
        stack.lender.extendToNewGlass()

        // No layout pass between the two.
        #expect(stack.item.traitCollection.userInterfaceStyle == .dark, "the toolbar's glass stayed light")
    }

    /// It takes what is LENT, never the page's: glass hosted while a swipe is
    /// between two pages changes nothing, the settle alone does (#3090).
    @Test func newGlassDecidesNothing() {
        let stack = Stack()
        stack.lender.extendToNewGlass()
        #expect(stack.nav.navigationBar.overrideUserInterfaceStyle == .unspecified, "lent before anything was")

        stack.lender.applyChromeTheme(hasMedia: true)
        stack.lender.applyChromeTheme(hasMedia: false)
        stack.hostTheItem()
        stack.lender.extendToNewGlass()
        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .light)
        #expect(stack.item.traitCollection.userInterfaceStyle == .light)
    }

    // MARK: - The status bar

    /// Told, not left to UIKit, which turns its ink only once the picture
    /// under it has settled: for as long as the flight lasts (#3154,
    /// `SnapStatusBarInkTests`).
    @Test func theStatusBarTakesThePagesLookWithTheBars() {
        let feed = Self.feed()
        feed.flight.isAwaitingZoomPresentation = true
        let nav = ChevronBackNavigationController(rootViewController: UIViewController())
        nav.overrideUserInterfaceStyle = .light
        nav.pushViewController(feed, animated: false)
        feed.zoomWearGround(.media)
        #expect(nav.preferredStatusBarStyle == .lightContent)
        feed.zoomWearGround(.content)
        #expect(nav.preferredStatusBarStyle == .darkContent, "a text page follows the device")
        feed.zoomWearGround(.media)
        feed.releaseChromeTheme()
        #expect(nav.lentStatusBarStyle == nil, "the presenter's status bar was kept")
    }

    // MARK: - The way back

    /// Handed back, every bar has the presenter's look in the same turn, its
    /// glass included, and glass hosted after it is nobody's to dress.
    @Test func theBarsTurnBackAtOnceAndOnce() {
        let stack = Stack()
        stack.hostTheItem()
        stack.lender.applyChromeTheme(hasMedia: true)
        #expect(stack.item.traitCollection.userInterfaceStyle == .dark)

        stack.lender.handBackChromeTheme(interactive: false) { _ in }

        // No layout pass between the hand-back and the reads.
        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .light)
        #expect(stack.item.traitCollection.userInterfaceStyle == .light)
        // The toolbar draws none of its items' glass, and UIKit refreshes its
        // own trait later (iOS 27.2): what is ours is the override.
        #expect(stack.nav.toolbar.overrideUserInterfaceStyle == .unspecified)

        stack.lender.extendToNewGlass()
        // The close stages its flight after the chevron's hand-back.
        stack.lender.applyChromeTheme(hasMedia: true)
        #expect(stack.nav.navigationBar.overrideUserInterfaceStyle == .unspecified, "the leaving page lent again")
    }

    /// A cancelled grab: the look never left, the glass's included.
    @Test func aCancelledGrabKeepsTheLook() {
        let stack = Stack()
        stack.hostTheItem()
        stack.lender.applyChromeTheme(hasMedia: true)
        var decide: ((Bool) -> Void)?
        stack.lender.handBackChromeTheme(interactive: true) { decide = $0 }
        #expect(stack.item.traitCollection.userInterfaceStyle == .dark)
        decide?(false)
        #expect(stack.item.traitCollection.userInterfaceStyle == .dark)
        #expect(stack.nav.navigationBar.traitCollection.userInterfaceStyle == .dark)
    }

    // MARK: - The replica

    /// The hero dresses the replica; the post that hydrates it mid-flight
    /// does not dress it again.
    @Test func theReplicaKeepsTheHerosGroundThroughItsHydration() {
        let replica = SnapChromeView(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        replica.markAsFlightReplica()
        replica.overrideUserInterfaceStyle = ScreenGround.media.chromeStyle
        replica.configure(with: Self.model(media: false))
        #expect(replica.overrideUserInterfaceStyle == .dark)
    }

    // MARK: - Fixtures

    private static func model(media: Bool) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID("p1"), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: media ? URL(string: "mock://media/1") : nil,
            mediaKind: .image, thumbnailURL: nil, audioText: nil
        )
    }

    private static func feed() -> SnapFeedViewController {
        SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: GroundSilentProvider(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
    }

    /// A light stack whose screen has one toolbar item no bar has hosted yet.
    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let nav: UINavigationController
        let host = UIViewController()
        let item = UIView()
        let lender: SnapChromeThemeLender

        init() {
            window.overrideUserInterfaceStyle = .light
            nav = UINavigationController(rootViewController: UIViewController())
            window.rootViewController = nav
            window.isHidden = false
            nav.pushViewController(host, animated: false)
            window.layoutIfNeeded()
            lender = SnapChromeThemeLender(host: host)
            // The toolbar is hidden, so UIKit hosts nothing: the test does.
            host.toolbarItems = [UIBarButtonItem(customView: item)]
        }

        /// UIKit's floating container, a sibling of the bars in the stack's
        /// view, as it is made for a bar's items.
        @discardableResult
        func hostTheItem() -> UIView {
            let glass = UIView(frame: CGRect(x: 0, y: 780, width: 402, height: 60))
            glass.addSubview(item)
            nav.view.addSubview(glass)
            return glass
        }
    }
}

private struct GroundSilentProvider: FeedProviding {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw FeedError.transport(message: "unused") }
}
