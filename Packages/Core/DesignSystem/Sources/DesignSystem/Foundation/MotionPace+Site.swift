import LaunchArguments
import UIKit

/// A SITE ON THE CONTRACT (#3140, step 2), the default since the owner's yes
/// on the device (2026-12-27); `-motion-pace-off` gives each its old time back:
///
///     MotionPace.animate(.element, .arriving, today: .spring(0.45, bounce: 0.3)) {
///         lock.alpha = 1
///     }
///
/// It takes its role's time and keeps its shape. With the flag, the animation
/// is exactly the one it was: `today`. When the flag goes, so does every
/// `today:`.
extension MotionPace {
    /// The launch argument (or the debug dashboard's switch), read as each
    /// animation starts, in Debug and Release.
    public static let flag = "-motion-pace-off"
    public static var isOn: Bool { !DebugFlags.isOn("-motion-pace-off") }

    /// How an animation is timed.
    public enum Timing: Equatable, Sendable {
        /// Over a duration, on the curve of its options.
        case ease(TimeInterval)
        /// `UIView.animate(springDuration:bounce:)`.
        case spring(TimeInterval, bounce: CGFloat = 0)
        /// `UIView.animate(withDuration:usingSpringWithDamping:)`: UIKit makes
        /// the spring settle within the duration.
        case damped(TimeInterval, ratio: CGFloat)
    }

    /// What Reduce Motion (`MotionPreference`: iOS's, the app's, Low Power
    /// Mode) makes of an animation.
    public enum ReducedMotion: Sendable {
        /// The change, at once.
        case still
        /// The animation as it is: a fade, or what a finger let go of.
        case plays
    }

    /// The timing of `role` that way: `today`'s curve or bounce over the
    /// role's time, never slower than `today`; `today` itself with the pace
    /// off. A damped spring keeps its damping, so its bounce.
    public static func timing(of role: Role, _ way: Way, today: Timing, isOn: Bool = isOn) -> Timing {
        guard isOn else { return today }
        switch today {
        case .ease(let time): return .ease(min(time, duration(of: role, way)))
        case .spring(let time, let bounce):
            return .spring(min(time, springDuration(of: role, way, bounce: bounce)), bounce: bounce)
        case .damped(_, let ratio):
            return .spring(springDuration(of: role, way, bounce: 1 - ratio), bounce: 1 - ratio)
        }
    }

    /// A duration on a curve, for a motion that is not one `UIView.animate`.
    public static func duration(of role: Role, _ way: Way, today: TimeInterval, isOn: Bool = isOn) -> TimeInterval {
        isOn ? min(today, duration(of: role, way)) : today
    }

    /// A spring's duration, for a motion that is not one `UIView.animate`.
    public static func springDuration(
        of role: Role, _ way: Way, bounce: CGFloat = 0, today: TimeInterval, isOn: Bool = isOn
    ) -> TimeInterval {
        isOn ? min(today, springDuration(of: role, way, bounce: bounce)) : today
    }

    /// A finger's speed as a spring takes it: distances to the target a
    /// second, for `distance` points still to go. Zero once it is there.
    public static func velocity(_ pointsPerSecond: CGFloat, over distance: CGFloat) -> CGFloat {
        abs(distance) > 1 ? min(max(pointsPerSecond / distance, -30), 30) : 0
    }

    /// Runs `animations` as `role` moves that way.
    ///
    /// - Parameters:
    ///   - today: how it is timed with the pace off.
    ///   - options: what nearly every site asks for: touches go through, and an
    ///     interrupted motion goes on from where it is drawn.
    ///   - velocity: what a finger let go at (`velocity(_:over:)`): the
    ///     spring takes it. With the pace off it starts from rest, as before.
    ///   - reduced: what Reduce Motion makes of it.
    @MainActor
    public static func animate(
        _ role: Role, _ way: Way, today: Timing, velocity: CGFloat = 0, delay: TimeInterval = 0,
        options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState],
        underReduceMotion reduced: ReducedMotion = .still,
        animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil
    ) {
        if reduced == .still, MotionPreference.reducesMotion {
            animations()
            completion?(true)
            return
        }
        run(
            timing(of: role, way, today: today), onItsOwnTime: isOn, velocity: velocity, delay: delay,
            options: options, animations: animations, completion: completion
        )
    }

    /// ⚠️ `onItsOwnTime`, WHATEVER RUNS AROUND IT: a row told of the select mode
    /// by `isEditing` is inside UIKit's own animation, and took its 0.43 s
    /// whatever its number (filmed, 2026-12-27). All three options: without
    /// `overrideInheritedOptions` it kept UIKit's curve, cut short at its own
    /// time, and jumped to its end.
    @MainActor
    static func run(
        _ timing: Timing, onItsOwnTime: Bool, velocity: CGFloat = 0, delay: TimeInterval = 0,
        options: UIView.AnimationOptions = [.allowUserInteraction, .beginFromCurrentState],
        animations: @escaping () -> Void, completion: ((Bool) -> Void)? = nil
    ) {
        let own: UIView.AnimationOptions = [
            .overrideInheritedDuration, .overrideInheritedCurve, .overrideInheritedOptions
        ]
        let options = onItsOwnTime ? options.union(own) : options
        switch timing {
        case .ease(let time):
            UIView.animate(
                withDuration: time, delay: delay, options: options, animations: animations, completion: completion
            )
        case .spring(let time, let bounce):
            UIView.animate(
                springDuration: time, bounce: bounce, initialSpringVelocity: onItsOwnTime ? velocity : 0,
                delay: delay, options: options, animations: animations, completion: completion
            )
        case .damped(let time, let ratio):
            UIView.animate(
                withDuration: time, delay: delay, usingSpringWithDamping: ratio, initialSpringVelocity: 0,
                options: options, animations: animations, completion: completion
            )
        }
    }
}
