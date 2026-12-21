import CoreModels
import CoreNavigation
import Testing
import UIKit
@testable import Feed

/// ⚠️ THE TEXT PAGE'S TABS FIRST, THEN THE PROFILE (#3042, the owner
/// 2026-12-19). One drag, one owner: while the content under the finger can
/// still go leftward (the comments' pager on Popular), the leftward drag is
/// its own and no profile starts; on Recent, the last tab, the author is
/// pushed. From the trailing edge strip the profile comes at once, as before.
///
/// The comments' pager is stood in for by a sideways scroll view over the
/// page: the stage reads the content through the contract's one probe
/// (`SwipeContent.probe`), which sees any scroller the same way.
@MainActor
struct TextPageSwipeOrderTests {
    private let tests = SnapSideListTests()

    /// A pager of two tabs over the page, on its first.
    private static func tabs(over feed: SnapFeedViewController) -> UIScrollView {
        let tabs = UIScrollView(frame: feed.view.bounds.insetBy(dx: 0, dy: 200))
        tabs.contentSize = CGSize(width: tabs.bounds.width * 2, height: tabs.bounds.height)
        tabs.isPagingEnabled = true
        feed.view.addSubview(tabs)
        return tabs
    }

    private static func stage(_ feed: SnapFeedViewController, at point: CGPoint) -> SwipeStage? {
        feed.debugSetKeyboardOnScreen(false)
        return feed.swipeStage(for: .leftward, at: point)
    }

    private static func pushes(_ stage: SwipeStage?) -> Bool {
        if case .push = stage { return true }
        return false
    }

    @Test func onTheFirstTabALeftwardSwipeIsTheTabsAndStartsNoProfile() async throws {
        let feed = try await tests.openableFeedForChain(
            ["t1", "p2"], text: ["t1"], router: SnapSwipeChainTests.ProfileRouter()
        )
        let tabs = Self.tabs(over: feed)
        let middle = CGPoint(x: feed.view.bounds.midX, y: feed.view.bounds.midY)

        #expect(Self.stage(feed, at: middle) == nil, "a profile started on Popular: the tabs lost the drag")

        tabs.contentOffset = CGPoint(x: tabs.bounds.width, y: 0)
        #expect(Self.pushes(Self.stage(feed, at: middle)), "on Recent, the last tab, no profile was pushed")
    }

    @Test func theTrailingEdgeStillPushesTheProfileOverTheTabs() async throws {
        let feed = try await tests.openableFeedForChain(
            ["t1", "p2"], text: ["t1"], router: SnapSwipeChainTests.ProfileRouter()
        )
        _ = Self.tabs(over: feed)
        let edge = CGPoint(x: feed.view.bounds.maxX - 6, y: feed.view.bounds.midY)

        #expect(Self.pushes(Self.stage(feed, at: edge)), "the edge strip lost the profile to the tabs")
    }
}
