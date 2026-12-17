import CoreGraphics
import Foundation

// The swipe scrubs the step (#2931, the owner 2026-12-14): while the finger
// slides, the target grows with it, in place, through a spring, up to the
// reach (#2982: nothing else moves, `aimGrowthCap`); released short of it
// (projected with its speed, as iOS decides), it rewinds on its own. Direct manipulation, as iOS's
// interactive transitions: the faces themselves show the gesture. Pure: the
// navigator and the faces read it.

/// Every number of the scrub, in one place.
enum MapStepScrub {
    /// The slide from which a target is aimed and scrubbed, in points: under
    /// it the finger's way is still noise (the owner, 2026-12-14: at 6 pt the
    /// growing face hopped between neighbours).
    static let start: CGFloat = 18
    /// The slide that takes the step all the way, in points: about a quarter
    /// of the screen's width, room to feel it (40 pt, the step's own
    /// threshold, read as raw and too short on device).
    static let reach: CGFloat = 120
    /// Past the reach the target keeps growing a little, against a rubber
    /// band, up to this much more of its change: the step is armed.
    static let overshoot = 0.08
    /// How far ahead a release is projected with its speed, in seconds (a
    /// fast-decelerating scroll's), to decide the step as iOS does.
    static let projection = 0.2
    /// The faces follow the finger through a critically damped spring of
    /// this response, in seconds: the pan's raw values never reach a face.
    static let followResponse = 0.16
    /// ⚠️ A FACE JOINING FAR BEHIND THE FINGER CATCHES UP, IT NEVER POPS
    /// (#2948, the owner's recording 2026-12-15: "when I change direction the
    /// target jumps to the swipe's size at once"). The finger's follow is
    /// built for a finger that moves on, a little each frame; a face the aim
    /// turns to mid-slide starts at its own size with the whole slide ahead
    /// of it, and on that follow it got 90 % there in 0.1 s. Past `catchUpGap`
    /// it follows on the faces' own scale spring's response, critically
    /// damped — a few points a frame — until within `caughtUp` of the finger,
    /// then on the finger's follow, its speed kept.
    static let catchUpResponse = MapFaceSpringConfig.default.response
    /// The gap to the finger past which a joining face catches up.
    static let catchUpGap = 0.1
    /// Within this of the finger, a catching-up face follows it again.
    static let caughtUp = 0.02
    /// The rewind of a release short of the step, and of a face the aim
    /// left: fixed, whatever the finger's speed (the owner's spec).
    static let rewindDuration = 0.25
    /// The margin before the aim switches to another face, in degrees: no
    /// flicker between two faces.
    static let hysteresis = 18.0
    /// A crossing of the reach arms the step once; it re-arms below this
    /// much of it, silently.
    static let rearmBelow = 0.85
    /// ⚠️ NOTHING MOVES WHILE THE FINGER AIMS (#2982, the owner 2026-12-16:
    /// faces moving under the finger made chaining targets impossible). The
    /// target grows in place over its neighbours, up to this many times its
    /// own size and never past its heard size. Device r13 asked for the heard
    /// size (no cap); since r24 the aim's cue carries the signal — the halo
    /// bridge (r26) and the pre-halo (`MapAimCueTuning`) — so the growth is
    /// discreet (the owner's design, 2026-12-16). None under Reduce Motion:
    /// the cue fades in instead. The others re-arrange round it at the
    /// commit, where it stands.
    static let aimGrowthCap = 1.2
    /// The off-screen target's edge thumbnail, smallest to largest (points).
    static let edgeThumbSides: ClosedRange<CGFloat> = 20...24

    /// How far along the step a slide of `distance` is, 0…1: 0 at `start`,
    /// 1 at `reach`.
    static func progress(distance: CGFloat) -> Double {
        let span = reach - start
        guard span > 0 else { return 1 }
        return Double(min(max((distance - start) / span, 0), 1))
    }

    /// What the faces follow: `progress`, then, past the reach, a little
    /// more against a rubber band (`overshoot` at most).
    static func shownProgress(distance: CGFloat) -> Double {
        let raw = progress(distance: distance)
        let beyond = Double(max(distance - reach, 0) / reach)
        guard beyond > 0 else { return raw }
        return 1 + overshoot * (1 - 1 / (1 + beyond * 2))
    }

    /// Whether a release at `distance` and `speed` takes the step: the
    /// reach crossed, or the slide projected with its speed past it.
    static func commits(distance: CGFloat, speed: CGFloat) -> Bool {
        Double(distance) + Double(speed) * projection >= Double(reach)
    }

    /// How far a release now is from taking the step, 0…1 (#2982, r24): the
    /// slide projected with its speed, 0 at `start`, 1 exactly when a
    /// release would step (`commits`) — never 1 below it, so the light
    /// impact and the pre-halo's full light (r28) and the step are one rule
    /// (`MapScrubArming`).
    static func commitProgress(distance: CGFloat, speed: CGFloat) -> Double {
        if commits(distance: distance, speed: speed) { return 1 }
        let projected = Double(distance) + Double(speed) * projection
        let span = Double(reach - start)
        guard span > 0 else { return 0 }
        return min(max((projected - Double(start)) / span, 0), Double(1).nextDown)
    }

