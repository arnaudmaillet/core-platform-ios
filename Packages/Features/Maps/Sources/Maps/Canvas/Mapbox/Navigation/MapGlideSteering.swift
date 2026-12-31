import CoreGraphics
import QuartzCore

// The live half of #3213: at the lift, the one decision — free, or onto a
// post — and the arc run frame by frame in place of Mapbox's inertia, which
// has no way to choose where it ends. The canvas is the host
// (`MapboxCanvas+GlideSnap`).

/// A pan let go: what Mapbox's inertia starts from.
struct MapGlideRelease: Equatable {
    /// The finger's velocity, in points a second, and where it left.
    let velocity: CGVector
    let finger: CGPoint
    /// The inertia's decay a millisecond, and a frame's length in seconds.
    let factor: Double
    let frame: TimeInterval
    let time: TimeInterval

    /// The inertia's own velocity at `time`.
    func velocity(at time: TimeInterval) -> CGVector {
        let left = pow(factor, max(0, time - self.time) * 1000)
        return CGVector(dx: Double(velocity.dx) * left, dy: Double(velocity.dy) * left)
    }

    /// Where Mapbox pulls the ground from during its inertia: the finger's
    /// place, never above three quarters of the way down the map
    /// (`PanGestureHandler`, Maps SDK 11.36).
    func pull(height: CGFloat) -> CGPoint {
        CGPoint(x: finger.x, y: max(finger.y, height * 3 / 4))
    }
}

/// The map as a glide's decision reads it.
struct MapGlideScene {
    struct Face {
        let id: String
        /// Its true point.
        let point: MapPoint
        /// Where its face stands from it on the screen, and its plain outline.
        let offset: CGVector
        let outline: MapFocusPick.Outline
    }

    /// The focus spot, under the reticle, and the map's height, in its view.
    let spot: CGPoint
    let height: CGFloat
    /// The camera's centre.
    let centre: MapPoint
    var faces: [Face]
    /// What stands under a point of the view.
    let under: (CGPoint) -> MapPoint
    /// The free map, in its view.
    let visible: CGRect
}

/// A glide curved onto a post: where the camera's centre is at any time.
struct MapSteeredGlide: Equatable {
    /// The post's face, and its true point, which ends on the focus spot.
    let id: String
    let point: MapPoint
    let arc: MapGlideArc
    /// When it leaves, and the camera's centre then and at its end.
    let start: TimeInterval
    let from: MapPoint
    let end: MapPoint
    /// The camera's way for a point along the swipe, and for one aside.
    let ahead: SIMD2<Double>
    let aside: SIMD2<Double>

    func hasArrived(at time: TimeInterval) -> Bool { time - start >= arc.duration }

    func centre(at time: TimeInterval) -> MapPoint {
        guard !hasArrived(at: time) else { return end }
        let done = arc.travelled(at: time - start)
        let way = ahead * done.along + aside * done.side
        return MapPoint(x: from.x + way.x, y: from.y + way.y)
    }
}

/// What a decision looked at, for the debug overlay (#2981): without it,
/// nobody can say why the map went there.
struct MapGlideDecision: Equatable {
    /// Where the free glide would have stopped, the ground under the focus
    /// spot then, and the circle round it.
    let freeStop: MapPoint
    let radius: CGFloat
    /// The glide onto a post; nil: free.
    let steered: MapSteeredGlide?
    /// A short swipe's ring chose the post (#3235).
    let isRing: Bool

    /// The decision for a glide whose map runs at `speed` at the focus spot
    /// and would freely slide by `free` more. Pure.
    ///
    /// ⚠️ THE RING ONLY `atLift`: later, what is left of any big swipe falls
    /// in it.
    init(
        speed velocity: CGVector, free: CGVector, scene: MapGlideScene, ground: MapGlideGround,
        at time: TimeInterval, atLift: Bool
    ) {
        let spot = scene.under(scene.spot)
        let stop = ground.camera(for: free)
        freeStop = MapPoint(x: spot.x + stop.x, y: spot.y + stop.y)
        radius = MapGlideSnap.radius(travel: hypot(free.dx, free.dy))
        let faces = scene.faces.compactMap { face in
            ground.slide(for: MapGlideGround.way(from: spot, to: face.point)).map { travel in
                MapGlideSnap.Face(id: face.id, travel: travel, offset: face.offset, outline: face.outline)
            }
        }
        let speed = hypot(velocity.dx, velocity.dy)
        let first = atLift ? MapGlideRing.pick(
            free: free, heading: velocity, visible: scene.visible.offsetBy(dx: -scene.spot.x, dy: -scene.spot.y),
            among: faces
        ) : nil
        isRing = first != nil
        guard speed > 0, let face = first ?? MapGlideSnap.pick(free: free, heading: velocity, among: faces),
              let point = scene.faces.first(where: { $0.id == face.id })?.point else {
            steered = nil
            return
        }
        let heading = CGVector(dx: velocity.dx / speed, dy: velocity.dy / speed)
        let across = CGVector(dx: -heading.dy, dy: heading.dx)
        let way = MapGlideGround.way(from: spot, to: point)
        let along = Double(face.travel.dx * heading.dx + face.travel.dy * heading.dy)
        let side = Double(face.travel.dx * across.dx + face.travel.dy * across.dy)
        let arc = first == nil
            ? MapGlideArc(speed: Double(speed), along: along, side: side)
            : MapGlideArc(brisk: Double(speed), along: along, side: side)
        steered = arc.map { arc in
            MapSteeredGlide(
                id: face.id, point: point, arc: arc, start: time, from: scene.centre,
                end: MapPoint(x: scene.centre.x + way.x, y: scene.centre.y + way.y),
                ahead: ground.camera(for: heading), aside: ground.camera(for: across)
            )
        }
    }
}

