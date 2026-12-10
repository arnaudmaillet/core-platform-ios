import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// Swiping between the main tabs (#2821): the profile TAB's root is left past
/// either end of its tabs; a pushed profile takes no part, and keeps its back
/// swipe's leading strip.
@MainActor
struct ProfileTabSwitchExitsTests {
    private func screen() -> ProfileViewController {
        ProfileViewController(
            viewModel: ProfileViewModel(repository: ExitsProfiles()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeGridPage: TestGridPages.factory(), presence: SectionPresenceStore(scope: StorageScope()),
            onLogout: nil
        )
    }

    @Test func theTabsRootLeavesByBothEnds() {
        let root = screen()
        let stack = UINavigationController(rootViewController: root)
        root.loadViewIfNeeded()
        root.applyTabRootEdges()
        #expect(root.tabSwitchExits == [.leading, .trailing])
        #expect(!root.galleryPager.reservesLeadingEdge, "a root has no back swipe")
        _ = stack
    }

    @Test func aPushedProfileTakesNoPart() {
        let pushed = screen()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(pushed, animated: false)
        pushed.loadViewIfNeeded()
        pushed.applyTabRootEdges()
        #expect(pushed.tabSwitchExits.isEmpty)
        #expect(pushed.galleryPager.reservesLeadingEdge, "the back swipe keeps its strip")
        #expect(pushed.galleryPager.endPullTarget == nil)
    }
}

/// No profile behind it: the screen only has to be built.
private struct ExitsProfiles: ProfileProviding {
    func currentUserProfile() async throws -> UserProfile { throw CancellationError() }
    func profile(id: ProfileID) async throws -> UserProfile { throw CancellationError() }
    func relationship(for profileID: ProfileID) async throws -> ProfileRelationship { .me }
    func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}
    func setBlocked(_ blocked: Bool, for profileID: ProfileID) async throws {}
    func blockAccount(behind profileID: ProfileID) async throws -> [ProfileID] { [] }
    func updateCurrentUserProfile(
        displayName: String, bio: String, website: String, links: [ProfileLink]
    ) async throws -> UserProfile { throw CancellationError() }
    func changeHandle(_ newHandle: String) async throws -> UserProfile { throw CancellationError() }
}
