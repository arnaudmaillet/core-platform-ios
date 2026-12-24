import CoreGraphics
import Foundation

/// One analytic damped spring (#2628): its value is a closed form of the time
/// since its last retarget, so it is frame-rate independent and costs nothing
/// at rest — the same model as SwiftUI's `Spring(response:dampingRatio:)`.
struct MapFaceSpring: Equatable {
    private(set) var origin: Double
    private(set) var velocity: Double = 0
    private(set) var target: Double
    private(set) var start: Double = 0
    private(set) var omega: Double
    let zeta: Double
    /// Its own response's: what a retarget with none of its own springs at.
    private let baseOmega: Double

    init(response: Double, damping: Double, value: Double) {
        omega = Self.omega(response: response)
        baseOmega = omega
        zeta = max(damping, 0)
        origin = value
        target = value
    }

    /// The value and velocity at `time`.
    func evaluate(at time: Double) -> (value: Double, velocity: Double) {
        // At rest on its target: the closed form below gives exactly this,
        // without its exponential and trigonometry (#2648: a face carries a
        // corner spring, nearly always at rest).
        if origin == target && velocity == 0 { return (target, 0) }
        let elapsed = max(0, time - start)
        let distance = origin - target
        guard zeta < 1 else {
            // Critically damped (a cross-fade's shape).
            let slope = velocity + omega * distance
            let decay = exp(-omega * elapsed)
            return (
                target + (distance + slope * elapsed) * decay,
                (slope - omega * (distance + slope * elapsed)) * decay
            )
        }
        let damped = omega * (1 - zeta * zeta).squareRoot()
        let slope = (velocity + zeta * omega * distance) / damped
        let decay = exp(-zeta * omega * elapsed)
        let cosine = cos(damped * elapsed)
        let sine = sin(damped * elapsed)
        let value = target + decay * (distance * cosine + slope * sine)
        let speed = decay * ((slope * damped - zeta * omega * distance) * cosine
            - (distance * damped + zeta * omega * slope) * sine)
        return (value, speed)
    }

    /// Springs to `newTarget` from wherever it is at `time`, its velocity
    /// kept — at `response` when given (`MapFaceQuickSprings`), else at its
    /// own.
    mutating func retarget(_ newTarget: Double, at time: Double, response: Double? = nil) {
        let now = evaluate(at: time)
        origin = now.value
        velocity = now.velocity
        target = newTarget
        start = time
        omega = response.map { Self.omega(response: $0) } ?? baseOmega
    }

    private static func omega(response: Double) -> Double { 2 * .pi / max(response, 0.001) }

    /// Jumps to `value`, at rest.
    mutating func snap(to value: Double, at time: Double) {
        origin = value
        velocity = 0
        target = value
        start = time
    }

    /// The same motion, `delta` away.
    mutating func shift(by delta: Double) {
        origin += delta
        target += delta
    }

    /// The values it moves between since its last retarget: where it was
    /// then and its target, the lower first.
    var way: ClosedRange<Double> { min(origin, target)...max(origin, target) }

    /// Whether it has come to rest within `tolerance` of its target.
    func isSettled(at time: Double, tolerance: Double) -> Bool {
        let now = evaluate(at: time)
        return abs(now.value - target) < tolerance && abs(now.velocity) < tolerance * 10
    }
}

/// The springs' tunables: the owner's starting values (#2607).
struct MapFaceSpringConfig: Equatable {
    var response: Double = 0.4
    var damping: Double = 0.8
    var scaleDamping: Double = 0.9
    /// Opacity and the face ↔ dot cross-fade, critically damped.
    var fadeResponse: Double = 0.25

    static let `default` = MapFaceSpringConfig()
}

/// A moment in which every face retargeted springs at a response of its own
/// (free navigation's un-hearing, the owner 2026-12-17: the heard face
/// back to its plain size and place at once, not at the faces' 0.4 s). Its
/// opacity and dot-ness keep their fade. Past `until`, the springs' own.
struct MapFaceQuickSprings: Equatable {
    var response: Double
    var until: Double

    /// The response a retarget at `time` takes: nil, the springs' own.
    func response(at time: Double) -> Double? { time < until ? response : nil }
}

/// One identity's motion: its offset from its anchor (x, y, in points), its
/// scale, its opacity, its dot-ness, its corner (#2648: over its radius,
/// 1 the circle) and its aspect (#2785: width over height, 1 the square).
/// The anchor itself is never sprung: it is the camera's projection every
/// frame, which keeps the pack glued.
struct MapFaceMotion: Equatable {
    var x: MapFaceSpring
    var y: MapFaceSpring
    var scale: MapFaceSpring
    var opacity: MapFaceSpring
    var dot: MapFaceSpring
    /// A face turning from circle to square or back springs, as the scale
    /// does: it never jumps.
    var corner: MapFaceSpring
    /// Its width over its height (#2785): a top face takes its media's shape
    /// on the scale's spring, and gives it back the same way.
    var aspect: MapFaceSpring

