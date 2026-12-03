#if DEBUG
import CoreGraphics
import Foundation

/// How the edge zoom's tape and label move (#2668; the owner on the device,
/// 2026-12-02: fast moves felt "brut, pas très organique"). EVERY DURATION
/// AND SPRING IS HERE, for the owner to tune. The zoom and the haptics stay
/// exact: only what is drawn is smoothed.
///
/// Everything runs on one display link in the ruler view, frame by frame,
/// from the values on screen — so any change of mind (a re-grab while the
/// tape leaves, a second name change while the first plays) carries on from
/// where things are, never from zero.
enum MapEdgeZoomMotion {
    /// The label follows the thumb on a critically damped spring this
    /// responsive (seconds): a fast move's jitter is smoothed away.
    static let labelFollowResponse: TimeInterval = 0.12
    /// The bubble's width follows the name's on a spring this responsive.
    static let widthResponse: TimeInterval = 0.2
    /// The label comes in on a spring this responsive (growing and fading
    /// in) — about 0.2 s, eased out.
    static let appearResponse: TimeInterval = 0.2
    /// …and leaves on one this responsive (shrinking and fading).
    static let disappearResponse: TimeInterval = 0.25

    // MARK: The ticks, one by one (the owner on the device, part 2: the wave
    // was right but "brut, robotique" — springs, a bounce, uneven delays)

    /// Coming in, each tick's length rides an underdamped spring: this
    /// damping ratio overshoots by ~9.5 % (to ~1.095 × its length), then
    /// settles with no visible second swing (the undershoot is under 1 %).
    /// 0.65 would peak at 1.068.
    static let tickSpringDamping = 0.6
    /// …this responsive (seconds: one undamped period).
    static let tickSpringResponse: TimeInterval = 0.22
    /// Coming in, a tick's length is flicked out past its resting length to
    /// this share of the resting tick (6 → ~9 pt), then springs back with one
    /// soft bounce (the owner: a 6 pt tick growing from 0 read as no wave). The
    /// flick is a starting speed (`tickAppearKick`), so the damping stays.
    static let tickAppearOvershoot = 1.5
    /// …and its width swells by up to this share at that peak.
    static let tickRevealWidthBump = 0.25
    /// The starting speed that peaks a damped spring from −1 at
    /// `tickAppearOvershoot`, in units of its angular frequency (κ ≈ 1.89
    /// for 1.5 at damping 0.6): dimensionless, so one value for every
    /// tick's (jittered) response.
    static let tickAppearKick = kick(peak: tickAppearOvershoot - 1, damping: tickSpringDamping)

