import CoreNavigation
import DesignSystem
import ObjectiveC
import UIKit

/// What a full-screen page does when it is pulled down from its top (#3279).
public enum PagePull {
    /// Nothing to lose: it follows the finger and closes.
    case closes
    /// Something to lose: it resists, comes back, and asks what its ✕ asks. A
    /// short pull comes back and asks nothing.
    case asks
    /// It stays: something is being created or sent.
    case stays
}

/// A full-screen page that makes something new (the gallery, Text Post, New
/// Channel): pulled down from its top it closes, as a sheet does.
@MainActor
public protocol PagePullClosing: UIViewController {
    /// Read as the pull starts.
    var pagePull: PagePull { get }
    /// What its ✕ does when there is something to lose: the question.
    func askBeforeClosing()
    /// It was pulled closed, nothing to lose: what its ✕ does beside closing.
    func pagePullDidClose()
}

public extension PagePullClosing {
    func pagePullDidClose() {}
}

/// THE PULL THAT CLOSES A FULL-SCREEN PAGE (#3279, the owner 2027-01-02),
/// one for every screen that makes something new. UIKit gives it to its
/// sheets, and nothing to a full-screen page.
///
/// ```
///   a finger down the page, from its bar or from content at its top
///     → the page follows it, 1:1, what it covers standing still under it
///       → let go past a third, or on a flick: it closes
///         let go before: it comes back, without a bounce
/// ```
///
/// - **Only the stack's root**, and only one that says so (`PagePullClosing`):
///   the editor and the last step are pushed, their chevron goes back; the
///   camera says nothing, its vertical drags zoom.
/// - **Content first** (`SwipeContent.probe`): a list scrolled down scrolls.
///   Once at its top, the next pull moves the page.
/// - **What opens it, and what its ✕ does, stay UIKit's**: this animates the
///   dismissals a finger drives, no other.
/// - The release is the app's (`ZoomTransitionGeometry`,
///   `InteractiveSlideDismissal.releaseSpring`).
///
/// ⚠️ NOT `preferredTransition = .zoom`, which closes by a pull too: it also
/// closes on a pinch, which is the gallery's for its photos, and shrinks the
/// page into a card, where these screens rise from the bottom and go back.
///
/// ⚠️ ITS PAN HAS ITS OWN CLASS, for a stack that tells the pans on its view
/// apart: the upload flow's takes UIKit's back swipe by elimination, took this
/// one with it, and the gallery stretched instead of leaving.
@MainActor
public final class PagePullDismissal: NSObject {
    private weak var stack: UINavigationController?
    private var interaction: UIPercentDrivenInteractiveTransition?
    private var answer: PagePull = .stays
    private let pan = PagePullPan()

    /// The share of the page's height past which a release closes it.
    static let closingShare: CGFloat = 1 / 3
    /// How far a page that asks first gives, however far the finger goes.
    static let resistedTravel: CGFloat = 120
    /// How far the FINGER goes before that page asks, without a flick: a few
    /// points slipped down a short text ask nothing.
    static let askingTravel: CGFloat = 60

