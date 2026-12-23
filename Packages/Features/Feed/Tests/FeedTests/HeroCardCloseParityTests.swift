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

/// A post opened from a LIST with a flight, then closed from a TEXT page.
///
/// ## The defect
///
/// On a profile's Activity tab: tap a video post (a hero flies), page to the
/// next post, which is text, close. The profile came back on a CUT.
///
/// The feed is a pager and the presentation was chosen at the tap: the flight
/// has no media to carry once the page is text, so both zoom grabs and the
/// flight's own pop animator refuse the `.card` close. A slide close is armed
/// beside every flight that can page, and closes such a page as a text page
/// pushed natively does (#3019): the slide, its vertical closes pulls.
@MainActor
struct HeroCardCloseParityTests {
    // MARK: - The seam arms it

    /// ⚠️ THE DEFECT. A flight that can page must leave a slide close
    /// installed beside it, holding the stack's delegate slot — the flight is
    /// what it forwards a `.hero` pop back to — and closing a text page the
    /// way the plain push does.
    @Test func aFlightThatCanPageArmsTheSlideCloseBesideIt() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: Self.pages, from: stack.presenter, origin: origin()
        )

        let close = stack.nav.leasedDelegate as? InteractiveSlideDismissal
        #expect(close != nil, "a flight that can page left no slide close beside it")
        #expect(close?.arbitratesWithHeroGrab == true)
        #expect(close?.closesByPull == true, "a text page's vertical close is the push's pull")
        #expect(close?.debugSavedDelegate is ZoomTransitionController, "the slide took the slot and saved no flight")
    }

    // MARK: - The dock is UIKit's, and comes back once a close is committed

    /// ⚠️ NATIVE CHROME IS UIKIT'S (2026-09-28). A drag's begin is a question,
    /// not an answer: nothing may raise the dock there — and nothing may write
    /// its alpha to hide it instead. It used to be put back at alpha 0 here.
    @Test func aSlideCloseLeavesTheDockAloneAtItsBegin() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: Self.pages, from: stack.presenter, origin: origin()
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        #expect(stack.tabs.isTabBarHidden, "precondition: the push hides the dock")

        (stack.nav.leasedDelegate as? InteractiveSlideDismissal)?.onWillBeginPop?(.vertical)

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
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin()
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
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin()
        )
        // The push hides the dock once its first frame is committed (#2126).
        RunLoopTurn.runPendingNow()
        let feed = try #require(stack.nav.viewControllers.last as? SnapFeedViewController)
        feed.hidesBottomBarWhenPushed = true

        feed.revealDockBeforePop(on: stack.nav)

        #expect(stack.tabs.isTabBarHidden, "the feed raised a dock UIKit's own pop owns")
    }

    /// The control: a feed of one post cannot page onto words, so no slide
    /// close — the flight still owns the stack.
    @Test func aFlightOfOnePostIsLeftToTheFlight() {
        let stack = Stack()
        stack.builder.presentSnapFeedHero(
            postIDs: [PostID("m1")], from: stack.presenter, origin: origin()
        )
        #expect(stack.nav.leasedDelegate is ZoomTransitionController)
    }

    // MARK: - Fixtures

    /// A window of two posts: the feed can page.
    private static let pages = [PostID("m1"), PostID("m2")]

    private func origin(hasHero: Bool = true) -> SnapFeedHeroOrigin {
        let post = GalleryPost(
            id: PostID(hasHero ? "m1" : "t1"),
            kind: hasHero ? .video : .text,
            isRepost: false,
            thumbnailURL: nil,
            caption: "a caption",
            publishedAtMS: 0
        )
        return SnapFeedHeroOrigin(
            post: post,
            stream: [post],
            hasHero: hasHero,
            cover: nil,
            style: .listMedia,
            frame: { _ in CGRect(x: 0, y: 0, width: 100, height: 100) },
            isOnScreen: { true },
            setConcealed: { _ in }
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