/// What the steering asks of the map: `MapboxCanvas` in the app, a fake in
/// tests.
@MainActor
protocol MapGlideSteeringHost: AnyObject {
    /// The map now; nil where every glide is free: the globe, two fingers,
    /// another move under way.
    func glideScene() -> MapGlideScene?
    /// Whether every face that could touch a circle of `radius` round `stop`
    /// is laid out.
    func glideFacesAreLaid(within radius: CGFloat, of stop: MapPoint) -> Bool
    /// The faces as they will stand round `stop` once the map rests there,
    /// their posts asked for if need be: `found` later, or never.
    func glideLooksAhead(within radius: CGFloat, of stop: MapPoint, found: @escaping ([MapGlideScene.Face]) -> Void)
    /// The arc takes over: Mapbox's inertia ends, with no rest between.
    func glideWillSteer()
    func glideMoves(to centre: MapPoint)
    /// The arc is over: arrived, caught, or another move took the map.
    func glideDidSteer()
}

/// One decision a glide, then its arc on the display's frames.
@MainActor
final class MapGlideSteering: NSObject {
    weak var host: (any MapGlideSteeringHost)?
    /// The glide being run.
    private(set) var running: MapSteeredGlide?
    /// A glide let go toward a stop whose faces are not laid out yet: decided
    /// once they are known, or at the last moment it can still curve.
    private var undecided: MapGlideRelease?
    /// The faces round that stop, once known.
    private var ahead: [MapGlideScene.Face]?
    /// An arc decided in the camera's event, to run on the next turn.
    private var next: MapSteeredGlide?
    /// The face the last arc ended on, till the map's rest takes it.
    private var arrival: String?
    private var link: CADisplayLink?
    private let runsOnDisplay: Bool
    #if DEBUG
    /// The debug overlay (#2981): told each decision.
    var onDecision: ((MapGlideDecision) -> Void)?
    #endif

    /// `runsOnDisplay` false: a test calls `tick` itself.
    init(runsOnDisplay: Bool = true) {
        self.runsOnDisplay = runsOnDisplay
        super.init()
    }

    /// The post the glide ends on, from its decision until the map rests, a
    /// finger lands or another move begins.
    ///
    /// ⚠️ IT KEEPS ITS FACE MEANWHILE (`MapFacesScene.glideChoice`): the likes
    /// of posts just loaded come after them, and one with more, on the same
    /// spot, took the face mid-glide — the map stopped on a post and another
    /// was heard. At rest it is heard, and placed first as any heard post.
    var chosen: String? { (running ?? next)?.id ?? arrival }

    // MARK: - The one decision

    /// Whether the last glide still waits for `lateDecision`.
    var isUndecided: Bool { undecided != nil }

    /// The pan let go: the glide onto a post, to `run`, or nil when it stays
    /// free. With no post there, but not all its faces laid out yet, it stays
    /// free till `lateDecision`.
    func released(_ release: MapGlideRelease) -> MapSteeredGlide? {
        forget()
        // The ground runs under the finger at the finger's own speed: the
        // arc leaves with it.
        guard let decision = decide(release, at: release.time, atLift: true, runsUnder: { _ in release.finger }) else {
            return nil
        }
        // No post there, or none there yet? With so little to run, it is now
        // or never.
        if decision.steered == nil, let host, !Self.isLastMoment(for: release, at: release.time),
           !host.glideFacesAreLaid(within: decision.radius, of: decision.freeStop) {
            undecided = release
            host.glideLooksAhead(within: decision.radius, of: decision.freeStop) { [weak self] faces in
                guard let self, undecided == release else { return }
                ahead = faces
            }
            return nil
        }
        return settle(decision)
    }

