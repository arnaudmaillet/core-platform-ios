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

    /// The ticks' fade, in and out: all at once, at their own length (the owner
    /// on the device, 2027-01-01).
    static let tickFade: TimeInterval = 0.2

    /// The label's scale when it starts to come in, and when it has left.
    static let appearScale: CGFloat = 0.9
    static let disappearScale: CGFloat = 0.92
    /// The time constant that eases it from the one to the other.
    static let scaleSmoothing: TimeInterval = 0.06
    /// A name change, in place: the old one leaves over this long…
    static let nameOutDuration: TimeInterval = 0.06
    /// …and only then does the new one come, over this long (#3266).
    static let nameInDuration: TimeInterval = 0.12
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

/// The ticks' presence, one for them all (#3264): a plain fade, eased both
/// ways. ⚠️ Turned round halfway (a re-grab while the ruler leaves), it goes on
/// from where it is, never from 0. Pure, for tests.
struct MapEdgeZoomFade: Equatable {
    private(set) var progress: Double = 0
    private(set) var target: Double = 0

    /// Its opacity, 0…1.
    var value: Double { progress * progress * (3 - 2 * progress) }
    var isSettled: Bool { progress == target }

    /// Heads for `target` (1 in, 0 out).
    mutating func head(to target: Double) { self.target = target }

    mutating func step(_ dt: TimeInterval) {
        let move = max(dt, 0) / MapEdgeZoomMotion.tickFade
        progress = target > progress ? min(progress + move, target) : max(progress - move, target)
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

/// The label's name change (#3266): the old name leaves, then the new one
/// comes, IN PLACE — same position, same baseline, no slide, and never two
/// names to read at once.
///
/// Levels crossed while a name leaves do not queue: only the last one comes.
/// Turned round halfway, the name leaving comes back from its opacity on
/// screen. Pure, for tests.
struct MapEdgeZoomNameSwap: Equatable {
    /// One name as drawn: its words and its opacity.
    struct Line: Equatable {
        var text: String
        var alpha: CGFloat
    }

    /// The name coming in (or in): clear until the old one has left.
    private(set) var incoming: Line
    /// The name leaving.
    private(set) var outgoing: Line?

    init(text: String) {
        incoming = Line(text: text, alpha: 1)
    }

    var isSettled: Bool { outgoing == nil && incoming.alpha >= 1 }

    /// The level is now `text`.
    mutating func change(to text: String) {
        guard text != incoming.text else { return }
        if let leaving = outgoing {
            // The name waiting was never seen: it gives its place.
            incoming = text == leaving.text ? leaving : Line(text: text, alpha: 0)
            if text == leaving.text { outgoing = nil }
        } else {
            outgoing = incoming
            incoming = Line(text: text, alpha: 0)
        }
    }

    /// The change `dt` seconds on.
    mutating func advance(_ dt: TimeInterval) {
        var left = max(dt, 0)
        if let leaving = outgoing {
            let needed = TimeInterval(leaving.alpha) * MapEdgeZoomMotion.nameOutDuration
            guard left >= needed else {
                outgoing?.alpha -= CGFloat(left / MapEdgeZoomMotion.nameOutDuration)
                return
            }
            left -= needed
            outgoing = nil
        }
        incoming.alpha = min(1, incoming.alpha + CGFloat(left / MapEdgeZoomMotion.nameInDuration))
    }
}