    init(
        offset: CGVector, scale: Double, opacity: Double, dot: Double, corner: Double = 1, aspect: Double = 1,
        config: MapFaceSpringConfig
    ) {
        x = MapFaceSpring(response: config.response, damping: config.damping, value: Double(offset.dx))
        y = MapFaceSpring(response: config.response, damping: config.damping, value: Double(offset.dy))
        self.scale = MapFaceSpring(response: config.response, damping: config.scaleDamping, value: scale)
        self.opacity = MapFaceSpring(response: config.fadeResponse, damping: 1, value: opacity)
        self.dot = MapFaceSpring(response: config.fadeResponse, damping: 1, value: dot)
        self.corner = MapFaceSpring(response: config.response, damping: config.scaleDamping, value: corner)
        self.aspect = MapFaceSpring(response: config.response, damping: config.scaleDamping, value: aspect)
    }

    /// What it shows at `time`.
    struct Sample: Equatable {
        var dx: Double
        var dy: Double
        var scale: Double
        var opacity: Double
        var dot: Double
        /// The corner over the radius (#2648): 1 the circle.
        var corner: Double = 1
        /// The width over the height (#2785): 1 a square or a circle.
        var aspect: Double = 1

        /// The same sample with `corner`.
        func cornered(_ corner: Double) -> Sample {
            var copy = self
            copy.corner = corner
            return copy
        }

        /// The same sample with `aspect`.
        func aspected(_ aspect: Double) -> Sample {
            var copy = self
            copy.aspect = aspect
            return copy
        }
    }

    func sample(at time: Double) -> Sample {
        Sample(
            dx: x.evaluate(at: time).value, dy: y.evaluate(at: time).value,
            scale: max(0, scale.evaluate(at: time).value),
            opacity: min(1, max(0, opacity.evaluate(at: time).value)),
            dot: min(1, max(0, dot.evaluate(at: time).value)),
            corner: min(1, max(0, corner.evaluate(at: time).value)),
            aspect: Self.bounded(aspect.evaluate(at: time).value, to: aspect.way)
        )
    }

    /// An aspect never swings past either end of its way (#2785's guard):
    /// where it was when it last turned and its target — whatever they are.
    /// ⚠️ NEVER A FIXED BOUND (#2952, the owner's device check 2026-12-15):
    /// it was 2:1 either way, and a heard text tile is ~3:1 or wider — held
    /// at 2:1 while it grew, its words never in, it jumped to its tile in
    /// the frame its springs came to rest (`target`, unbounded).
    static func bounded(_ aspect: Double, to way: ClosedRange<Double>) -> Double {
        min(way.upperBound, max(way.lowerBound, aspect, 1e-3))
    }

    /// The targets it springs to.
    var target: Sample {
        Sample(
            dx: x.target, dy: y.target, scale: scale.target, opacity: opacity.target, dot: dot.target,
            corner: corner.target, aspect: aspect.target
        )
    }

    /// Springs to `goal` from where it is at `time`: its place, size,
    /// corner and aspect at `response` when given, else at their own.
    mutating func retarget(_ goal: Sample, at time: Double, response: Double? = nil) {
        if x.target != goal.dx { x.retarget(goal.dx, at: time, response: response) }
        if y.target != goal.dy { y.retarget(goal.dy, at: time, response: response) }
        if scale.target != goal.scale { scale.retarget(goal.scale, at: time, response: response) }
        if opacity.target != goal.opacity { opacity.retarget(goal.opacity, at: time) }
        if dot.target != goal.dot { dot.retarget(goal.dot, at: time) }
        if corner.target != goal.corner { corner.retarget(goal.corner, at: time, response: response) }
        if aspect.target != goal.aspect { aspect.retarget(goal.aspect, at: time, response: response) }
    }

    /// Its place and size go where they were going, at `response` from now.
    mutating func hurry(at time: Double, response: Double) {
        x.retarget(x.target, at: time, response: response)
        y.retarget(y.target, at: time, response: response)
        scale.retarget(scale.target, at: time, response: response)
    }

    mutating func snap(_ goal: Sample, at time: Double) {
        x.snap(to: goal.dx, at: time)
        y.snap(to: goal.dy, at: time)
        scale.snap(to: goal.scale, at: time)
        opacity.snap(to: goal.opacity, at: time)
        dot.snap(to: goal.dot, at: time)
        corner.snap(to: goal.corner, at: time)
        aspect.snap(to: goal.aspect, at: time)
    }

    /// The same motion from an anchor `delta` away on the screen (#3161):
    /// nothing drawn moves.
    mutating func shift(by delta: CGVector) {
        x.shift(by: Double(delta.dx))
        y.shift(by: Double(delta.dy))
    }

    /// Whether every channel is at rest: a tenth of a point, a hundredth of a
    /// scale, an opacity or a corner.
    func isSettled(at time: Double) -> Bool {
        x.isSettled(at: time, tolerance: 0.1) && y.isSettled(at: time, tolerance: 0.1)
            && scale.isSettled(at: time, tolerance: 0.005) && opacity.isSettled(at: time, tolerance: 0.005)
            && dot.isSettled(at: time, tolerance: 0.005) && corner.isSettled(at: time, tolerance: 0.005)
            && aspect.isSettled(at: time, tolerance: 0.005)
    }
}