    /// The camera changed: a glide its lift could not decide is, once, as soon
    /// as the faces round its stop are known — or, unknown still, from the
    /// ones on the map at the last moment it can curve. After it, free.
    func lateDecision(at time: TimeInterval) -> MapSteeredGlide? {
        guard let release = undecided, ahead != nil || Self.isLastMoment(for: release, at: time) else { return nil }
        let faces = ahead
        undecided = nil
        ahead = nil
        return decide(release, at: time, atLift: false, among: faces) { release.pull(height: $0.height) }
            .flatMap(settle)
    }

    /// Whether `release`'s glide has no more left to run than the circle is
    /// whole from, or will not at the next frame.
    static func isLastMoment(for release: MapGlideRelease, at time: TimeInterval) -> Bool {
        let velocity = release.velocity(at: time + release.frame)
        let left = MapFreeNavGlide.travel(velocity: velocity, factor: release.factor, frame: release.frame)
        return hypot(left.dx, left.dy) <= MapGlideSnap.whole
    }

    /// The decision at `time`, the ground running under the point
    /// `runsUnder` gives at the release's velocity then; among `faces`, or
    /// the scene's own.
    private func decide(
        _ release: MapGlideRelease, at time: TimeInterval, atLift: Bool, among faces: [MapGlideScene.Face]? = nil,
        runsUnder: (MapGlideScene) -> CGPoint
    ) -> MapGlideDecision? {
        guard var scene = host?.glideScene() else { return nil }
        if let faces { scene.faces = faces }
        let velocity = release.velocity(at: time)
        let travel = MapFreeNavGlide.travel(velocity: velocity, factor: release.factor, frame: release.frame)
        let ground = MapGlideGround(at: scene.spot, under: scene.under)
        let held = MapGlideGround(at: runsUnder(scene), under: scene.under)
        let pulled = MapGlideGround(at: release.pull(height: scene.height), under: scene.under)
        guard let speed = ground.slide(for: held.camera(for: velocity)),
              let free = ground.slide(for: pulled.camera(for: travel)) else { return nil }
        return MapGlideDecision(speed: speed, free: free, scene: scene, ground: ground, at: time, atLift: atLift)
    }

    private func settle(_ decision: MapGlideDecision) -> MapSteeredGlide? {
        #if DEBUG
        onDecision?(decision)
        #endif
        return decision.steered
    }

    // MARK: - The arc

    func run(_ glide: MapSteeredGlide) {
        guard let host, running == nil else { return }
        // Before `running`: the host counts the arc as a move, and any new
        // move makes the one running give way.
        host.glideWillSteer()
        running = glide
        guard runsOnDisplay else { return }
        let link = CADisplayLink(target: self, selector: #selector(step(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 30, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// `glide` decided within the camera's own event: run out of it, on the
    /// next turn, no frame falling between. Unless a finger landed or another
    /// move began meanwhile, or the map does not glide any more
    /// (`stillGlides`).
    func runNext(_ glide: MapSteeredGlide, if stillGlides: @escaping @MainActor () -> Bool) {
        next = glide
        Task { @MainActor [weak self] in
            guard let self, next == glide else { return }
            next = nil
            guard stillGlides() else { return }
            run(glide)
        }
    }

    /// ⚠️ WHERE THE MAP WILL BE, not where it is: this link was added after
    /// Mapbox's, so it ticks once the frame is drawn, and the camera set here
    /// shows in the next one.
    @objc private func step(_ link: CADisplayLink) { tick(at: link.targetTimestamp) }

    func tick(at time: TimeInterval) {
        guard let glide = running else { return }
        guard let host else { return halt() }
        host.glideMoves(to: glide.centre(at: time))
        // The camera's change may have ended it.
        guard running != nil, glide.hasArrived(at: time) else { return }
        arrival = glide.id
        stop()
    }

    /// The arc is over where the map stands.
    func stop() {
        guard running != nil else { return }
        halt()
        host?.glideDidSteer()
    }

    /// A finger landed on the glide: the map stops in this very event, and
    /// nothing starts after it. The arc's rest is told on the next turn, once
    /// every recogniser knows the finger is down.
    func caught() {
        forget()
        guard running != nil else { return }
        halt()
        Task { @MainActor [weak host] in host?.glideDidSteer() }
    }

    /// Another move takes the map: the arc gives way, and whatever it ended
    /// on is no longer where the map stands.
    func giveWay() {
        stop()
        forget()
    }

    /// Nothing decided, nothing waiting to be.
    private func forget() {
        undecided = nil
        ahead = nil
        next = nil
        arrival = nil
    }

    /// The face the arc ended on, once: it stands under the reticle.
    func takeArrival() -> String? {
        defer { arrival = nil }
        return arrival
    }

    private func halt() {
        running = nil
        link?.invalidate()
        link = nil
    }
}