    /// The dimensionless starting speed κ for which x″ + 2ζx′ + x = 0 from
    /// x = −1, x′ = κ peaks at `peak` (bisection over one period). Pure, for
    /// tests.
    static func kick(peak: Double, damping: Double) -> Double {
        let zeta = min(max(damping, 0.01), 0.999)
        let omegaD = (1 - zeta * zeta).squareRoot()
        func highest(_ kappa: Double) -> Double {
            let slope = (kappa - zeta) / omegaD
            var best = -1.0
            for sample in 1...600 {
                let time = Double(sample) / 600 * 2 * Double.pi / omegaD
                best = max(best, exp(-zeta * time) * (-cos(omegaD * time) + slope * sin(omegaD * time)))
            }
            return best
        }
        var low = 0.0
        var high = 20.0
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if highest(middle) < peak { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }

    /// A tick's opacity fades in over this long from its turn, eased out…
    static let tickFadeIn: TimeInterval = 0.12
    /// …and its length starts this much later: the ink leads the stroke.
    static let tickLengthLead: TimeInterval = 0.02
    /// The wave's span coming in: the window's ends start this long after
    /// the thumb's tick.
    static let tickAppearSpan: TimeInterval = 0.2
    /// …and leaving (the ends first, the thumb's tick this long after).
    static let tickDisappearSpan: TimeInterval = 0.16
    /// The wave accelerates: the tick `i` steps into the wave waits
    /// span · (i / steps)^exponent — the first steps are the longest.
    static let tickStaggerExponent = 0.75
    /// Each tick's delay and spring response vary by up to this share, the
    /// same every time for the same tick (`jitter`): a wave, not a metronome.
    static let tickJitter = 0.12
    /// Leaving, a tick first stretches to this share of its length…
    static let tickAnticipation = 1.03
    /// …over this long, eased out…
    static let tickAnticipationDuration: TimeInterval = 0.06
    /// …then shrinks to 0 and fades over this long, eased in: crisp, no
    /// bounce.
    static let tickShrinkDuration: TimeInterval = 0.15
    /// Coming in, the ticks unroll from the thumb out (centre first).
    static let appearOrder = MapEdgeZoomRevealOrder.centreOut
    /// Leaving, the inverse (the owner on the device, 2026-12-02): the ends
    /// first, the thumb's tick last — the rail folds back into the finger.
    /// `.centreOut` for the same wave both ways.
    static let disappearOrder = MapEdgeZoomRevealOrder.outsideIn

    /// The wait before the tick `step` tick steps from the thumb moves, in
    /// `order`, over a wave of `span` across `steps` steps either side —
    /// before its jitter. Concave: the wave starts calmly and speeds out.
    /// Pure, for tests.
    static func tickDelay(
        step: Int, order: MapEdgeZoomRevealOrder, span: TimeInterval = tickAppearSpan, steps: Int = windowSteps
    ) -> TimeInterval {
        guard steps > 0 else { return 0 }
        let clamped = min(max(step, 0), steps)
        let rank = order == .centreOut ? clamped : steps - clamped
        return span * pow(Double(rank) / Double(steps), tickStaggerExponent)
    }

    /// A tick's stable variation in -1…1, from its half-level `key` and a
    /// `salt` (0 its delay, 1 its response): a hash, so the same tick varies
    /// the same way every time and never flickers. Pure, for tests.
    static func jitter(key: Int, salt: UInt64) -> Double {
        var mixed = UInt64(bitPattern: Int64(key)) &* 0x9E37_79B9_7F4A_7C15 &+ salt &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 30)) &* 0xBF58_476D_1CE4_E5B9
        mixed = (mixed ^ (mixed >> 27)) &* 0x94D0_49BB_1331_11EB
        mixed ^= mixed >> 31
        return Double(mixed >> 11) / Double(1 << 53) * 2 - 1
    }

    /// The window's tick steps either side of the thumb (120 pt / 20 pt).
    static let windowSteps = 6
    /// The label's scale when it starts to come in, and when it has left.
    static let appearScale: CGFloat = 0.9
    static let disappearScale: CGFloat = 0.92
    /// A name change: the old and the new crossfade in place over this long.
    static let nameSwapDuration: TimeInterval = 0.18
    /// Each tick's length, thickness and ink ease toward the magnifier's
    /// target with this time constant (exponential smoothing).
    static let tickSmoothing: TimeInterval = 0.06
    /// The tape fades this long after the zoom has settled.
    static let hideDelay: TimeInterval = 0.6
    /// The longest frame the animation steps by (a hitch never jumps).
    static let maximumStep: TimeInterval = 1.0 / 30

    /// `current` eased toward `target` over `dt` with time constant
    /// `constant`.
    static func smoothed(
        _ current: CGFloat, toward target: CGFloat, dt: TimeInterval, constant: TimeInterval
    ) -> CGFloat {
        guard constant > 0 else { return target }
        let keep = CGFloat(exp(-max(dt, 0) / constant))
        return target + (current - target) * keep
    }
}

/// The order the ticks come and go in, by their distance from the thumb.
enum MapEdgeZoomRevealOrder: Equatable, Sendable {
    /// Nearest the thumb first.
    case centreOut
    /// Outermost first, the thumb's last.
    case outsideIn
}

/// One tick's presence (#2668, part 2): its length (a share of its drawn
/// length, the magnifier's included) and its opacity.
///
/// - **Coming in:** fully transparent until its turn; then the opacity fades
///   in (eased out over `tickFadeIn`) and, `tickLengthLead` later, the length
///   is flicked out on an underdamped spring — past its rest to
///   `tickAppearOvershoot`, one soft bounce, then still.
/// - **Leaving:** after its turn, a tick standing whole stretches a little
///   (`tickAnticipation`), then shrinks to 0 and fades, eased in — no bounce.
/// - ⚠️ A TICK ALREADY MOVING TURNS ROUND AT ONCE from its own length,
///   velocity and opacity (a re-grab while the rail leaves): the spring takes
///   the velocity the shrink had; nothing waits again or restarts from 0.
/// - **Reduce Motion** (`still`): the opacity fades, the length stays whole.
///
/// Pure, for tests.
struct MapEdgeZoomTickReveal: Equatable {
    private enum Phase: Equatable {
        case resting
        case appearing
        case leaving
    }

