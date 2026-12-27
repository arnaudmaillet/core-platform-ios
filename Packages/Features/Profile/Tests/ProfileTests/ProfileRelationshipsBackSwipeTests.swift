import CoreModels
import CoreNavigation
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// **The relations screen pops with the native back swipe (#1300).** Pushed
/// from a profile's counters, it follows `PagedScreenDismissalPolicy`: on
/// Followers (the first tab, nothing to its left) a rightward drag started
/// anywhere goes back; on Following and Friends it pages back, and only the
/// edge strip — the other recogniser's, ungated — goes back.
@MainActor
@Suite("Relationship back swipe")
struct ProfileRelationshipsBackSwipeTests {
    private func makeScreen() -> ProfileRelationshipsViewController {
        let viewModel = ProfileRelationshipsViewModel(
            subject: ProfileRelationshipsViewModel.Subject(
                id: ProfileID("subject"),
                handle: "subject",
                visibility: .public,
                viewerFollowsSubject: true,
                isSelf: false,
                followerCount: .exact(35),
                followingCount: .exact(12)
            ),
            repository: BackSwipeStubProvider()
        )
        return ProfileRelationshipsViewController(viewModel: viewModel, imagePipeline: nil)
    }

    /// Mid-screen on Followers: the swipe may begin. On Following and Friends
    /// it may not, wherever the drag starts.
    @Test func theFirstTabGoesBackFromAnywhere() {
        let screen = makeScreen()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(screen, animated: false)
        screen.loadViewIfNeeded()

        #expect(screen.pager.activeIndex == 0, "precondition: Followers is the first tab")
        #expect(pops(screen, from: 200))
        #expect(pops(screen, from: 4))

        for tab in 1..<3 {
            screen.pager.setActivePage(tab, animated: false)
            #expect(!pops(screen, from: 200),
                    "tab \(tab) went back instead of paging")
            #expect(!pops(screen, from: 4),
                    "tab \(tab): the edge is the edge recogniser's, not this one's")
        }
    }

    /// While the search field holds the bar, a drag across a half-typed query
    /// leaves the screen from the edge only, on every tab (#1300).
    @Test func searchingHoldsTheFullSwipe() {
        let screen = makeScreen()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(screen, animated: false)
        screen.loadViewIfNeeded()
        screen.willPresentSearchController(screen.searchController)
        #expect(!pops(screen, from: 200))
        screen.pager.setActivePage(1, animated: false)
        #expect(!pops(screen, from: 200))
        screen.pager.setActivePage(0, animated: false)
        screen.willDismissSearchController(screen.searchController)
        #expect(pops(screen, from: 200), "the search closed")
    }

    /// Whether UIKit's full-surface pop begins from `x`, asked as the shell
    /// asks it: the screen's claims, its table, the stack's back.
    private func pops(_ screen: UIViewController, from x: CGFloat) -> Bool {
        let depth = screen.navigationController?.viewControllers.count ?? 0
        let context = NativePopGate.context(isAtRoot: depth <= 1, rootPlace: .tabRoot) { .available(.native) }
        return NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: x, y: 400), context: context)
    }

    /// A stack's root has nothing to go back to.
    @Test func aRootScreenNeverGoesBack() {
        let screen = makeScreen()
        _ = UINavigationController(rootViewController: screen)
        screen.loadViewIfNeeded()
        #expect(!pops(screen, from: 200))
    }
}

private actor BackSwipeStubProvider: ProfileRelationshipsProviding {
    let supportsFollowerRemoval = false

    func relationships(
        for profileID: ProfileID,
        direction: RelationshipDirection,
        pageToken: String,
        limit: Int32
    ) async throws -> RelationshipPage {
        RelationshipPage(relations: [], nextPageToken: "")
    }

    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}
    func removeFollower(_ profileID: ProfileID) async throws {}
    func invalidateViewerCache() async {}
}