    /// Gives `stack` its pull. Kept by the stack, for its life.
    @discardableResult
    public static func install(on stack: UINavigationController) -> PagePullDismissal {
        let pull = PagePullDismissal(stack: stack)
        // `transitioningDelegate` is weak.
        objc_setAssociatedObject(stack, &key, pull, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        stack.transitioningDelegate = pull
        return pull
    }

    nonisolated(unsafe) private static var key: UInt8 = 0

    private init(stack: UINavigationController) {
        self.stack = stack
        super.init()
        // Two fingers are the gallery's pinch.
        pan.maximumNumberOfTouches = 1
        pan.delegate = self
        pan.addTarget(self, action: #selector(panned))
        stack.view.addGestureRecognizer(pan)
    }

    private var page: (any PagePullClosing)? {
        guard let stack, stack.viewControllers.count == 1 else { return nil }
        return stack.viewControllers[0] as? any PagePullClosing
    }

    // MARK: - The finger

    @objc private func panned(_ pan: UIPanGestureRecognizer) {
        guard let view = stack?.view.superview ?? stack?.view else { return }
        let travel = pan.translation(in: view).y
        switch pan.state {
        case .began: begin()
        case .changed: move(to: travel)
        case .ended: release(at: travel, velocity: pan.velocity(in: view).y)
        case .cancelled, .failed: release(at: 0, velocity: 0)
        default: break
        }
    }

    /// Whether the stack is up, with nothing over it and nothing under way.
    lazy var isStill: () -> Bool = { [weak stack] in
        guard let stack else { return false }
        return stack.presentingViewController != nil && stack.presentedViewController == nil
            && !stack.isBeingPresented && !stack.isBeingDismissed && stack.transitionCoordinator == nil
    }

    /// Whether a pull starting at `point` of the stack's view is the page's.
    func mayBegin(at point: CGPoint) -> Bool {
        guard interaction == nil, let stack, let page, page.pagePull != .stays, isStill() else { return false }
        return SwipeContent.probe(at: point, slot: .downward, in: stack.view) == .none
    }

    func begin() {
        guard interaction == nil, let stack, let page else { return }
        answer = page.pagePull
        hasClosed = false
        let driver = UIPercentDrivenInteractiveTransition()
        interaction = driver
        // The close everything else goes through: once, and never another's.
        let started = stack.closePresentation { [self, page] in
            // The stack, which keeps this, may be gone by now.
            guard hasClosed else { return }
            page.pagePullDidClose()
        }
        if !started { interaction = nil }
    }

    func move(to travel: CGFloat) {
        interaction?.update(progress(at: travel))
    }

    func release(at travel: CGFloat, velocity: CGFloat) {
        guard let driver = interaction else { return }
        interaction = nil
        let share = progress(at: travel)
        let end = Self.end(of: answer, share: share, travel: travel, velocity: velocity)
        let closes = end == .closes
        hasClosed = closes
        driver.timingCurve = InteractiveSlideDismissal.releaseSpring(
            progress: share, velocity: velocity, span: span, commit: closes
        )
        if closes { return driver.finish() }
        // Asked once the page is back: a screen on its way presents nothing.
        stack?.transitionCoordinator?.animate(alongsideTransition: nil) { [weak self] _ in
            guard end == .asks else { return }
            Task { @MainActor in self?.page?.askBeforeClosing() }
        }
        driver.cancel()
    }

    private var hasClosed = false

    enum End {
        case closes, comesBack
        /// Back, then the question.
        case asks
    }

    /// What a release does, the page `share` of its height down.
    static func end(of answer: PagePull, share: CGFloat, travel: CGFloat, velocity: CGFloat) -> End {
        switch answer {
        case .asks:
            travel >= askingTravel || velocity >= ZoomTransitionGeometry.flickVelocity ? .asks : .comesBack
        case .stays: .comesBack
        case .closes: ZoomTransitionGeometry.shouldCompleteDismissal(
            progress: share, velocity: velocity, progressThreshold: closingShare
        ) ? .closes : .comesBack
        }
    }

    private var span: CGFloat { stack?.view.bounds.height ?? 0 }

    /// How far down the page stands for a finger `travel` down.
    func progress(at travel: CGFloat) -> CGFloat {
        let shown = answer == .asks
            ? ZoomTransitionGeometry.rubberBand(max(travel, 0), limit: Self.resistedTravel) : travel
        return ZoomTransitionGeometry.dismissProgress(translation: shown, span: span)
    }
}

/// The finger that pulls a page closed, and nobody else's.
public final class PagePullPan: UIPanGestureRecognizer {}

extension PagePullDismissal: UIGestureRecognizerDelegate {
    public func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pan, let view = stack?.view else { return false }
        let velocity = pan.velocity(in: view)
        guard velocity.y > abs(velocity.x) else { return false }
        return mayBegin(at: pan.dragOrigin(in: view))
    }

    /// The content's scroll waits for the page's answer: it stretching and the
    /// page moving are one or the other.
    public func gestureRecognizer(
        _ recognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer
    ) -> Bool {
        other.view is UIScrollView && other is UIPanGestureRecognizer
    }
}

extension PagePullDismissal: UIViewControllerTransitioningDelegate {
    public func animationController(
        forDismissed dismissed: UIViewController
    ) -> (any UIViewControllerAnimatedTransitioning)? {
        interaction == nil ? nil : TimelineSlidePopAnimator(axis: .vertical, parallax: 0)
    }

    public func interactionControllerForDismissal(
        using animator: any UIViewControllerAnimatedTransitioning
    ) -> (any UIViewControllerInteractiveTransitioning)? {
        interaction
    }
}