    private(set) var length: Double
    private(set) var velocity: Double = 0
    private(set) var opacity: Double
    private(set) var target: Double
    /// The time left before it moves.
    private(set) var wait: TimeInterval = 0
    /// Its spring's response (jittered per tick).
    let response: TimeInterval
    private var phase = Phase.resting
    private var elapsed: TimeInterval = 0
    private var lengthFrom: Double
    private var opacityFrom: Double
    private var lead: TimeInterval = 0
    private var stretches = false
    private var still = false
    /// The flick out still to give, when the spring starts (from rest only).
    private var kicks = false

    init(value: Double, response: TimeInterval = MapEdgeZoomMotion.tickSpringResponse) {
        let clamped = min(max(value, 0), 1)
        length = clamped
        opacity = clamped
        target = clamped
        lengthFrom = clamped
        opacityFrom = clamped
        self.response = response
    }

    /// Its presence as the eye reads it: its opacity.
    var value: Double { opacity }
    /// Whether a length past 1 stretches the whole tick (leaving's
    /// anticipation) rather than its resting part (coming in's flick).
    var stretchesWholeTick: Bool { phase == .leaving }
    var isSettled: Bool { phase == .resting && wait <= 0 }

    /// Heads for `target` (1 in, 0 out): after `delay` from rest, at once
    /// when moving. `still`: Reduce Motion.
    mutating func head(to target: Double, after delay: TimeInterval, still: Bool = false) {
        guard target != self.target else { return }
        let atRest = isSettled
        self.target = target
        self.still = still
        wait = atRest ? max(delay, 0) : 0
        elapsed = 0
        lengthFrom = length
        opacityFrom = opacity
        phase = target > 0.5 ? .appearing : .leaving
        lead = atRest && !still ? MapEdgeZoomMotion.tickLengthLead : 0
        stretches = phase == .leaving && atRest && !still && length >= 0.98
        kicks = phase == .appearing && atRest && !still && length <= 0.02
        if still { velocity = 0 }
    }

    mutating func step(_ dt: TimeInterval) {
        guard phase != .resting else { return }
        var left = max(dt, 0)
        if wait > 0 {
            let spent = min(wait, left)
            wait -= spent
            left -= spent
        }
        guard left > 0 else { return }
        let before = elapsed
        elapsed += left
        if phase == .appearing {
            stepIn(springTime: max(0, elapsed - lead) - max(0, before - lead))
        } else {
            stepOut(dt: left)
        }
    }

    private mutating func stepIn(springTime: TimeInterval) {
        let fade = MapEdgeZoomMotion.tickFadeIn * max(1 - opacityFrom, 0.05)
        let unit = min(1, elapsed / fade)
        opacity = opacityFrom + (1 - opacityFrom) * (1 - pow(1 - unit, 3))
        if still {
            length = 1
        } else {
            if kicks, springTime > 0, response > 0 {
                velocity = MapEdgeZoomMotion.tickAppearKick * 2 * Double.pi / response
                kicks = false
            }
            let next = Self.spring(
                offset: length - 1, velocity: velocity, dt: springTime, response: response,
                damping: MapEdgeZoomMotion.tickSpringDamping
            )
            length = 1 + next.offset
            velocity = next.velocity
        }
        let springSettled = still || (abs(length - 1) < 1e-3 && abs(velocity) < 1e-2)
        if unit >= 1, springSettled {
            length = 1
            opacity = 1
            velocity = 0
            phase = .resting
        }
    }

    private mutating func stepOut(dt: TimeInterval) {
        let previous = length
        let anticipation = stretches ? MapEdgeZoomMotion.tickAnticipationDuration : 0
        let peak = stretches ? lengthFrom * MapEdgeZoomMotion.tickAnticipation : lengthFrom
        if elapsed < anticipation {
            let unit = elapsed / anticipation
            length = lengthFrom + (peak - lengthFrom) * (1 - pow(1 - unit, 3))
        } else {
            let shrink = MapEdgeZoomMotion.tickShrinkDuration * max(lengthFrom, opacityFrom, 0.3)
            let unit = min(1, (elapsed - anticipation) / shrink)
            let eased = unit * unit * unit
            length = still ? 1 : peak * (1 - eased)
            opacity = opacityFrom * (1 - eased)
            if unit >= 1 {
                length = 0
                opacity = 0
                velocity = 0
                phase = .resting
                return
            }
        }
        if still { length = 1 }
        velocity = dt > 0 ? (length - previous) / dt : 0
    }

