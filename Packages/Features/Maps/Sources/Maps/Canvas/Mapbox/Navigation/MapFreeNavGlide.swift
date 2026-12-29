import CoreGraphics
import CoreLocation
import Foundation
import QuartzCore

/// The free pan's glide, watched camera change by camera change (the
/// owner's device check 2026-12-17: the face grew again ~1.8 s after the map
/// visibly stopped). Mapbox's inertia ends when ITS
/// velocity falls under 35 pt/s on each axis (`GestureDecelerationCamera
/// Animator`, its velocity the finger's, decaying ×0.998 a millisecond), and
/// the rest waited for it while the map crawled unseen (his recording: still
/// from ~2.1 s, grown again at 3.26 s). The map looks still once its centre
/// moves slower than `MapFreeNav.stillSpeed` on the screen for
/// `MapFreeNav.stillSamples` changes running: the canvas then stops the
/// glide, and the rest follows at once. Pure: the canvas tells it what
/// happens, with the time.
struct MapFreeNavGlide {
    /// The viewer's pan let go and its inertia runs.
    private(set) var isGliding = false
    /// This move's first camera change was noted (`MapFreeNavLog.move`).
    var moveNoted = false
    /// This move's stop was noted (`MapFreeNavLog.still`).
    var stillNoted = false
    /// The glide's heard post, picked at the lift (nil: none, or caught).
    private(set) var lift: Lift?
    /// A fling's lift heard nothing (#3065): its post waits for the glide to
    /// slow under `MapFreeNav.flingRehearSpeed`.
    private(set) var awaitsSlowdown = false
    /// The map's speed on the screen at the last sample, in points a
    /// second; nil before two samples.
    private(set) var speed: Double?
    /// When the last sample was taken, and the camera's centre then.
    private var sampledAt: TimeInterval?
    private(set) var sampledCentre: CLLocationCoordinate2D?
    private var slowSamples = 0

    /// The pan let go and glides.
    mutating func glideBegan() {
        isGliding = true
        awaitsSlowdown = false
        speed = nil
        sampledAt = nil
        sampledCentre = nil
        slowSamples = 0
    }

    /// The post `id` heard at the lift, the glide to carry the map `glide`
    /// more on the screen from the camera's centre at `centre`, then at
    /// `point`.
    mutating func heardAtLift(_ id: String?, glide: CGVector, centre: CLLocationCoordinate2D, point: CGPoint) {
        lift = Lift(id: id, glide: glide, centre: centre, point: point)
        awaitsSlowdown = false
    }

    /// A fling let go (#3065): nothing heard at the lift; the glide's travel
    /// kept for the post heard once it slows (`slowedForHearing`).
    mutating func flung(glide: CGVector, centre: CLLocationCoordinate2D, point: CGPoint) {
        lift = Lift(id: nil, glide: glide, centre: centre, point: point)
        awaitsSlowdown = true
    }

    /// Whether a fling's glide has just slowed under `threshold` (points a
    /// second on the screen): its post is heard now — once.
    mutating func slowedForHearing(under threshold: Double = MapFreeNav.flingRehearSpeed) -> Bool {
        guard awaitsSlowdown, isGliding, let speed, speed < threshold else { return false }
        awaitsSlowdown = false
        return true
    }

    /// The post `id` heard as the fling's glide slowed, its travel kept.
    mutating func heardOnSlowdown(_ id: String?) {
        guard let lift else { return }
        self.lift = Lift(id: id, glide: lift.glide, centre: lift.centre, point: lift.point)
    }

    /// Whether a pan let go at `velocity` (points a second) is a fling
    /// (#3065): faster than `threshold`, nothing is heard at its lift. Pure.
    static func isFling(_ velocity: CGVector, above threshold: Double = MapFreeNav.flingSpeed) -> Bool {
        hypot(Double(velocity.dx), Double(velocity.dy)) > threshold
    }

    /// A gesture began, or the map rests: no glide.
    mutating func glideEnded() {
        isGliding = false
        awaitsSlowdown = false
        speed = nil
        lift = nil
        sampledAt = nil
        sampledCentre = nil
        slowSamples = 0
    }

    /// The map rests: the next move is a new one.
    mutating func rested() {
        glideEnded()
        moveNoted = false
        stillNoted = false
    }

