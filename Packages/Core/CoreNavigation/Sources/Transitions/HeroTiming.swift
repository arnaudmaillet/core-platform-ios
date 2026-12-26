import DesignSystem
import LaunchArguments
import UIKit

/// THE ONE TIMING of every hero leg (#3005): the present, the chevron's
/// close, a released grab's landing or its way back to the page, a caught
/// flight let go, and what rides them (the free channel, the landing cover's
/// late framing). One curve, and one duration for each way (`Leg`): 0.3 s to
/// open, 0.22 s to close, whatever the source; a hand only changes how fast
/// the curve leaves its mark.
///
/// ⚠️ WHAT IT REPLACED, measured. The present flew a critically damped
/// UIKit spring over 0.42 s with a push-off (`dampingRatio` 1, velocity
/// 0.6): a spring given a duration is made to settle inside it, so it covered
/// 90 % of its travel in about 0.13 s on the owner's 120 fps film and spent
/// the rest creeping. The closes ran a cubic fitted to an older spring's
/// rise, `(0.25, 0.35)/(0.05, 1)`, whose travel arrived at 0.214 s of 0.42 s
/// — truncated there, still moving — then held. Both read as a burst and a
/// dead stop (the owner, 2026-12-17: "very abrupt").
///
/// ⚠️ THE OWNER'S MEASURE (2026-12-18, validated on the iPhone with
/// `-hero-duration 0.3 -hero-curve 0.2 0.5 0.2 1`): Instagram's hero, filmed,
/// opens in about 0.3 s and closes in about 0.25 s, with a quick start. It
/// replaced #3005's first values, half a second on a soft ease out of the
/// mark (`(0.3, 0)/(0.15, 1)`, 90 % of the travel at 0.30 s). An open leaves
/// its mark at once — a tenth of the travel in about 11 ms, half in 53 ms —
/// then eases into place over its second half: 90 % at about 0.15 s, and the
/// leg runs to its end instead of stopping dead on a truncated curve. It never
/// goes past 1 (all its control values are in 0…1), so nothing overshoots its
/// target (#2646, #2934).
///
/// ⚠️ A CLOSE ENDS WHERE AN OPEN LOOKS ENDED (#3130, the owner's device,
/// 2026-12-23: the close is "very slow, no longer snappy"). Filmed at 60 fps,
/// the open reads as arrived 0.22 s after the tap — its last 0.08 s move
/// under a few points — while a close onto a map face took 0.37 s: that
/// landing alone was stretched 1.5 times for its bounce (#3006), and the last
/// 0.15 s showed a card almost at rest. So every close, bounce included,
/// takes 0.22 s from the release to rest: the map face, the grid, the
/// profile and the row, by the chevron or by the hand. A close has no duration of its own anywhere else.
///
/// ⚠️ A CUBIC, NOT A SPRING, on purpose: a landing's keyframes (the travel
/// and the optional bounce, `ZoomLandingBounce`) are timed by the enclosing
/// animation's curve only when it is a cubic — nested in a spring animator
/// they run on a clock of UIKit's own (`dev/engineering/PLATFORM_TRAPS.md`).
/// So the spring's one virtue a cubic lacks, starting from the hand's
/// velocity, is given to the cubic: `seededCurve(initialVelocity:)` tilts its
/// first control point so the curve leaves at the hand's speed.
///
/// DEBUG, to tune on the device (launch arguments):
/// `-hero-duration <seconds>`, `-hero-close-duration <seconds>` and
/// `-hero-curve <x1> <y1> <x2> <y2>`.
enum HeroTiming {
    /// Which way a leg goes.
    enum Leg {
        /// Onto the page: the present, a caught present let go, and a grab
        /// abandoned, whose card goes back to the page.
        case open
        /// Onto the source: the chevron's close and a released grab's landing.
        case close

        var duration: TimeInterval { self == .open ? HeroTiming.duration : HeroTiming.closeDuration }
    }

    /// The duration of a leg onto the page: Instagram's open, about 0.3 s. It
    /// looks arrived at a flight's pace (`MotionPace`, 0.22 s): what is left of
    /// `standardCurve` then moves under a few points.
    static let standardDuration: TimeInterval = 0.3
    /// The duration of a leg onto its source, any bounce included (#3130):
    /// a flight's pace (`MotionPace`, #3140).
    static let standardCloseDuration: TimeInterval = MotionPace.duration(of: .flight, .leaving)
    /// The curve of a leg from rest, as cubic control points: a quick start
    /// off the mark and a long ease into place.
    static let standardCurve = (CGPoint(x: 0.2, y: 0.5), CGPoint(x: 0.2, y: 1))

    /// `standardDuration`, or `-hero-duration` in DEBUG.
    static let duration: TimeInterval = {
        #if DEBUG
        if let trial = LaunchArgument.heroDuration.doubleValue(), trial > 0.05, trial < 5 { return trial }
        #endif
        return standardDuration
    }()

