import LaunchArguments
import ObjectiveC
import UIKit

/// THE ONE PACE OF EVERY SHEET (#3018, the owner 2026-12-18). Every sheet the
/// app presents opens, closes and changes detent on one timing — Instagram's
/// pace, filmed: open to rest in 0.19 s, closed in 0.12–0.15 s — where
/// UIKit's own sheet spring took 0.44 s to rest, a long tail. It reverses,
/// for sheets, the rule "leave native latency to UIKit" (2026-11-05).
///
/// ONE CONTRACT, ADOPTERS DECLARE, THE CORE DECIDES (#3016). A screen
/// presented as a sheet says so, once, where it is set up:
///
///     let sheet = navigation.adoptSheet()      // instead of `.pageSheet`
///     sheet?.detents = [.medium(), .large()]
///
/// and changes its detent through `animateOnPace(_:)`, never UIKit's
/// `animateChanges(_:)`. Nothing else: no site names a duration or a curve
/// (`SheetPaceGuardTests`).
///
/// ⚠️ STILL UIKIT'S OWN SHEET (the spike, 2026-12-18): a `.pageSheet` keeps
/// its `UISheetPresentationController` — detents, grabber, drag, keyboard
/// avoidance, VoiceOver, undimmed detents — and only its present and dismiss
/// animations are ours (`SheetPaceTransitions`): a transitioning delegate's
/// animators are honoured for every presentation style, its presentation
/// controller only for `.custom`, so the sheet stays native.
///
/// ⚠️ WHAT STAYS UIKIT'S, out of reach of a public hook:
/// - **a drag let go** — closing, or springing back, or to another detent:
///   the sheet's own interaction, which carries the finger's velocity. A
///   dismissal that a drag drives is handed back to UIKit
///   (`SheetPaceTransitions.isDriven(byHand:)`): a custom animator there
///   would cut the finger off the sheet;
/// - **the keyboard** raising or holding a sheet: the keyboard's own curve;
/// - **system sheets** the app does not set up (the share sheet, the photo
///   and document pickers, alerts, Apple's sign-in): iOS's timing.
///
/// ON BY DEFAULT; `-sheet-pace-off` (Debug and Release), read at each
/// adoption, gives UIKit's timing back to compare: `adoptSheet()` is then
/// exactly `.pageSheet` and `animateOnPace` exactly `animateChanges`.
public enum SheetPace {
    /// The launch argument (or the debug dashboard's switch) that turns the
    /// contract off.
    public static let flag = "-sheet-pace-off"

    /// Whether sheets adopted from now on run on the contract.
    public static var isOn: Bool { !DebugFlags.isOn("-sheet-pace-off") }

    /// Whether `arguments` leave it on: the tests' way in.
    static func isOn(in arguments: [String]) -> Bool {
        !DebugFlags.isOn(flag, arguments: arguments)
    }

    /// The ways a sheet moves on its own.
    public enum Leg: CaseIterable, Sendable {
        /// From the screen's bottom edge to its detent.
        case open
        /// From where it stands to off the screen.
        case close
        /// From one detent to another, asked in code.
        case detent
    }

    /// How long `leg` takes, from its first moving frame to rest (≤ 12
    /// frames at 60 fps open, ≤ 10 closed: the owner's targets): a surface's
    /// pace (`MotionPace`, #3140).
    public static func duration(of leg: Leg) -> TimeInterval {
        switch leg {
        case .open, .detent: MotionPace.duration(of: .surface, .arriving)
        case .close: MotionPace.duration(of: .surface, .leaving)
        }
    }

