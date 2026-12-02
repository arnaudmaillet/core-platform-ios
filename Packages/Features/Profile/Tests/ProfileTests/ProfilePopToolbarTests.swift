import CoreModels
import CoreStorage
import MediaCore
import Testing
import UIKit
@testable import Profile
@testable import ProfileData

/// **The profile's toolbar leaves with the pop to a page that has no
/// toolbar items (#2667)** — the full-screen media post since #2651. The
/// profile hides the stack's bar alongside the pop, the page under it does
/// not show it again, so the profile's items go with the screen instead of
/// standing over the post to the pop's end; a cancelled pop brings them back
/// as they were.
///
/// The page under the profile stands in for the post: no toolbar items, and
/// a bar it never shows (`SnapToolbarComposer.presentToolbar`, the Feed's
/// side of the rule, has its own suite). The pops are real UIKit pops in a
/// window; the swipe is a percent-driven one, finished or cancelled.
/// Serialized: two interactive pops in flight at once share UIKit's state.
@MainActor
@Suite(.serialized)
struct ProfilePopToolbarTests {
    private struct SilentFetcher: ImageFetching {
        func fetchImageData(for url: URL) async throws -> Data { Data() }
    }

    /// Someone else's profile not read yet: `[——Message——][QR]`.
    private struct UnreadProfiles: ProfileProviding {
        func currentUserProfile() async throws -> UserProfile { throw CancellationError() }
        func profile(id: ProfileID) async throws -> UserProfile { throw CancellationError() }
        func relationship(for profileID: ProfileID) async throws -> ProfileRelationship { throw CancellationError() }
        func setFollowing(_ following: Bool, for profileID: ProfileID) async throws {}
        func setBlocked(_ blocked: Bool, for profileID: ProfileID) async throws {}
        func blockAccount(behind profileID: ProfileID) async throws -> [ProfileID] { [] }
        func updateCurrentUserProfile(
            displayName: String, bio: String, website: String, links: [ProfileLink]
        ) async throws -> UserProfile { throw CancellationError() }
        func changeHandle(_ newHandle: String) async throws -> UserProfile { throw CancellationError() }
    }

    /// The post under the profile: no toolbar items.
    private final class BarlessPage: UIViewController {}

    /// A pop driven like the back swipe: percent-driven, then finished or
    /// cancelled by the test.
    private final class SwipePop: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
        let interaction = UIPercentDrivenInteractiveTransition()

        func navigationController(
            _ navigationController: UINavigationController,
            animationControllerFor operation: UINavigationController.Operation,
            from fromVC: UIViewController, to toVC: UIViewController
        ) -> (any UIViewControllerAnimatedTransitioning)? {
            operation == .pop ? self : nil
        }

        func navigationController(
            _ navigationController: UINavigationController,
            interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
        ) -> (any UIViewControllerInteractiveTransitioning)? {
            interaction
        }

