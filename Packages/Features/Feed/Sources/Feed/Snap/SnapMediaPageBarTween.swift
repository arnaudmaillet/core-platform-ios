import DesignSystem
import UIKit

extension SnapMediaPageBarView {
    /// How long the strip takes to dim once nothing has woken it for a while;
    /// a text page's bar (`PlayheadBarView`) and the comments' band
    /// (`SnapBandRest`) rest as it does.
    static var restFade: TimeInterval { MotionPace.duration(of: .element, .leaving, today: 0.45) }

    /// A value eased toward a target over a duration — driven by a display
    /// link because the bar is laid out by hand, 30 times a second by the
    /// playhead feed, and a `UIView` animation of its frames would be cut
    /// by the next feed.
    struct Tween {
        /// How the value travels: an ease-out, or a short spring that
        /// overshoots its target once and settles (#2252, the line's release).
        enum Curve {
            case easeOut
            case spring
        }

        private(set) var value: CGFloat = 0
        private var from: CGFloat = 0
        private var to: CGFloat = 0
        private var start: CFTimeInterval = 0
        private var duration: CFTimeInterval = 0
        private var curve: Curve = .easeOut
        /// Whether the value has reached its target. A flag rather than
        /// `value != to`: a spring passes through its target on the way to
        /// the overshoot, and must not stop there.
        private var arrived = true

        var isMoving: Bool { !arrived }

        mutating func settle(at target: CGFloat) {
            value = target
            from = target
            to = target
            duration = 0
            arrived = true
        }

        mutating func move(
            to target: CGFloat, duration: CFTimeInterval, now: CFTimeInterval, curve: Curve = .easeOut
        ) {
            guard target != to || value != target else { return }
            guard duration > 0 else { return settle(at: target) }
            from = value
            to = target
            start = now
            self.duration = duration
            self.curve = curve
            arrived = false
        }

        /// Advances to `now`, along the move's curve.
        mutating func step(now: CFTimeInterval) {
            guard isMoving else { return }
            let progress = min(max((now - start) / duration, 0), 1)
            let eased: Double = curve == .spring ? Self.springProgress(progress) : 1 - pow(1 - progress, 3)
            if progress >= 1 {
                value = to
                arrived = true
            } else {
                value = from + (to - from) * CGFloat(eased)
            }
        }

        /// A damped spring over the move's duration: 0 at the start, exactly
        /// 1 at the end (the cosine's quarter-turn lands there), one overshoot
        /// of about 9 % around 40 % of the way.
        static func springProgress(_ progress: Double) -> Double {
            let damping: Double = 6
            let frequency: Double = 2.5 * .pi
            return 1 - exp(-damping * progress) * cos(frequency * progress)
        }
    }
}