    /// One camera change of the glide at `time`, the camera's centre now
    /// `centre`, the last sample's centre `moved` points from where it was
    /// on the screen (nil: not known, the first): whether the map looks
    /// still now. Changes closer than `MapFreeNav.minSampleInterval` wait to
    /// be measured together.
    mutating func looksStill(centre: CLLocationCoordinate2D, moved: CGFloat?, at time: TimeInterval) -> Bool {
        guard isGliding else { return false }
        guard let sampledAt, let moved else {
            sample(centre, at: time)
            return false
        }
        let elapsed = time - sampledAt
        guard elapsed >= MapFreeNav.minSampleInterval else { return false }
        sample(centre, at: time)
        let speed = Double(moved) / elapsed
        self.speed = speed
        slowSamples = speed < MapFreeNav.stillSpeed ? slowSamples + 1 : 0
        return slowSamples >= MapFreeNav.stillSamples
    }

    private mutating func sample(_ centre: CLLocationCoordinate2D, at time: TimeInterval) {
        sampledAt = time
        sampledCentre = centre
    }
}

extension MapFreeNavGlide {
    /// A lift's pick: the post heard and how far the glide was to go.
    struct Lift {
        let id: String?
        /// The glide's whole travel on the screen, from the lift.
        let glide: CGVector
        /// The camera's centre at the lift, and its point on the screen.
        let centre: CLLocationCoordinate2D
        let point: CGPoint

        /// What the glide still has to run, the camera's lift centre now at
        /// `now` on the screen.
        func remaining(centreNow now: CGPoint) -> CGVector {
            CGVector(dx: glide.dx - (now.x - point.x), dy: glide.dy - (now.y - point.y))
        }
    }

    /// Mapbox's pan inertia ends when its velocity falls under this on both
    /// axes, in points a second (`GestureDecelerationCameraAnimator.update`,
    /// Maps SDK 11.36).
    static let mapboxStopSpeed = 35.0

    /// How far Mapbox's pan inertia carries the map on the screen after a
    /// release at `velocity` (points a second), its velocity decaying
    /// ×`factor` a millisecond (`panDecelerationFactor`), one step a frame
    /// of `frame` seconds (the owner 2026-12-17: heard at the lift, on the
    /// post the glide will stop on).
    ///
    /// Mapbox's `GestureDecelerationCameraAnimator`, frame k (from 0): the
    /// map moves `v·q^k·dt`, then the velocity decays to `v·q^(k+1)`, with
    /// `q = factor^(1000·dt)`; it stops once both axes are under
    /// `mapboxStopSpeed`, after the n-th frame, n the first with
    /// `max(|vx|, |vy|)·q^n < 35`. So the whole travel is the geometric
    /// series `v·dt·(1 − qⁿ)/(1 − q)` — `v·(1 − 35/|v|max)/λ` as dt → 0,
    /// `λ = −1000·ln(factor)`. Pure.
    static func travel(velocity: CGVector, factor: Double, frame: Double) -> CGVector {
        let fastest = max(abs(Double(velocity.dx)), abs(Double(velocity.dy)))
        guard fastest > 0, factor > 0, factor < 1, frame > 0 else { return .zero }
        let decay = pow(factor, frame * 1000)
        let frames = fastest < mapboxStopSpeed ? 1 : (log(mapboxStopSpeed / fastest) / log(decay)).rounded(.down) + 1
        let share = frame * (1 - pow(decay, frames)) / (1 - decay)
        return CGVector(dx: Double(velocity.dx) * share, dy: Double(velocity.dy) * share)
    }
}

/// Free navigation's timeline in the console (DEBUG builds): one line at
/// each edge, with `CACurrentMediaTime()` and the delay since the edge
/// before, so a device capture reads the latency.
@MainActor
enum MapFreeNavLog {
    private static var movedAt: CFTimeInterval?
    /// What made the face heard again, and when: the map still, or the lift.
    private static var heardCause: (String, CFTimeInterval)?

    /// The viewer's move's first camera change.
    static func move() {
        let now = CACurrentMediaTime()
        movedAt = now
        heardCause = nil
        line("move", now: now, since: nil)
    }

