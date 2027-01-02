import CoreNavigation
import DesignSystem
import Transitions
import UIKit

/// The upload flow's stack, on the app's one back policy (#2843, the owner's
/// decisions 3 and 4): → goes back from anywhere on a pushed step, but where
/// the step's own content keeps the drag (`UploadSwipes`).
///
/// It held the back swipe to the leading 20 pt until then, with a gate of its
/// own on UIKit's full-surface pan.
@MainActor
final class UploadNavigationController: UINavigationController {
    override func viewDidLoad() {
        super.viewDidLoad()
        // The ground each step declares (#2901): its root here, the steps as
        // they are pushed — the camera black, the forms on content's level.
        viewControllers.forEach(dressGround)
    }

    // MARK: - What keeps the post (#3106)

    /// Keeps the post this stack is making on disk, for as long as the stack
    /// is up.
    private(set) var keeper: DraftKeeper?

    func carry(_ keeper: DraftKeeper) {
        self.keeper = keeper
        keeper.navigation = self
    }

    /// Another post in the same stack: a draft opened from the picker's list.
    func turn(to screens: [UIViewController], keeper: DraftKeeper) {
        screens.forEach(dressGround)
        carry(keeper)
        setViewControllers(screens, animated: true)
        sayTheNotice()
    }

    /// What a draft did not bring back, once, over the screen it opened on.
    private func sayTheNotice() {
        guard let notice = keeper?.notice, viewIfLoaded?.window != nil, presentedViewController == nil else { return }
        keeper?.notice = nil
        let alert = UIAlertController(title: "Some of it is missing", message: notice, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default))
        present(alert, animated: true)
    }

    /// Closed by something other than its author (a route, a sign-out): what
    /// they were doing is written now, and offered back at the next "+".
    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if presentingViewController == nil || isBeingDismissed { keeper?.writeNow() }
    }

    /// The step on screen says whether the status bar shows: hidden on the
    /// camera, as the system's Camera app (#1904); shown elsewhere.
    override var childForStatusBarHidden: UIViewController? { topViewController }

    override func pushViewController(_ viewController: UIViewController, animated: Bool) {
        dressGround(viewController)
        super.pushViewController(viewController, animated: animated)
    }

    /// Puts `step` on the ground it declares (#2901) — unless this stack is a
    /// sheet (the picker over a thread): a sheet's screens wear the sheet's
    /// ground (`Surface.sheet`), never a page's.
    private func dressGround(_ step: UIViewController) {
        guard modalPresentationStyle != .pageSheet, modalPresentationStyle != .formSheet else { return }
        ScreenGroundRule.current.dress(step)
    }

    /// Its back button closes the screen on top, once (#1144) — see
    /// `ArbitratedNavigationController`.
    override func popViewController(animated: Bool) -> UIViewController? {
        StackArbiter.pop(in: self, animated: animated) { super.popViewController(animated: animated) }
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        adoptBackPolicy(rootPlace: .presented)
        sayTheNotice()
    }
}

// MARK: - The sheet over a conversation

extension UploadNavigationController: UISheetPresentationControllerDelegate {
    /// Pulled down with something picked: what Cancel asks (the owner's
    /// decision 6).
    func presentationControllerDidAttemptToDismiss(_ presentationController: UIPresentationController) {
        (viewControllers.first as? MediaPickerViewController)?.cancel()
    }
}