    /// A damped spring's offset and velocity `dt` on (closed form, so a long
    /// frame cannot make it ring): underdamped for `damping` < 1.
    static func spring(
        offset: Double, velocity: Double, dt: TimeInterval, response: TimeInterval, damping: Double
    ) -> (offset: Double, velocity: Double) {
        guard dt > 0, response > 0 else { return (offset, velocity) }
        let omega = 2 * Double.pi / response
        let zeta = min(max(damping, 0.01), 0.999)
        let decay = zeta * omega
        let omegaD = omega * (1 - zeta * zeta).squareRoot()
        let cosine = cos(omegaD * dt)
        let sine = sin(omegaD * dt)
        let envelope = exp(-decay * dt)
        let slope = (velocity + decay * offset) / omegaD
        let next = envelope * (offset * cosine + slope * sine)
        let speed = envelope * ((slope * omegaD - decay * offset) * cosine - (offset * omegaD + decay * slope) * sine)
        return (next, speed)
    }
}

/// A critically damped spring on one value (#2668): no overshoot, continuous
/// in value and speed — a new target, even mid-way, carries on from where
/// the value is and how fast it moves. Stepped exactly (the closed form),
/// so a long frame cannot make it ring. Pure, for tests.
struct MapEdgeZoomSpring: Equatable {
    var value: Double
    var velocity: Double = 0
    var target: Double
    /// About how long it takes to get there, seconds.
    var response: TimeInterval

    init(value: Double, target: Double? = nil, response: TimeInterval) {
        self.value = value
        self.target = target ?? value
        self.response = response
    }

    /// Close enough to the target, and slow enough, to stop.
    var isSettled: Bool { abs(value - target) < 1e-3 && abs(velocity) < 1e-2 }

    /// There at once.
    mutating func snap(to target: Double) {
        self.target = target
        value = target
        velocity = 0
    }

    mutating func step(_ dt: TimeInterval) {
        guard dt > 0 else { return }
        guard response > 0 else { return snap(to: target) }
        let omega = 2 * Double.pi / response
        let offset = value - target
        let decay = exp(-omega * dt)
        let slope = velocity + omega * offset
        value = target + (offset + slope * dt) * decay
        velocity = (velocity - omega * slope * dt) * decay
        if isSettled {
            value = target
            velocity = 0
        }
    }
}

/// The label's name change (#2668): the old name fades out while the new one
/// fades in, both IN PLACE — same position, same baseline, no slide (the
/// owner, 2026-12-02: the names superimpose). A change in the middle of
/// another chains: the name on its way in fades out from where its opacity
/// stood, and the names already leaving go on leaving, so nothing jumps.
/// Pure, for tests.
struct MapEdgeZoomNameSwap: Equatable {
    /// One name as drawn: its words and its opacity.
    struct Line: Equatable {
        var text: String
        var alpha: CGFloat
    }

    /// One name fading from `start` to `end`, `progress` 0…1 of the way.
    private struct Fade: Equatable {
        var text: String
        var start: CGFloat
        var end: CGFloat
        var progress: Double

        var line: Line {
            let eased = CGFloat(1 - pow(1 - progress, 3))
            return Line(text: text, alpha: start + (end - start) * eased)
        }
    }

    private var arriving: Fade
    private var leaving: [Fade] = []
    let duration: TimeInterval

    init(text: String, duration: TimeInterval = MapEdgeZoomMotion.nameSwapDuration) {
        arriving = Fade(text: text, start: 1, end: 1, progress: 1)
        self.duration = duration
    }

    /// The name coming in (or in).
    var incoming: Line { arriving.line }
    /// The names leaving, oldest first.
    var outgoing: [Line] { leaving.map(\.line) }
    var isSettled: Bool { leaving.isEmpty && arriving.progress >= 1 }

    /// The level is now `text`: the names crossfade.
    mutating func change(to text: String) {
        guard text != arriving.text else { return }
        let now = arriving.line
        leaving.append(Fade(text: now.text, start: now.alpha, end: 0, progress: 0))
        arriving = Fade(text: text, start: 0, end: 1, progress: 0)
    }

    /// The same level in other words (its angle changed, #2668): the name
    /// coming in takes them in place, with no crossfade.
    mutating func retitle(_ text: String) {
        arriving.text = text
    }

    /// The crossfade `dt` seconds on, eased out.
    mutating func advance(_ dt: TimeInterval) {
        let step = duration > 0 ? dt / duration : 1
        arriving.progress = min(1, arriving.progress + step)
        for index in leaving.indices { leaving[index].progress = min(1, leaving[index].progress + step) }
        leaving.removeAll { $0.progress >= 1 }
    }
}
#endif
