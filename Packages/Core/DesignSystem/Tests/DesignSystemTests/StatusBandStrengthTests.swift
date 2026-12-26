import Testing
import UIKit
@testable import DesignSystem

/// The status band's strength (#2827, the owner 2026-12-11): each screen
/// states how strong the window's band is over it (`StatusBandDeclaring`,
/// 1 by default); the band follows the screen in front — at once, or
/// alongside a transition and back if it is cancelled — and a chevron stack
/// hands it its screen on top as it pushes, pops and appears.
///
/// ⚠️ Each test that needs a window on screen hosts its OWN and takes it
/// down before returning (`visible-window-suite-release-crash`).
@MainActor
struct StatusBandStrengthTests {

    // MARK: The declaration

    @Test func aScreenThatStatesNothingGetsTheWholeBand() {
        #expect(UIViewController().declaredStatusBandStrength == 1)
    }

    @Test func aScreenStatesItsOwn() {
        #expect(Declaring(0.4).declaredStatusBandStrength == 0.4)
        #expect(Declaring(0).declaredStatusBandStrength == 0)
    }

    // MARK: The strength

    @Test func aNewBandIsAtFullStrength() {
        #expect(StatusBarBlurView().strength == 1)
    }

    /// The strength is the edge effect's opacity, kept within 0…1 — the band
    /// itself stays fully shown (its alpha is the tab swipe's to set).
    @Test func theStrengthIsTheEffectsOpacityWithinZeroAndOne() {
        let band = StatusBarBlurView()
        band.strength = 0.3
        // The opacity is single precision on iOS 26: 0.3 reads 0.30000001.
        #expect(abs(band.edgeScrollView.alpha - 0.3) < 0.0001)
        #expect(band.alpha == 1)
        band.strength = 1.6
        #expect(band.strength == 1)
        band.strength = -0.2
        #expect(band.strength == 0)
    }

    // MARK: Following

    @Test func withNoTransitionItTakesTheStrengthAtOnce() {
        let band = StatusBarBlurView()
        band.follow(strength: 0.25, alongside: nil)
        #expect(band.strength == 0.25)
        band.follow(Declaring(0.6), alongside: nil)
        #expect(band.strength == 0.6)
        band.follow(UIViewController(), alongside: nil)
        #expect(band.strength == 1, "a screen that states nothing: the whole band")
        band.follow(strength: 4, alongside: nil)
        #expect(band.strength == 1, "clamped")
    }

    /// Alongside the transition — an interactive pop's finger drives it —
    /// and kept once it completes.
    @Test func alongsideATransitionItLandsWithIt() {
        let band = StatusBarBlurView()
        let transition = FakeTransition()
        band.follow(strength: 0.2, alongside: transition)
        #expect(band.strength == 1, "nothing before the transition runs")
        transition.run(cancelled: false)
        #expect(band.strength == 0.2)
    }

    /// A back swipe let go: the band goes back to the strength it had.
    @Test func aCancelledTransitionGivesTheStrengthBack() {
        let band = StatusBarBlurView()
        band.strength = 0.5
        let transition = FakeTransition()
        band.follow(Declaring(0.9), alongside: transition)
        transition.run(cancelled: true)
        #expect(band.strength == 0.5)
    }

    @Test func anUnanimatedTransitionIsNotWaitedFor() {
        let band = StatusBarBlurView()
        let transition = FakeTransition(animated: false)
        band.follow(strength: 0.7, alongside: transition)
        #expect(band.strength == 0.7)
        #expect(transition.animations.isEmpty)
    }

    // MARK: A chevron stack hands it its screen on top

    @Test func aStackHandsTheBandEachScreenOnTop() {
        hosting { window, band in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            window.rootViewController = stack
            window.layoutIfNeeded()
            #expect(band.strength == 1)
            stack.pushViewController(Declaring(0.35), animated: false)
            #expect(band.strength == 0.35, "pushed")
            stack.pushViewController(Declaring(0.8), animated: false)
            #expect(band.strength == 0.8, "pushed again")
            _ = stack.popViewController(animated: false)
            #expect(band.strength == 0.35, "popped")
            _ = stack.popToRootViewController(animated: false)
            #expect(band.strength == 1, "back at the root")
            stack.setViewControllers([UIViewController(), Declaring(0)], animated: false)
            #expect(band.strength == 0, "re-set")
        }
    }

