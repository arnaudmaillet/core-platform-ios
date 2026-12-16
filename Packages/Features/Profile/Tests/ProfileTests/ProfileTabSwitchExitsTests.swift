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

/// Swiping between the main tabs (#2821) on the swipe contract (#2842): the
/// profile TAB's root is left past either end of its tabs; a pushed profile
/// takes no part, and keeps its back swipe's leading strip; select mode
/// holds the viewer on the pile.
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

    /// The ends the shell may take past the pager's ends, with a tab on both
    /// sides: what `tabSwitchExits` listed for a root before #2842.
    private static func exits(_ table: SwipeTable) -> Set<PagerEnd> {
        let context = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous, .next]))
        return Set([PagerEnd.leading, .trailing].filter { end in
            SwipeResolver.resolve(end.slot(fromEdge: false), content: .none, screen: table, context: context).winner
                == .action(.switchTab(end.tabStep))
        })
    }

    @Test func theTabsRootLeavesByBothEnds() {
        let root = screen()
        let stack = UINavigationController(rootViewController: root)
        root.loadViewIfNeeded()
        root.applyTabRootEdges()
        #expect(Self.exits(root.swipeTable(at: .zero)) == [.leading, .trailing], "as before #2842")
        #expect(TabSwitchRoots.participates(root))
        #expect(!root.galleryPager.reservesLeadingEdge, "a root has no back swipe")
        #expect(root.galleryPager.endPullTarget is TabSwitchPull, "its ends pull the tab beside, with no flag (#2943)")
        _ = stack
    }

    @Test func aPushedProfileTakesNoPart() {
        let pushed = screen()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(pushed, animated: false)
        pushed.loadViewIfNeeded()
        pushed.applyTabRootEdges()
        #expect(pushed.galleryPager.reservesLeadingEdge, "the back swipe keeps its strip")
        #expect(pushed.galleryPager.endPullTarget == nil, "no pull: the shell is never asked")
        #expect(pushed.swipeTable(at: .zero).violations(at: .pushed).isEmpty, "F1: no leading-edge entry")
    }

    @Test func selectModeHoldsTheViewerOnThePile() {
        let selecting = ProfileViewController.swipeTable(selecting: true)
        #expect(Self.exits(selecting).isEmpty, "no tab beside, either way")
        #expect(selecting[.rightward] == .block(reason: "select mode"))
        #expect(selecting[.fromLeadingEdge] == .passThrough, "a pushed profile's edge stays back (F1)")
        #expect(selecting[.downward] == .action(.refresh), "the pull still refreshes")
        #expect(ProfileViewController.swipeTable(selecting: false) == SwipeTable([.downward: .action(.refresh)]))
    }

    /// VoiceOver's "Refresh" (#2842, the owner's decision 8): the header's
    /// pull to refresh, without the pull, root or pushed.
    @Test func voiceOversRefreshTurnsTheHeadersLoader() throws {
        let root = screen()
        let stack = UINavigationController(rootViewController: root)
        root.loadViewIfNeeded()
        root.applyTabRootEdges()
        root.applyTabRootEdges()
        let refreshes = root.view.accessibilityCustomActions?.filter { $0.name == "Refresh" } ?? []
        #expect(refreshes.count == 1, "offered once, every appearance")
        let refresh = try #require(refreshes.first)
        #expect(refresh.actionHandler?(refresh) == true)
        #expect(root.pullIndicator.debugIsRefreshing)
        _ = stack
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