    /// THE CURVE, every leg: a cubic with the shape of a critically damped
    /// spring — off its mark at once, no overshoot (every control value in
    /// 0…1), 93 % of the way at half the duration and 99 % by 77 %, so the
    /// last frames move under a point: no visible tail.
    ///
    /// ⚠️ A CUBIC, NOT UIKIT'S SPRING: a spring given a duration is made to
    /// settle inside it and spends most of it creeping (HeroTiming measured
    /// 90 % of the travel in a third of the time); a cubic ends when it says.
    public static let curve = (CGPoint(x: 0.2, y: 0.8), CGPoint(x: 0.3, y: 1))

    /// The share of the way `curve` has gone at `time` (0…1 of a leg's
    /// duration): what the timing parameters draw, for the tests.
    public static func progress(atTime time: CGFloat) -> CGFloat {
        let (first, second) = curve
        func point(_ share: CGFloat, _ near: CGFloat, _ far: CGFloat) -> CGFloat {
            let rest = 1 - share
            return 3 * rest * rest * share * near + 3 * rest * share * share * far + share * share * share
        }
        let target = min(max(time, 0), 1)
        var low: CGFloat = 0
        var high: CGFloat = 1
        for _ in 0..<48 {
            let mid = (low + high) / 2
            if point(mid, first.x, second.x) < target { low = mid } else { high = mid }
        }
        return point((low + high) / 2, first.y, second.y)
    }

    /// The timing every sheet animation is built on.
    @MainActor
    public static func timing() -> UICubicTimingParameters {
        UICubicTimingParameters(controlPoint1: curve.0, controlPoint2: curve.1)
    }

    /// The property animator of `leg`.
    @MainActor
    public static func animator(for leg: Leg) -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(duration: duration(of: leg), timingParameters: timing())
    }
}

public extension UIViewController {
    /// Makes this screen a NATIVE SHEET on the app's one pace (#3018): the one
    /// way a sheet is set up. Returns its sheet presentation controller, for
    /// its detents and its grabber — nil only where UIKit gives a sheet none.
    ///
    /// With `-sheet-pace-off` it is `modalPresentationStyle = .pageSheet` and
    /// nothing more.
    @discardableResult
    func adoptSheet(arguments: [String]? = nil) -> UISheetPresentationController? {
        modalPresentationStyle = .pageSheet
        if arguments.map(SheetPace.isOn(in:)) ?? SheetPace.isOn {
            let transitions = SheetPaceTransitions()
            // ⚠️ `transitioningDelegate` IS WEAK: the screen keeps its own.
            objc_setAssociatedObject(self, &SheetPaceKey.transitions, transitions, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
            transitioningDelegate = transitions
        }
        return sheetPresentationController
    }

    /// Whether this screen was adopted as a sheet on the contract's pace.
    var runsOnSheetPace: Bool {
        transitioningDelegate is SheetPaceTransitions
    }
}

public extension UISheetPresentationController {
    /// A change of detent, or of any of the sheet's properties, on the app's
    /// pace (#3018): `animateChanges(_:)` with `-sheet-pace-off`.
    ///
    /// ⚠️ OUR ANIMATION AROUND UIKIT'S LAYOUT: the change is
    /// made and the sheet laid out inside one property animator, so the
    /// frames UIKit sets take our duration and curve (the spike, 2026-12-18).
    func animateOnPace(_ changes: @escaping () -> Void) {
        guard presentedViewController.runsOnSheetPace || presentedViewController.parent?.runsOnSheetPace == true,
              let container = containerView else {
            animateChanges(changes)
            return
        }
        let animator = SheetPace.animator(for: .detent)
        animator.addAnimations {
            changes()
            container.setNeedsLayout()
            container.layoutIfNeeded()
        }
        animator.startAnimation()
    }
}

private enum SheetPaceKey {
    nonisolated(unsafe) static var transitions: UInt8 = 0
}

/// The present and dismiss animators of a sheet on the contract
/// (`adoptSheet()`): the sheet presentation controller stays UIKit's.
final class SheetPaceTransitions: NSObject, UIViewControllerTransitioningDelegate {
    func animationController(
        forPresented presented: UIViewController, presenting: UIViewController, source: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        SheetPaceAnimator(leg: .open)
    }