    /// The reticle's ring handed over to `id`'s halo (#3073).
    static func handover(_ id: String) {
        let now = CACurrentMediaTime()
        line("ring handed over to \(id)", now: now, since: heardCause.map { ($0.0, now - $0.1) })
    }

    /// The heard face laid neutral, `how`.
    static func neutralApplied(_ id: String?, how: String) {
        let now = CACurrentMediaTime()
        line("neutral applied \(id ?? "-") (\(how))", now: now, since: movedAt.map { ("move", now - $0) })
    }

    /// The map looks still, `how` (the speed under the threshold, the
    /// glide's own end, a rest).
    static func still(_ how: String) {
        let now = CACurrentMediaTime()
        if heardCause?.0 != "lift" { heardCause = ("still", now) }
        line("still (\(how))", now: now, since: movedAt.map { ("move", now - $0) })
    }

    /// The pan let go: `id` heard at once, the post nearest the focus spot
    /// where the glide will stop, `glide` points on.
    static func liftProjected(_ id: String?, glide: CGVector) {
        let now = CACurrentMediaTime()
        heardCause = ("lift", now)
        let delta = String(format: "Δ(%.0f, %.0f)", glide.dx, glide.dy)
        line("lift projected \(id ?? "-") \(delta)", now: now, since: movedAt.map { ("move", now - $0) })
    }

    /// The glide curves onto a post (#3213): `glide`'s, that far along the
    /// swipe and to its side, heard now or once a fling slows.
    static func steered(_ glide: MapSteeredGlide, hears: Bool) {
        let arc = glide.arc, now = CACurrentMediaTime()
        heardCause = (hears ? "lift" : "fling", now)
        let what = String(
            format: "steered onto %@ %.0f pt/s along %.0f aside %.0f in %.2fs", glide.id, arc.speed, arc.along,
            arc.side, arc.duration
        )
        line(what, now: now, since: movedAt.map { ("move", now - $0) })
    }

    /// The steered glide rests on `id`, its true point `off` points from the
    /// focus spot.
    static func arrived(_ id: String, off: CGFloat) {
        let now = CACurrentMediaTime()
        let what = String(format: "arrived on %@, %.2f pt off", id, off)
        line(what, now: now, since: heardCause.map { ($0.0, now - $0.1) })
    }

    /// A fling let go at `velocity` (#3065): nothing heard at its lift, its
    /// glide `glide` points on.
    static func flung(velocity: CGVector, glide: CGVector) {
        let now = CACurrentMediaTime()
        heardCause = ("fling", now)
        let what = String(
            format: "fling %.0f pt/s, nothing heard Δ(%.0f, %.0f)", hypot(velocity.dx, velocity.dy), glide.dx, glide.dy
        )
        line(what, now: now, since: movedAt.map { ("move", now - $0) })
    }

    /// The fling's glide slowed to `speed`: `id` heard, `remaining` points
    /// still to run.
    static func slowed(_ id: String?, speed: Double, remaining: CGVector) {
        let now = CACurrentMediaTime()
        let since = heardCause.map { ($0.0, now - $0.1) }
        heardCause = ("slowed", now)
        let what = String(
            format: "slowed %.0f pt/s, heard %@ Δ(%.0f, %.0f)", speed, id ?? "-", remaining.dx, remaining.dy
        )
        line(what, now: now, since: since)
    }

    /// At rest, the viewfinder heard `id` instead of the lift's pick, or
    /// nothing (#3067).
    static func corrected(from old: String, to id: String?) {
        let now = CACurrentMediaTime()
        heardCause = ("corrected", now)
        line("corrected \(old) → \(id ?? "-")", now: now, since: nil)
    }

    /// The face heard again starts growing.
    static func heard(_ id: String) {
        let now = CACurrentMediaTime()
        line("heard \(id)", now: now, since: heardCause.map { ($0.0, now - $0.1) })
    }

    private static func line(_ what: String, now: CFTimeInterval, since: (String, CFTimeInterval)?) {
        #if DEBUG
        let delta = since.map { String(format: " +%.3fs after %@", $0.1, $0.0) } ?? ""
        print(String(format: "MAPFACES freeNav %@ t=%.3f", what, now) + delta)
        #endif
    }
}
