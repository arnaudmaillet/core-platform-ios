import UIKit
import UIKit.UIGestureRecognizerSubclass

/// A VIEW'S CLAIM ON THE TOUCHES THAT BEGIN IN IT: a drag born there is
/// never any other gesture's (#3035, the owner on device, 2026-12-19: « le
/// grab du bouton doit être complètement hermétique » — a drag begun on the
/// media page's Follow paged the feed and could start the screen's dismiss).
///
/// Install it with `claimTouchesBegunHere()`. Every drag recognizer on a view
/// that holds the claimer — a pager's pan, a screen's dismiss and edge pans,
/// a swipe stage, a long press on the page — waits for the claim to fail,
/// and it fails only when the touch ends: by then the touch is over, so they
/// never begin. A touch anywhere else never reaches the claim, so nothing
/// else waits. The claimer's own recognizers (a button's press, its glass,
/// its menu) and the window's (the system's, the idle watch) are left alone.
///
/// It never recognizes, so it prevents nothing and delivers every touch as
/// before (PLATFORM_TRAPS § Gestures: a recognizer that recognizes blocks
/// the others); a button keeps its own tracking, a lift outside cancels its
/// tap as UIKit's controls do.
///
/// The map row's claim on its scroll (`MapRowTouchPriority`, #2703) is the
/// same idea, written in Maps before this one, for pans only.
open class TouchClaimRecognizer: UIGestureRecognizer {
    public init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override open func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .failed
    }

    override open func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .failed
    }

    override open func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override open func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override open func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let owner = view else { return false }
        return Self.outranks(otherGestureRecognizer, owner: owner)
    }

    /// Whether a touch begun in `owner` is kept from `other`: a drag — a pan
    /// (edge pans included), a swipe, a long press — on a view that holds
    /// `owner`, other than `owner`'s own and the window's. Pure, for tests.
    public static func outranks(_ other: UIGestureRecognizer, owner: UIView) -> Bool {
        guard let otherView = other.view, Self.isDrag(other) else { return false }
        if otherView.isDescendant(of: owner) || otherView is UIWindow { return false }
        return owner.isDescendant(of: otherView)
    }

    private static func isDrag(_ recognizer: UIGestureRecognizer) -> Bool {
        recognizer is UIPanGestureRecognizer || recognizer is UISwipeGestureRecognizer
            || recognizer is UILongPressGestureRecognizer
    }
}

public extension UIView {
    /// Makes every touch that begins in this view its own (`TouchClaimRecognizer`).
    @discardableResult
    func claimTouchesBegunHere() -> TouchClaimRecognizer {
        if let claim = gestureRecognizers?.lazy.compactMap({ $0 as? TouchClaimRecognizer }).first { return claim }
        let claim = TouchClaimRecognizer()
        addGestureRecognizer(claim)
        return claim
    }
}

public extension UIView {
    /// Makes a touch that began in this view, and is still down, `holder`'s
    /// alone: every other recogniser that tracks it — on this view and on each
    /// view that holds it: the scrollers, the pagers, a sheet's drag, the back
    /// swipe, a screen's pull or dismissal — is cancelled and hears only the
    /// next touch.
    ///
    /// For what a press opens under the finger (the reaction rail, #3215).
    /// `claimTouchesBegunHere()` is said before the touch and for all of them;
    /// this one is said during one touch, and is over with it. The window's
    /// own recognisers are left alone, as there: the system's, the idle watch.
    func takeHeldTouch(for holder: UIGestureRecognizer) {
        for view in sequence(first: holder.view ?? self, next: \.superview) where !(view is UIWindow) {
            for recogniser in view.gestureRecognizers ?? [] where recogniser !== holder && recogniser.isEnabled {
                recogniser.isEnabled = false
                recogniser.isEnabled = true
            }
        }
    }
}
