import CoreGraphics
import Foundation

/// A swipe toward an empty way answers (#2989, the owner: no dead gestures):
/// the heard face leans a few points toward the finger, as a rubber band —
/// the farther the slide, the less each point adds, never past `maxLean` —
/// and springs back at the lift, on the faces' own spring a little bouncier;
/// nothing steps, no other face moves. A flick too quick to have slid
/// (`kick`) leans out by `kickLean` and back at once. The navigator plays
/// the light haptic, once per gesture; under Reduce Motion the scene never
/// leans (the haptic alone).
///
/// Tunables, the owner's to pick on device: `maxLean`, `halfLeanSlide`,
/// `followResponse`, `springDamping`, `kickLean`. Pure: two analytic springs
/// (`MapFaceSpring`), sampled at any time.
struct MapEmptyWayLean: Equatable {
    /// The most the heard face leans, in points.
    static let maxLean = 8.0
    /// The slide, in points past the scrub's start (`MapStepScrub.start`),
    /// at which it leans half of `maxLean`.
    static let halfLeanSlide = 60.0
    /// How quickly the lean follows the finger, in seconds.
    static let followResponse = 0.12
    /// The spring back: the faces' own response (`MapFaceSpringConfig`)…
    static let springResponse = MapFaceSpringConfig.default.response
    /// …a little bouncier than their 0.8, so it reads as elastic.
    static let springDamping = 0.55
    /// A flick's lean at its peak, in points.
    static let kickLean = 6.0

    /// Reduce Motion: it never leans — the haptic alone answers.
    var reducesMotion = false
    /// The face leaning; nil: none.
    private(set) var id: String?
    private var x = MapFaceSpring(response: Self.springResponse, damping: Self.springDamping, value: 0)
    private var y = MapFaceSpring(response: Self.springResponse, damping: Self.springDamping, value: 0)

    /// The lean for a finger slid `slide` points toward `direction`: along
    /// its way, `maxLean · s / (s + halfLeanSlide)` with `s` the slide past
    /// the scrub's start. Zero for no way.
    static func offset(toward direction: CGVector, slide: Double) -> CGVector {
        let length = hypot(Double(direction.dx), Double(direction.dy))
        guard length > 0 else { return .zero }
        let past = max(0, slide - Double(MapStepScrub.start))
        let lean = maxLean * past / (past + halfLeanSlide)
        return CGVector(dx: Double(direction.dx) / length * lean, dy: Double(direction.dy) / length * lean)
    }

    /// `id` leans to `offset`, following the finger.
    mutating func follow(_ offset: CGVector, of id: String, at time: Double) {
        guard !reducesMotion else { return }
        take(id, at: time)
        x.retarget(Double(offset.dx), at: time, response: Self.followResponse)
        y.retarget(Double(offset.dy), at: time, response: Self.followResponse)
    }

    /// A flick toward `direction`: `id` leans out by `kickLean` and springs
    /// straight back.
    mutating func kick(toward direction: CGVector, of id: String, at time: Double) {
        let length = hypot(Double(direction.dx), Double(direction.dy))
        guard length > 0, !reducesMotion else { return }
        take(id, at: time)
        let speed = Self.kickSpeed(peak: Self.kickLean)
        x.push(Double(direction.dx) / length * speed, at: time)
        y.push(Double(direction.dy) / length * speed, at: time)
    }

    /// The finger lifted, or turned toward a face: back to its place.
    mutating func release(at time: Double) {
        guard id != nil else { return }
        x.retarget(0, at: time)
        y.retarget(0, at: time)
    }

    /// The lean drawn at `time`.
    func offset(at time: Double) -> CGVector {
        CGVector(dx: x.evaluate(at: time).value, dy: y.evaluate(at: time).value)
    }

    /// Whether it still moves at `time`: frames are drawn for it.
    func isMoving(at time: Double) -> Bool {
        id != nil && !(x.isSettled(at: time, tolerance: 0.05) && y.isSettled(at: time, tolerance: 0.05))
    }

    /// Whether it is over: back at its place, at rest.
    func isDone(at time: Double) -> Bool {
        id == nil || (!isMoving(at: time) && x.target == 0 && y.target == 0)
    }

    /// Another face leaning starts from its own place.
    private mutating func take(_ id: String, at time: Double) {
        guard self.id != id else { return }
        self.id = id
        x.snap(to: 0, at: time)
        y.snap(to: 0, at: time)
    }

    /// The speed a spring at rest is pushed with to reach `peak` points
    /// (`springResponse`, `springDamping`): its first swing,
    /// `v/ωd · e^(−ζωt) · sin(ωd t)` at its top, `tan(ωd t) = ωd / ζω`.
    static func kickSpeed(peak: Double) -> Double {
        let omega = 2 * Double.pi / springResponse
        let zeta = springDamping
        let damped = omega * (1 - zeta * zeta).squareRoot()
        let top = atan2(damped, zeta * omega) / damped
        return peak * damped / (exp(-zeta * omega * top) * sin(damped * top))
    }
}
