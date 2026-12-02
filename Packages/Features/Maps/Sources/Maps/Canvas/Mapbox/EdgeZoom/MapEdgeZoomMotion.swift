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
    /// The tape and the label come in on a spring this responsive (the tape
    /// opening from the thumb to its window, the label growing and fading
    /// in) — about 0.2 s, eased out.
    static let appearResponse: TimeInterval = 0.2
    /// …and leave on one this responsive (the tape closing toward the thumb
    /// while it fades, the label shrinking and fading).
    static let disappearResponse: TimeInterval = 0.25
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

    /// The crossfade `dt` seconds on, eased out.
    mutating func advance(_ dt: TimeInterval) {
        let step = duration > 0 ? dt / duration : 1
        arriving.progress = min(1, arriving.progress + step)
        for index in leaving.indices { leaving[index].progress = min(1, leaving[index].progress + step) }
        leaving.removeAll { $0.progress >= 1 }
    }
}
#endif
