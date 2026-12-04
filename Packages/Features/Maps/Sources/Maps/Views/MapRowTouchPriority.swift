import UIKit
import UIKit.UIGestureRecognizerSubclass

/// The map row's claim on its touches (#2703, the owner 2026-12-04: "cette
/// scrollview doit être prioritaire sur tout le reste / gesture de
/// l'écran"). Installed on the row's collection view (`MapFilterBarView`).
///
/// **Priority.** Every pan on a view that holds the row — the stack's back
/// swipes, the drawer's pans, anything a container adds later — waits for
/// this recognizer to fail, and it fails only when the touch ends: a touch
/// that starts in the row belongs to the row's scroll. It only sees touches
/// that land in the row, so a drag anywhere else on the screen is never
/// delayed. The row's own recognizers (its pan, the cells' taps, the menu)
/// and the window's (the system's gates, the glass) are left alone.
///
/// It never recognizes, so it prevents nothing and delivers every touch as
/// before (`PLATFORM_TRAPS.md` § Gestures: a recognizer that recognizes
/// blocks the others).
///
/// **The finger, first hand.** A recognizer sees the touch as it lands and as
/// it lifts, before the scroll view's delayed content touches: the row stops
/// a snap still animating the moment a finger lands (`onTouchDown`), and
/// snaps home when a touch that only stopped a deceleration lifts without
/// dragging (`onTouchUp`), which no `scrollViewWillEndDragging` reports.
final class MapRowTouchPriority: UIGestureRecognizer {
    var onTouchDown: (() -> Void)?
    var onTouchUp: (() -> Void)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesBegan(touches, with: event)
        onTouchDown?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesEnded(touches, with: event)
        state = .failed
        onTouchUp?()
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        super.touchesCancelled(touches, with: event)
        state = .failed
        onTouchUp?()
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    override func shouldBeRequiredToFail(by otherGestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let row = view else { return false }
        return Self.outranks(otherGestureRecognizer, row: row)
    }

    /// Whether a touch in `row` goes to the row before `other`: a pan on a
    /// view that contains the row, other than the row itself and the window.
    /// Pure, for tests.
    static func outranks(_ other: UIGestureRecognizer, row: UIView) -> Bool {
        guard let otherView = other.view, other is UIPanGestureRecognizer else { return false }
        if otherView.isDescendant(of: row) || otherView is UIWindow { return false }
        return row.isDescendant(of: otherView)
    }
}