    /// A stack off the window (a tab not shown) leaves the band alone.
    @Test func aStackOffTheWindowLeavesTheBandAlone() {
        hosting { _, band in
            let stack = ChevronBackNavigationController(rootViewController: UIViewController())
            stack.pushViewController(Declaring(0.1), animated: false)
            #expect(band.strength == 1)
        }
    }

    /// Only a stack in front sets it: a sheet leaves the band — over what its
    /// presenter shows behind the clock — at its presenter's strength; a
    /// full-screen presentation sets it. (Synchronous state only: a modal
    /// never completes in a package test host.)
    @Test func aSheetNeverSetsTheBandAFullScreenStackDoes() {
        hosting { window, _ in
            let presenter = UIViewController()
            window.rootViewController = presenter
            window.layoutIfNeeded()
            let sheet = ChevronBackNavigationController(rootViewController: UIViewController())
            sheet.modalPresentationStyle = .pageSheet
            presenter.present(sheet, animated: false)
            #expect(!sheet.setsStatusBand)
            sheet.dismiss(animated: false)
            let cover = ChevronBackNavigationController(rootViewController: UIViewController())
            cover.modalPresentationStyle = .overFullScreen
            #expect(cover.setsStatusBand, "not presented yet: in front")
        }
        let tabStack = ChevronBackNavigationController(rootViewController: UIViewController())
        #expect(tabStack.setsStatusBand, "the app's own stack, nothing over it")
    }

    // MARK: Helpers

    /// A window on screen with the band in it, taken down at the end.
    private func hosting(_ body: (UIWindow, StatusBarBlurView) -> Void) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.makeKeyAndVisible()
        let band = StatusBarBlurView.install(in: window)
        body(window, band)
        window.rootViewController = nil
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
        window.layoutIfNeeded()
    }
}

/// A screen stating its strength.
@MainActor
private final class Declaring: UIViewController, StatusBandDeclaring {
    let statusBandStrength: CGFloat

    init(_ strength: CGFloat) {
        statusBandStrength = strength
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// A transition the test runs by hand: its alongside animations, then its
/// completions, cancelled or not. Shared with `ScreenBottomEdgeTests`.
@MainActor
final class FakeTransition: NSObject, UIViewControllerTransitionCoordinator {
    private(set) var animations: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private var completions: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private var releases: [(any UIViewControllerTransitionCoordinatorContext) -> Void] = []
    private var wasCancelled = false
    private var isHeld = true
    private let runsAnimated: Bool
    private let container = UIView()

    init(animated: Bool = true) {
        runsAnimated = animated
    }

    /// The finger commits: the interaction is over, the landing still to come.
    func release() {
        isHeld = false
        releases.forEach { $0(self) }
    }

    func run(cancelled: Bool) {
        animations.forEach { $0(self) }
        wasCancelled = cancelled
        completions.forEach { $0(self) }
    }

    func animate(
        alongsideTransition animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        animation.map { animations.append($0) }
        completion.map { completions.append($0) }
        return true
    }

    func animateAlongsideTransition(
        in view: UIView?,
        animation: ((any UIViewControllerTransitionCoordinatorContext) -> Void)?,
        completion: ((any UIViewControllerTransitionCoordinatorContext) -> Void)? = nil
    ) -> Bool {
        animate(alongsideTransition: animation, completion: completion)
    }

    typealias Handler = (any UIViewControllerTransitionCoordinatorContext) -> Void
    func notifyWhenInteractionEnds(_ handler: @escaping Handler) {}
    func notifyWhenInteractionChanges(_ handler: @escaping Handler) { releases.append(handler) }

    var isAnimated: Bool { runsAnimated }
    var presentationStyle: UIModalPresentationStyle { .none }
    var initiallyInteractive: Bool { true }
    var isInterruptible: Bool { false }
    var isInteractive: Bool { isHeld }
    var isCancelled: Bool { wasCancelled }
    var transitionDuration: TimeInterval { 0.35 }
    var percentComplete: CGFloat { 0 }
    var completionVelocity: CGFloat { 1 }
    var completionCurve: UIView.AnimationCurve { .easeInOut }
    var containerView: UIView { container }
    var targetTransform: CGAffineTransform { .identity }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? { nil }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { nil }
}
