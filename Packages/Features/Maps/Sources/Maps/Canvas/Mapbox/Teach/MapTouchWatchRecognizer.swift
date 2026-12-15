import UIKit

/// Reports the first finger landing on its view and the last one lifting,
/// and takes nothing (#2940: the ghost thumb's "any touch stops it" and its
/// idle clock). It never begins, never prevents another gesture nor is
/// prevented by one, delays no touch, and fails once every finger is up —
/// every other gesture runs as if it were not there, as
/// `MapboxTouchDownRecognizer` does for the touch down alone.
final class MapTouchWatchRecognizer: UIGestureRecognizer {
    private let onDown: @MainActor () -> Void
    private let onUp: @MainActor () -> Void
    private var fingers = 0

    init(onDown: @escaping @MainActor () -> Void, onUp: @escaping @MainActor () -> Void) {
        self.onDown = onDown
        self.onUp = onUp
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if fingers == 0 { onDown() }
        fingers += touches.count
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        lift(touches.count)
    }

    private func lift(_ count: Int) {
        fingers -= count
        guard fingers <= 0 else { return }
        fingers = 0
        onUp()
        state = .failed
    }

    override func reset() {
        super.reset()
        // Failed or cancelled with a finger still counted: the lift is told.
        if fingers > 0 { onUp() }
        fingers = 0
    }

    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
}