    func animationController(forDismissed dismissed: UIViewController) -> (any UIViewControllerAnimatedTransitioning)? {
        // A drag drives this dismissal: UIKit's own interaction keeps it,
        // with the finger's velocity.
        guard let container = dismissed.presentationController?.containerView,
              !Self.isDriven(byHand: container) else { return nil }
        return SheetPaceAnimator(leg: .close)
    }

    /// Whether a pan somewhere in the sheet — its own drag, or a list
    /// scrolled down from its top, which drags the sheet — is under way or
    /// just let go.
    @MainActor
    static func isDriven(byHand container: UIView) -> Bool {
        var views: [UIView] = [container]
        while let view = views.popLast() {
            let dragging = view.gestureRecognizers?.contains { recognizer in
                recognizer is UIPanGestureRecognizer
                    && [.began, .changed, .ended].contains(recognizer.state)
            } ?? false
            if dragging { return true }
            views.append(contentsOf: view.subviews)
        }
        return false
    }
}

/// One leg of a sheet: its whole frame slides up from the screen's bottom
/// edge, or down off it, on the contract's duration and curve, through a
/// UIKit property animator — the presentation layer is where the sheet is,
/// as every follower reads it (the comments' media,
/// `SnapCommentsSheetSession.follow`).
final class SheetPaceAnimator: NSObject, UIViewControllerAnimatedTransitioning {
    let leg: SheetPace.Leg

    init(leg: SheetPace.Leg) {
        self.leg = leg
    }

    func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
        SheetPace.duration(of: leg)
    }

    func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {
        let container = transitionContext.containerView
        let opening = leg == .open
        let key: UITransitionContextViewControllerKey = opening ? .to : .from
        guard let screen = transitionContext.viewController(forKey: key),
              let presentation = screen.presentationController,
              let presented = presentation.presentedView ?? transitionContext.view(forKey: opening ? .to : .from)
        else {
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
            return
        }
        if opening, presented.superview == nil {
            container.addSubview(presented)
            presented.frame = presentation.frameOfPresentedViewInContainerView
        }
        container.layoutIfNeeded()
        // ⚠️ THE WHOLE SHEET, NOT ITS SCREEN'S VIEW (the spike, 2026-12-18):
        // the sheet's glass is a view of the container's beside the one that
        // holds the screen. Slid alone, the screen left the glass standing at
        // its detent. Every view of the container slides but one that fills
        // it — UIKit's dimming, which fades on its own.
        var holder = presented
        while let parent = holder.superview, parent !== container { holder = parent }
        let sheet = [holder] + container.subviews.filter { part in
            part !== holder && !part.frame.insetBy(dx: -0.5, dy: -0.5).contains(container.bounds)
        }
        // From the screen's bottom edge, all of the sheet below it.
        let offset = max(0, container.bounds.height - holder.frame.minY)
        // ⚠️ THE MODEL FRAME, ON A UIKIT ANIMATOR — NEVER A LAYER'S OFFSET
        // (the spike, 2026-12-18): the sheet's glass is drawn where UIKit
        // knows the sheet stands. Slid by an additive layer animation, the
        // content moved and the glass stood white at the detent until the
        // end. Moved through UIView's own animation, both go together, as
        // UIKit's spring moves them.
        let animator = SheetPace.animator(for: leg)
        for part in sheet {
            let rest = part.center
            if opening {
                UIView.performWithoutAnimation { part.center = CGPoint(x: rest.x, y: rest.y + offset) }
                animator.addAnimations { part.center = rest }
            } else {
                animator.addAnimations { part.center = CGPoint(x: rest.x, y: rest.y + offset) }
            }
        }
        animator.addCompletion { _ in
            transitionContext.completeTransition(!transitionContext.transitionWasCancelled)
        }
        animator.startAnimation()
    }
}