    /// `standardCloseDuration`, or `-hero-close-duration` in DEBUG.
    static let closeDuration: TimeInterval = {
        #if DEBUG
        if let trial = LaunchArgument.heroCloseDuration.doubleValue(), trial > 0.05, trial < 5 { return trial }
        #endif
        return standardCloseDuration
    }()

    /// `standardCurve`, or `-hero-curve` in DEBUG (a curve whose values leave
    /// 0…1 is refused: it would pass its target).
    static let curve: (CGPoint, CGPoint) = {
        #if DEBUG
        if let trial = trialCurve(LaunchArgument.heroCurve) { return trial }
        #endif
        return standardCurve
    }()

    /// The curve of a leg that leaves with `initialVelocity` — UIKit's spring
    /// unit, distances to the target per second
    /// (`ZoomTransitionGeometry.springVelocity`): the first control point is
    /// moved until the curve's departure slope is the hand's
    /// (`initialVelocity × duration`, in progress per unit of time). Zero is
    /// `base` itself, from rest; a hand slower than the curve's own departure
    /// leaves it as it is.
    ///
    /// Never past the end: the control point stays at or under 1, so every
    /// value of the curve does. A hand moving AWAY (a negative seed: the free
    /// channel's fling, a caught flight reversed) carries on for a beat and is
    /// reeled back — the curve dips under its start — as the spring did.
    static func seededCurve(
        initialVelocity: CGFloat,
        base: (CGPoint, CGPoint) = HeroTiming.curve,
        duration: TimeInterval
    ) -> (CGPoint, CGPoint) {
        let (first, second) = base
        let slope = initialVelocity * CGFloat(duration)
        guard slope != 0, first.x > 0 else { return base }
        let departure = slope > 0 ? max(first.y / first.x, slope) : slope
        return (CGPoint(x: first.x, y: min(max(first.x * departure, -1), 1)), second)
    }

    /// The timing parameters of a leg, from rest or seeded with a hand's
    /// velocity: what every hero animator is built on, over the leg's
    /// duration — the same hand tilts a shorter leg less.
    @MainActor
    static func timing(_ leg: Leg, initialVelocity: CGFloat = 0) -> UICubicTimingParameters {
        let (first, second) = seededCurve(initialVelocity: initialVelocity, duration: leg.duration)
        return UICubicTimingParameters(controlPoint1: first, controlPoint2: second)
    }

    /// The property animator of a leg, over its duration.
    @MainActor
    static func animator(_ leg: Leg, initialVelocity: CGFloat = 0) -> UIViewPropertyAnimator {
        UIViewPropertyAnimator(
            duration: leg.duration, timingParameters: timing(leg, initialVelocity: initialVelocity)
        )
    }

    /// `curve` at `time` (0…1 of the duration): the progress the animation
    /// is at. What the timing parameters draw, for the tests and the notes.
    static func progress(atTime time: CGFloat, curve: (CGPoint, CGPoint) = HeroTiming.curve) -> CGFloat {
        let (first, second) = curve
        func point(_ share: CGFloat, _ near: CGFloat, _ far: CGFloat) -> CGFloat {
            let rest = 1 - share
            return 3 * rest * rest * share * near + 3 * rest * share * share * far + share * share * share
        }
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<48 {
            let mid = (low + high) / 2
            if point(mid, first.x, second.x) < min(max(time, 0), 1) { low = mid } else { high = mid }
        }
        return point((low + high) / 2, first.y, second.y)
    }

    /// When (0…1 of the duration) `curve` reaches `progress`: the inverse of
    /// `progress(atTime:curve:)`, for a curve that only rises (a leg's from
    /// rest). What a caught flight's continuation is timed from
    /// (`ZoomFlightInterruptor.continuationSpeed`).
    static func time(atProgress progress: CGFloat, curve: (CGPoint, CGPoint) = HeroTiming.curve) -> CGFloat {
        var low: CGFloat = 0, high: CGFloat = 1
        for _ in 0..<32 {
            let mid = (low + high) / 2
            if Self.progress(atTime: mid, curve: curve) < progress { low = mid } else { high = mid }
        }
        return (low + high) / 2
    }

    /// Four numbers after `argument`, each in 0…1, or nil.
    static func trialCurve(
        _ argument: LaunchArgument, in arguments: [String] = ProcessInfo.processInfo.arguments
    ) -> (CGPoint, CGPoint)? {
        let values = (1...4).compactMap { argument.value(at: $0, in: arguments).flatMap(Double.init) }
        guard values.count == 4, values.allSatisfy({ (0...1).contains($0) }) else { return nil }
        return (CGPoint(x: values[0], y: values[1]), CGPoint(x: values[2], y: values[3]))
    }
}
