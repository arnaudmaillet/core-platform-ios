import UIKit

/// The screen under a sheet, and the sheet. ⚠️ Not a system presentation: in a
/// test's window with no scene it may never start or end.
final class FakePresenter: UIViewController {
    var sheet: UIViewController?
    /// The dismissal asked for, run by the test.
    private(set) var leave: (() -> Void)?
    override var presentedViewController: UIViewController? { sheet }
    override func dismiss(animated: Bool, completion: (() -> Void)? = nil) {
        leave = { [weak self] in
            self?.sheet = nil
            completion?()
        }
    }
}

final class FakeSheet: UINavigationController {
    weak var presenter: UIViewController?
    /// A finger dragging it away.
    var drag: FakeDrag?
    override var presentingViewController: UIViewController? { presenter }
    override var isBeingDismissed: Bool { drag != nil }
    override var transitionCoordinator: (any UIViewControllerTransitionCoordinator)? { drag }

    static func presented(_ screen: UIViewController? = nil) -> (sheet: FakeSheet, presenter: FakePresenter) {
        let sheet = FakeSheet()
        if let screen { sheet.setViewControllers([screen], animated: false) }
        let presenter = FakePresenter()
        sheet.presenter = presenter
        presenter.sheet = sheet
        return (sheet, presenter)
    }
}

/// A dismissal under a finger, which the test ends.
final class FakeDrag: NSObject, UIViewControllerTransitionCoordinator {
    private var completions: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private(set) var isCancelled = false

    func end(cancelled: Bool) {
        isCancelled = cancelled
        completions.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        if let completion { completions.append(completion) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?, animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool { animate(alongsideTransition: animation, completion: completion) }

    typealias Handler = (any UIViewControllerTransitionCoordinatorContext) -> Void
    func notifyWhenInteractionEnds(_ handler: @escaping Handler) {}
    func notifyWhenInteractionChanges(_ handler: @escaping Handler) {}

    var isAnimated: Bool { true }
    var presentationStyle: UIModalPresentationStyle { .pageSheet }
    var initiallyInteractive: Bool { true }
    var isInterruptible: Bool { false }
    var isInteractive: Bool { true }
    var transitionDuration: TimeInterval { 0 }
    var percentComplete: CGFloat { 0 }
    var completionVelocity: CGFloat { 0 }
    var completionCurve: UIView.AnimationCurve { .linear }
    var containerView: UIView { UIView() }
    var targetTransform: CGAffineTransform { .identity }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