    /// One frame of the critically damped follow: `value` and its
    /// `velocity` toward `goal` over `dt` seconds, on the finger's
    /// `response` (`followResponse`) or a joining face's (`catchUpResponse`).
    static func follow(
        value: Double, velocity: Double, goal: Double, dt: Double, response: Double = followResponse
    ) -> (Double, Double) {
        let omega = 2 * .pi / max(response, 0.01)
        var value = value
        var velocity = velocity
        var left = min(max(dt, 0), 0.1)
        while left > 0 {
            let step = min(left, 1.0 / 240)
            let acceleration = -omega * omega * (value - goal) - 2 * omega * velocity
            velocity += acceleration * step
            value += velocity * step
            left -= step
        }
        return (value, velocity)
    }

    /// A size from `base` toward `final` by `progress`.
    static func size(from base: Double, toward final: Double, progress: Double) -> Double {
        let progress = min(max(progress, 0), 1)
        return base + (final - base) * progress
    }

    /// The target's size: from its own toward the heard size by
    /// `progress`; it only ever grows.
    static func grown(own: Double, heard: Double, progress: Double) -> Double {
        let progress = min(max(progress, 0), 1 + overshoot)
        return own + (max(own, heard) - own) * progress
    }

    /// The heard face's size: from the heard size toward its rank's by
    /// `progress`; it only ever shrinks, never under its rank's size.
    static func shrunk(heard: Double, rank: Double, progress: Double) -> Double {
        size(from: heard, toward: min(heard, rank), progress: progress)
    }

    /// A rewind from `from` back to `base`, `elapsed` seconds in: an ease
    /// in and out over `rewindDuration`. Nil once it is over.
    static func rewound(from: Double, to base: Double, elapsed: Double) -> Double? {
        let fraction = elapsed / rewindDuration
        guard fraction < 1 else { return nil }
        let clamped = max(fraction, 0)
        let eased = clamped * clamped * (3 - 2 * clamped)
        return from + (base - from) * eased
    }

    /// The off-screen target's thumbnail side: growing with `progress`.
    static func edgeThumbSide(progress: Double) -> CGFloat {
        let sides = edgeThumbSides
        return sides.lowerBound + (sides.upperBound - sides.lowerBound) * CGFloat(min(max(progress, 0), 1))
    }

    /// The angle between two ways, in degrees, 0…180.
    static func angle(_ lhs: CGVector, _ rhs: CGVector) -> Double {
        let lengths = Double(hypot(lhs.dx, lhs.dy) * hypot(rhs.dx, rhs.dy))
        guard lengths > 0 else { return 0 }
        let cosine = Double(lhs.dx * rhs.dx + lhs.dy * rhs.dy) / lengths
        return acos(max(-1, min(1, cosine))) * 180 / .pi
    }
}

/// The reach's tick (#2931): one when the slide crosses it, none when it
/// crosses back under; armed again below `MapStepScrub.rearmBelow`.
struct MapScrubArming: Equatable {
    private(set) var isArmed = true

    /// The slide's progress now; true when it crosses the reach.
    mutating func update(_ progress: Double) -> Bool {
        if progress >= 1, isArmed {
            isArmed = false
            return true
        }
        if progress < MapStepScrub.rearmBelow { isArmed = true }
        return false
    }
}

/// The aim's hysteresis (#2931): the face the swipe grows stays until the
/// finger's way has turned `MapStepScrub.hysteresis` degrees from where that
/// face last won — no flicker between two faces near the boundary. Nothing
/// moves while the finger aims (#2982, the owner 2026-12-16): the aim reads
/// the faces as they stood when it began, so only the finger switches it.
struct MapAimLatch: Equatable {
    /// The face aimed at now.
    private(set) var id: String?
    /// The finger's way the last time `id` was the best.
    private var won: CGVector?

    /// The best face for the way `direction` is `best`; `latchedHolds`
    /// whether the face aimed at until now is still within reach of the way.
    /// Returns the face aimed at.
    mutating func update(
        best: String?, direction: CGVector, latchedHolds: Bool, margin: Double = MapStepScrub.hysteresis
    ) -> String? {
        if best == id || id == nil || !latchedHolds {
            id = best
            won = direction
            return id
        }
        if let won, MapStepScrub.angle(direction, won) < margin { return id }
        id = best
        won = direction
        return id
    }

    /// Nothing aimed.
    mutating func reset() {
        self = MapAimLatch()
    }
}

/// What the swipe scrubs now (#2931): the face it grows (on the screen or
/// off it), how far along the step, from the heard face at `origin`.
struct MapSnappedScrub: Equatable {
    let target: MapSnappedPick.Candidate
    let onScreen: Bool
    let progress: Double
    let origin: CGPoint
    /// Whether a release now steps (#2982, r28: `MapStepScrub
    /// .commitProgress` at 1): the target's pre-halo comes up to full.
    var armed = false
}
