import UIKit

/// Whether a finger is on the map (#2939): the top three never change by
/// themselves while one is — a pan, a pinch, a press. The camera's movers
/// miss a finger held still: markers arriving then would have picked the
/// three again under the finger.
///
/// Recognises nothing and takes nothing: it watches the touches, alongside
/// every other gesture and never prevented by one, until the last finger
/// lifts, then fails.
final class MapFingerWatch: UIGestureRecognizer, UIGestureRecognizerDelegate {
    /// The fingers on the map now.
    private(set) var fingers = 0
    /// Every finger that ever landed: a touch since a moment is a change
    /// of this count (#2938, the opening's late move).
    private(set) var touches = 0
    /// The most fingers down at once since the first of them landed (#3213):
    /// a gesture two fingers took part in is never steered.
    private(set) var mostAtOnce = 0
    private let onLift: @MainActor () -> Void

    var isDown: Bool { fingers > 0 }

    /// Whether the three may be picked: the camera at rest (no mover) and
    /// no finger on the map. Pure.
    static func mayPick(movers: Int, fingers: Int) -> Bool {
        movers == 0 && fingers == 0
    }

    init(onLift: @escaping @MainActor () -> Void) {
        self.onLift = onLift
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        fingersLanded(touches.count)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        fingersLifted(touches.count)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        fingersLifted(touches.count)
    }

    func fingersLanded(_ count: Int) {
        mostAtOnce = fingers == 0 ? count : max(mostAtOnce, fingers + count)
        fingers += count
        touches += count
    }

    /// `count` fingers lifted: the last one reports the lift, and the watch
    /// fails, to watch the next touch afresh.
    func fingersLifted(_ count: Int) {
        guard fingers > 0 else { return }
        fingers = max(0, fingers - count)
        guard fingers == 0 else { return }
        onLift()
        state = .failed
    }

    /// ⚠️ A RESET IS A LIFT: whatever ended the watch, no finger counts any
    /// more — a count left up would hold the three for the session.
    override func reset() {
        super.reset()
        guard fingers > 0 else { return }
        fingers = 0
        onLift()
    }

    override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer
    ) -> Bool { true }
}

extension MapboxCanvas {
    /// The last finger lifted (#2939): the three may be picked again, once
    /// the map rests.
    func lastFingerLifted() {
        livePreviewOver()
        // Before the gesture's own end: the map rests once, after both.
        northReturn.fingersLifted()
        guard movers == 0 else { return }
        freeNavFingerLifted()
        scheduleTopThreePick()
    }
}