        func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0.2 }

        func animateTransition(using context: any UIViewControllerContextTransitioning) {
            guard let from = context.view(forKey: .from), let to = context.view(forKey: .to),
                  let toVC = context.viewController(forKey: .to) else { return context.completeTransition(false) }
            to.frame = context.finalFrame(for: toVC)
            context.containerView.insertSubview(to, belowSubview: from)
            UIView.animate(withDuration: 0.2) {
                from.transform = CGAffineTransform(translationX: from.bounds.width, y: 0)
            } completion: { _ in
                from.transform = .identity
                context.completeTransition(!context.transitionWasCancelled)
            }
        }
    }

    /// A profile pushed over a page with no toolbar items, in a visible
    /// window for the length of `body`, then taken down
    /// (`visible-window-suite-release-crash`).
    private func hosting(
        _ body: (UINavigationController, ProfileViewController) async throws -> Void
    ) async rethrows {
        let profile = ProfileViewController(
            viewModel: ProfileViewModel(repository: UnreadProfiles(), source: .profile(ProfileID("someone"))),
            imagePipeline: ImagePipeline(fetcher: SilentFetcher()), makeGridPage: TestGridPages.factory(),
            presence: SectionPresenceStore(scope: StorageScope()), onLogout: nil
        )
        let stack = UINavigationController(rootViewController: BarlessPage())
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = stack
        window.isHidden = false
        window.layoutIfNeeded()
        stack.pushViewController(profile, animated: false)
        window.layoutIfNeeded()
        defer {
            stack.delegate = nil
            window.rootViewController = nil
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try await body(stack, profile)
    }

    @discardableResult
    private func settle(until condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            await Task.yield()
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    private static let profileItemIDs = Set(
        [ProfileRelationToolbar.Item.follow, .message, .bell, .qr].map(ProfileRelationToolbar.barIdentifier(for:))
    )

    /// The profile's items among those the stack's bar shows now: the top
    /// screen's.
    private func profileItems(on stack: UINavigationController) -> [String] {
        let items = stack.topViewController?.toolbarItems ?? []
        return items.compactMap(\.identifier).filter { Self.profileItemIDs.contains($0) }
    }

    /// The profile shows its relationship in the stack's toolbar: the
    /// precondition of every case.
    private func expectProfileBar(_ stack: UINavigationController, _ profile: ProfileViewController) {
        #expect(!stack.isToolbarHidden, "the profile's bar is not up")
        #expect(profile.relationToolbarItem(.message) != nil, "the profile shows no Message")
    }

    /// ‹: the pop ends with the bar hidden and none of the profile's items
    /// in it.
    @Test func aPopToAPageWithNoItemsTakesTheBarAway() async {
        await hosting { stack, profile in
            expectProfileBar(stack, profile)
            stack.popViewController(animated: true)
            await settle { stack.transitionCoordinator == nil && stack.topViewController is BarlessPage }
            #expect(stack.topViewController is BarlessPage)
            #expect(stack.isToolbarHidden, "the profile's bar stayed over the page")
            #expect(profileItems(on: stack).isEmpty, "the bar kept \(profileItems(on: stack))")
        }
    }

    /// A back swipe carried through: the same end.
    @Test func aFinishedSwipeTakesTheBarAway() async {
        await hosting { stack, profile in
            expectProfileBar(stack, profile)
            let swipe = SwipePop()
            stack.delegate = swipe
            stack.popViewController(animated: true)
            await settle { stack.transitionCoordinator != nil }
            swipe.interaction.update(0.4)
            #expect(stack.isToolbarHidden, "the bar is not leaving with the swipe")
            swipe.interaction.finish()
            await settle { stack.transitionCoordinator == nil && stack.topViewController is BarlessPage }
            #expect(stack.topViewController is BarlessPage)
            #expect(stack.isToolbarHidden, "the profile's bar stayed over the page")
            #expect(profileItems(on: stack).isEmpty, "the bar kept \(profileItems(on: stack))")
        }
    }

    /// A back swipe let go: the profile stays, its bar up with the same
    /// items.
    @Test func aCancelledSwipeKeepsTheProfilesBar() async throws {
        try await hosting { stack, profile in
            expectProfileBar(stack, profile)
            let message = try #require(profile.relationToolbarItem(.message))
            let swipe = SwipePop()
            stack.delegate = swipe
            stack.popViewController(animated: true)
            await settle { stack.transitionCoordinator != nil }
            swipe.interaction.update(0.3)
            #expect(stack.isToolbarHidden, "the bar is not leaving with the swipe")
            swipe.interaction.cancel()
            await settle { stack.transitionCoordinator == nil && stack.topViewController === profile }
            #expect(stack.topViewController === profile, "the swipe was not cancelled")
            #expect(!stack.isToolbarHidden, "the profile came back without its bar")
            #expect(profile.relationToolbarItem(.message) === message, "Message was minted anew")
            #expect(!profileItems(on: stack).isEmpty, "the bar holds none of the profile's items")
        }
    }
}
