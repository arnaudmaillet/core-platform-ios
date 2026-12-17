import CoreModels
import CoreNavigation
import CoreStorage
import FeedInterface
import MediaCore
import MediaCoreFixtures
import PostGrid
import PostSurfaces
import Testing
import Transitions
import UIKit
@testable import Feed

/// Every post opens through ONE hero (#2988, epic #2983): a picture, a list
/// row's words, or a tile's own twin of its words — and nothing is armed
/// beside the flight. The card-shaped close that rode along with every flight
/// from a list (and the text window a tile of words opened through) are gone:
/// a reader paged onto the other kind closes through the same hero (#2987).
/// Reduce Motion alone keeps the native push.
@MainActor
struct HeroOpeningTests {
    /// What the origin flies.
    enum Flies { case picture, rowWords, twin }

    /// The flight holds the stack, whatever the post is: no second driver
    /// beside it.
    @Test(arguments: [Flies.picture, .rowWords, .twin])
    func everyPostFliesAndNothingRidesAlong(_ flies: Flies) {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(postIDs: [PostID("p1")], from: stack.presenter, origin: origin(flies))
        #expect(stack.nav.leasedDelegate is ZoomTransitionController, "\(flies) did not open through the hero")
        #expect(!(stack.nav.leasedDelegate is InteractiveSlideDismissal), "a card close rode along with the flight")
    }

    /// An origin with nothing on screen to fly from (its tile scrolled away
    /// before the tap landed) pushes natively, and closes natively.
    @Test func anOriginWithNothingToFlyPushesNatively() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("p1")], from: stack.presenter, origin: origin(.twin, hasHero: false)
        )
        #expect(stack.nav.leasedDelegate is InteractiveSlideDismissal)
        #expect(!(stack.nav.leasedDelegate is ZoomTransitionController))
    }

    // MARK: - The dock is UIKit's, and comes back once a close is committed

    /// ⚠️ NATIVE CHROME IS UIKIT'S (2026-09-28). A drag's begin is a question,
    /// not an answer: nothing may raise the dock there — and nothing may write
    /// its alpha to hide it instead. It used to be put back at alpha 0 here.
    @Test func aRowCloseLeavesTheDockAloneAtItsBegin() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter,
            origin: origin(.picture)
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        #expect(stack.tabs.isTabBarHidden, "precondition: the push hides the dock")

        // ⚠️ NO ALPHA EXPECTATION HERE: on iOS 27 UIKit's own hide animates
        // the bar's model alpha to 0 (measured with `-dock-trace`,
        // `hidden=Y m0.00` after a plain `setTabBarHidden(true, animated:)`),
        // so a hidden bar's alpha says nothing about who wrote it.
        #expect(stack.tabs.isTabBarHidden, "a drag that may still spring back raised the dock")
    }

    /// A tapped chevron is committed the moment it is tapped: the feed brings
    /// the dock back BEFORE its pop — outside any transition, where an un-hide
    /// paints — through UIKit's API, never by its alpha.
    @Test func theChevronShowsTheDockThroughUIKitBeforeItsPop() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(.picture)
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        let feed = try #require(stack.nav.viewControllers.last as? SnapFeedViewController)
        #expect(stack.tabs.isTabBarHidden, "precondition: the push hides the dock")

        feed.revealDockBeforePop(on: stack.nav)

        #expect(stack.tabs.isTabBarHidden == false)
        #expect(stack.tabs.tabBar.alpha == 1, "the dock's alpha was written by hand")
    }

    /// …and only for a landing that shows one: a feed that UIKit's own flag
    /// hid the dock for gets it back from UIKit's pop, not from here.
    @Test func theChevronLeavesADockUIKitOwnsToUIKit() throws {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin(.picture)
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        let feed = try #require(stack.nav.viewControllers.last as? SnapFeedViewController)
        feed.hidesBottomBarWhenPushed = true

        feed.revealDockBeforePop(on: stack.nav)

        #expect(stack.tabs.isTabBarHidden, "the feed raised a dock UIKit's own pop owns")
    }

    // MARK: - Fixtures

    private func origin(_ flies: Flies, hasHero: Bool = true) -> SnapFeedHeroOrigin {
        let text = flies != .picture
        let post = GalleryPost(
            id: PostID("p1"), kind: text ? .text : .video, isRepost: false,
            thumbnailURL: nil, caption: "a caption", publishedAtMS: 0
        )
        let words: ((WordsPageEnd?) -> (any ZoomFlightCard)?)? = switch flies {
        case .picture: nil
        case .rowWords: { _ in nil }
        case .twin: { _ in
            ZoomTwinContent(twin: UIView(frame: CGRect(x: 0, y: 0, width: 120, height: 120)), cornerRadius: 14)
        }
        }
        return SnapFeedHeroOrigin(
            post: post, stream: [post], hasHero: hasHero, cover: nil, style: .listMedia,
            frame: { _ in CGRect(x: 0, y: 0, width: 100, height: 100) },
            isOnScreen: { true }, setConcealed: { _ in }, words: words
        )
    }

    @MainActor
    private final class Stack {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let presenter = UIViewController()
        let nav: UINavigationController
        let tabs = UITabBarController()
        let builder = FeedFeatureBuilder(dependencies: .testing(
            repository: SilentProvider(),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: PostDraftStore(scope: StorageScope()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil }
        ))

        init() {
            nav = UINavigationController(rootViewController: presenter)
            tabs.viewControllers = [nav]
            window.rootViewController = tabs
            window.isHidden = false
            window.layoutIfNeeded()
        }
    }
}

private struct SilentProvider: FeedProviding {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage {
        try? await Task.sleep(nanoseconds: 5_000_000_000)
        return FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        throw FeedError.transport(message: "unused")
    }
}

