import CoreGraphics
import Foundation
import QuartzCore
import simd

/// The heard face's halo going over to the next heard face (#2769, the
/// owner, 2026-12-07: help the eye find the face that plays now). A light
/// that travels — the owner's pick over a stretching neck between the faces
/// — and moves as a thing with weight: a drop of light pulls out of the old
/// face, its neck thinning and breaking like liquid; a critically damped
/// spring throws it on a soft lob, a round head and a tapering tail that
/// grows with its speed; it dims and gathers to a spark midway; and it comes
/// to rest exactly on the new face — never past it (a light that runs past
/// its face points at the wrong place) — melting into it, the face's shape
/// rising out of the drop, its halo blooming a touch as it lands.
///
/// It can be interrupted anywhere (the owner, 2026-12-07): its motion is a
/// simulation — a place and a speed stepped each frame — so a new heard face
/// mid-flight bends its way there with no jump (it lifts off again from the
/// face it was settling on), and a face that leaves (or no face heard any
/// more) lets it glide to a stop as it fades out. It rides with the faces
/// as they are drawn, not with the gesture: the map dragged or zoomed under
/// it carries it along with its face, and the spring only ever runs the way
/// left between the two (the owner on the device, 2026-12-07: a drop that
/// chased its face through a pan looked as if it kept changing its mind).
///
/// While it runs neither face wears its own halo: the handoff draws it,
/// beneath the faces (`MapFacesShaders.handoffFragment`), and the new face
/// wears it once it has landed. Pure: the scene steps it.
struct MapHaloHandoff: Equatable {
    /// A face's shape the drop leaves: the face, where it was last seen, and
    /// the shape's radius when it began to sink, and when.
    struct Leaving: Equatable {
        let id: String
        var slot: MapFaceSlot
        let radius: Double
        let since: CFTimeInterval
    }

    /// What a step comes to: a moment to draw, the landing on a face, or
    /// gone out.
    enum Outcome: Equatable {
        case draw(MapHaloHandoffUniforms)
        case landed(String)
        case vanished
    }

    /// The face it heads for; nil once it fades out.
    private(set) var to: String?
    /// The face's shape it leaves.
    private(set) var leaving: Leaving
    /// The face it heads for, where it was last seen.
    private(set) var target: MapFaceSlot
    /// The drop's head and speed (points, points a second).
    private(set) var position: CGPoint
    private(set) var velocity: CGVector
    /// The way it measures its progress by: from where it set off (or as if
    /// from further, after a new target) to its face.
    private(set) var span: Double
    /// Since when it fades out, if it does.
    private(set) var fadingSince: CFTimeInterval?
    /// Whether the drop has cleared the face it leaves (#2814): that face
    /// stays lifted over the others till then, then goes back to its place
    /// — once, for this face.
    private(set) var hasClearedLeaving = false
    let started: CFTimeInterval
    private(set) var time: CFTimeInterval
    /// The old halo's pulse when it set off (`MapFaceHalo.level`).
    let fromLevel: Float
    /// What it shows: its head's radius, its brightness, its pulse — what
    /// its progress asks for, plus what a new target left over (`carry`).
    private(set) var radius: Double
    private(set) var brightness: Double
    private(set) var level: Double
    /// What it showed when it turned to a new target, less what the new way
    /// asks for there: it melts away (`carryTime`), so turning changes
    /// nothing at once, and the curves stay exact otherwise.
    private(set) var carry = SIMD3<Double>()
    /// The radius its face's shape rises from (points): gone, or — a step
    /// released on the swipe's target (#2906) — the quiet pre-halo's ring,
    /// which grows into the halo instead of rising out of nothing.
    private(set) var arrivalStart = MapHaloHandoff.gone
    /// Whether that shape glows at its own pulse and brightness — the
    /// pre-halo's: at rest, full — rather than the drop's (#2906).
    private(set) var joinsOwnGlow = false

    // MARK: - Starting, turning, fading

    /// The farthest the halo travels, as a share of the screen's diagonal:
    /// past it, a light crossing the whole map distracts more than it
    /// guides, and the new face's halo comes up in place.
    static let farthest = 0.6
    /// The nearest: closer, there is nowhere to go (a re-keyed group).
    static let nearest = 1.0

    /// Whether the drop may travel from `point` to `slot`: the face on the
    /// screen, neither too far nor on top of it.
    static func reaches(_ slot: MapFaceSlot?, from point: CGPoint, viewSize: CGSize) -> Bool {
        guard let slot, CGRect(origin: .zero, size: viewSize).contains(slot.centre) else { return false }
        let away = hypot(slot.centre.x - point.x, slot.centre.y - point.y)
        return away >= nearest && away <= hypot(viewSize.width, viewSize.height) * farthest
    }

    /// A handoff from `from` to `to`, or nil where the halo comes up in
    /// place: Reduce Motion, a face off the screen, the old one a dot, or
    /// the two too far apart or on top of each other. `preHalo`: the
    /// target's quiet pre-halo's radius at the release (#2906) — the drop
    /// runs straight along the bridge, and that ring grows into the halo.
    static func begin(
        from: (id: String, slot: MapFaceSlot?), to: (id: String, slot: MapFaceSlot?), level: Float,
        reduceMotion: Bool, viewSize: CGSize, now: CFTimeInterval, preHalo: Double? = nil
    ) -> MapHaloHandoff? {
        guard !reduceMotion, from.id != to.id, let start = from.slot, let end = to.slot, !start.isDot,
              CGRect(origin: .zero, size: viewSize).contains(start.centre),
              reaches(end, from: start.centre, viewSize: viewSize) else { return nil }
        var handoff = MapHaloHandoff(from: (from.id, start), to: (to.id, end), level: level, now: now)
        if let preHalo { handoff.growsOutOfPreHalo(radius: preHalo) }
        return handoff
    }

    /// The target wore the quiet pre-halo (#2906): no lob — the drop runs
    /// the bridge's straight line — and its face's shape rises from that
    /// ring, glowing as it did.
    private mutating func growsOutOfPreHalo(radius: Double) {
        velocity = .zero
        arrivalStart = radius
        joinsOwnGlow = true
    }

    private init(from: (id: String, slot: MapFaceSlot), to: (id: String, slot: MapFaceSlot), level: Float,
                 now: CFTimeInterval) {
        self.to = to.id
        leaving = Leaving(id: from.id, slot: from.slot, radius: from.slot.visibleRadius, since: now)
        target = to.slot
        position = from.slot.centre
        velocity = Self.lob(from: from.slot.centre, to: to.slot.centre)
        span = hypot(to.slot.centre.x - from.slot.centre.x, to.slot.centre.y - from.slot.centre.y)
        started = now
        time = now
        fromLevel = level
        radius = from.slot.inscribed(from.slot.radius)
        brightness = 1
        self.level = Double(level)
    }

    /// The halo fading where it stands, on `slot` (#2922, the MVP's quiet
    /// change): no flight — it stays on its face and dims away.
    static func fadeInPlace(_ id: String, slot: MapFaceSlot, level: Float, now: CFTimeInterval) -> MapHaloHandoff {
        var handoff = MapHaloHandoff(from: (id, slot), to: (id, slot), level: level, now: now)
        handoff.velocity = .zero
        handoff.fade(at: now)
        return handoff
    }

    /// Whether it heads for `id` now (and so `id` wears no halo yet).
    func isHeading(to id: String?) -> Bool { id != nil && to == id && fadingSince == nil }

    /// A new heard face mid-flight: the drop keeps its place and speed and
    /// bends its way to it; nearly settled on its face, it lifts off again
    /// as from a face it leaves. False where it cannot reach that face (off
    /// the screen, too far, already fading): the caller fades it out.
    mutating func retarget(
        to id: String, slot: MapFaceSlot?, viewSize: CGSize, now: CFTimeInterval, preHalo: Double? = nil
    ) -> Bool {
        guard fadingSince == nil else { return false }
        if id == to { return true }
        guard let slot, Self.reaches(slot, from: position, viewSize: viewSize) else { return false }
        let progress = min(self.progress, Self.relaunch)
        leaveTheShapeMostThere(at: now)
        to = id
        target = slot
        // The new face's shape rises from nothing, or from its pre-halo.
        arrivalStart = preHalo ?? Self.gone
        if preHalo != nil { joinsOwnGlow = true }
        let away = hypot(slot.centre.x - position.x, slot.centre.y - position.y)
        span = max(away / (1 - progress), Self.nearest)
        carry = SIMD3(radius, brightness, level) - look(at: now)
        return true
    }

    /// Its face is gone (or no face is heard): it glides to a stop and fades
    /// out, the shape it was rising into sinking back.
    mutating func fade(at now: CFTimeInterval) {
        guard fadingSince == nil else { return }
        leaveTheShapeMostThere(at: now)
        fadingSince = now
        to = nil
    }

    /// The shape it leaves from now on: the face's it was rising into, if
    /// that one is more there than the one it left (one of them is all but
    /// gone: `departTime` ends long before `arriving`).
    private mutating func leaveTheShapeMostThere(at now: CFTimeInterval) {
        let arriving = arrivingRadius
        guard let current = to, arriving > leavingRadius(at: now) else { return }
        leaving = Leaving(id: current, slot: target, radius: arriving, since: now)
        hasClearedLeaving = false
    }

    // MARK: - The motion

    /// The spring that carries it: its response, in seconds. Critically
    /// damped — the quickest landing that never runs past: a lively start,
    /// a long soft braking, no rebound.
    static let response = 0.5
    static var omega: Double { 2 * .pi / response }
    /// The lob it sets off on: a sideways speed (upward on the screen) that
    /// lifts it about a ninth of the way off the straight line.
    static let lift = 0.3
    /// How far along a new target counts it at most: midway in flight, so it
    /// gathers again rather than arrives at once.
    static let relaunch = 0.4
    /// The longest it may run before it counts as landed, whatever its face
    /// does (a map dragged without end).
    static let longest = 3.0

    static func lob(from a: CGPoint, to b: CGPoint) -> CGVector {
        var normal = CGVector(dx: -(b.y - a.y), dy: b.x - a.x)
        if normal.dy > 0 { normal = CGVector(dx: -normal.dx, dy: -normal.dy) }
        return CGVector(dx: normal.dx * lift * omega, dy: normal.dy * lift * omega)
    }

    /// How far along it is, 0…1: how much nearer its face than when it set
    /// off.
    var progress: Double {
        guard span > 0 else { return 1 }
        let away = hypot(target.centre.x - position.x, target.centre.y - position.y)
        return min(max(1 - away / span, 0), 1)
    }

    var speed: Double { hypot(velocity.dx, velocity.dy) }

    /// One frame, at `now`: the faces where they are now (nil: gone from the
    /// screen — its face gone, it fades out). Its place and speed step on,
    /// pulled to its face (or only slowed, fading); what it shows eases to
    /// what its progress asks for.
    mutating func step(
        at now: CFTimeInterval, leavingSlot: MapFaceSlot?, targetSlot: MapFaceSlot?, viewSize: CGSize
    ) -> Outcome {
        let elapsed = min(max(now - time, 0), 0.05)
        time = now
        ride(leavingSlot: leavingSlot, targetSlot: targetSlot)
        if let leavingSlot { leaving.slot = leavingSlot }
        if to != nil {
            if let targetSlot { target = targetSlot } else { fade(at: now) }
        }
        integrate(elapsed)
        if !hasClearedLeaving {
            let away = hypot(position.x - leaving.slot.centre.x, position.y - leaving.slot.centre.y)
            hasClearedLeaving = Double(away) > leaving.slot.radius + max(radius, 0)
        }
        carry *= exp(-elapsed / Self.carryTime)
        let shown = look(at: now) + carry
        radius = shown.x
        brightness = shown.y
        level = shown.z
        if let to, fadingSince == nil, hasLanded(at: now) { return .landed(to) }
        if let fadingSince, now - fadingSince >= Self.fadeTime, brightness < 0.01 { return .vanished }
        return .draw(uniforms(at: now, viewSize: viewSize))
    }

    /// What its progress asks it to show at `now`: its head's radius (a
    /// spark midway, a bloom as it lands), its brightness (dimmer midway,
    /// fading out once its face is gone), the old halo's pulse settling.
    private func look(at now: CFTimeInterval) -> SIMD3<Double> {
        let progress = self.progress
        // The head lands at the largest disc its face holds (#2785): a tall
        // face's narrow sides, so it never pokes out of them.
        let face = Self.mix(leaving.slot.inscribedRadius, target.inscribedRadius, progress)
        let fade = fadingSince.map { 1 - Self.smoothstep(0, Self.fadeTime, now - $0) } ?? 1
        return SIMD3(
            face * (1 - Self.gather * Self.flight(at: progress) + Self.swell(at: progress)),
            Self.brightness(at: progress) * fade,
            Double(fromLevel) * (1 - progress)
        )
    }

    /// The map moved under it (a pan, a zoom, the faces making room): it
    /// moves as its face moved on the screen since the last frame — or,
    /// fading with no face, as the face it leaves did — so the faces carry
    /// it and the spring never chases them.
    private mutating func ride(leavingSlot: MapFaceSlot?, targetSlot: MapFaceSlot?) {
        let anchor: (now: CGPoint, before: CGPoint)?
        if to != nil, let targetSlot {
            anchor = (targetSlot.centre, target.centre)
        } else if let leavingSlot {
            anchor = (leavingSlot.centre, leaving.slot.centre)
        } else {
            anchor = nil
        }
        guard let anchor else { return }
        position.x += anchor.now.x - anchor.before.x
        position.y += anchor.now.y - anchor.before.y
    }

    /// Steps the spring by `elapsed`, in slices short enough to stay exact.
    private mutating func integrate(_ elapsed: Double) {
        guard elapsed > 0 else { return }
        let slices = max(1, Int((elapsed * 480).rounded(.up)))
        let slice = elapsed / Double(slices)
        let omega = Self.omega
        for _ in 0..<slices {
            var pull = CGVector(dx: -2 * omega * velocity.dx, dy: -2 * omega * velocity.dy)
            if fadingSince == nil {
                pull.dx += omega * omega * (target.centre.x - position.x)
                pull.dy += omega * omega * (target.centre.y - position.y)
            }
            velocity.dx += pull.dx * slice
            velocity.dy += pull.dy * slice
            position.x += velocity.dx * slice
            position.y += velocity.dy * slice
        }
    }

    /// Landed: on its face and all but still, its look settled — or run
    /// for too long.
    private func hasLanded(at now: CFTimeInterval) -> Bool {
        if now - started >= Self.longest { return true }
        let away = hypot(target.centre.x - position.x, target.centre.y - position.y)
        return away <= max(0.5, span * 0.005) && speed < 30 && abs(radius - target.inscribedRadius) < 0.5
    }

    // MARK: - Its look

    /// How quickly what a new target left over melts away.
    static let carryTime = 0.08
    /// How long it takes to fade out once its face is gone.
    static let fadeTime = 0.25

    /// How much it gathers in flight — to a quarter of its size, a spark
    /// (the owner on the device, 2026-12-07: smaller than half) — and how
    /// much its halo swells as it lands.
    static let gather = 0.75
    static let bloom = 0.1

    /// Its tail: as long as the way it ran in the last `tailTime` seconds,
    /// at most `longestTail` faces' radii; its tip a share of the head.
    static let tailTime = 0.05
    static let longestTail = 2.2
    static let tailTip = 0.3

    /// Where on its way the drop has its size back and starts to bloom, and
    /// where the bloom is over — before it has quite settled, so the new
    /// face takes over a halo at its own size.
    static let landing = 0.8
    static let landed = 0.98

    /// How gathered it is at `m`: 0 at the old face, 1 midway through its
    /// flight, 0 again once it is landing. Pure.
    static func flight(at m: Double) -> Double {
        guard m > 0, m < landing else { return 0 }
        return sin(.pi * m / landing)
    }

    /// How much it swells at `m`: nothing until it lands, a touch while it
    /// lands, nothing once landed. Pure.
    static func swell(at m: Double) -> Double {
        guard m > landing, m < landed else { return 0 }
        return bloom * sin(.pi * (m - landing) / (landed - landing))
    }

    /// How faint the light grows midway (the owner on the device,
    /// 2026-12-07): down to 55 % halfway along — calm, yet never so faint
    /// the eye loses it — bright again as it reaches its face, which seems
    /// to light up.
    static let dimming = 0.45

    /// How bright it is at `m`, along its way rather than in time — the
    /// spring brakes long, and halfway in time is nearly there. Pure.
    static func brightness(at m: Double) -> Double {
        1 - dimming * sin(.pi * min(max(m, 0), 1))
    }

    /// The faces' shapes the drop leaves and joins, like liquid (the owner
    /// on the device, 2026-12-07, over a square turning into a circle): the
    /// shape it leaves sinks away in `departTime` as the drop pulls out of
    /// it; its face's rises out of the drop from `arriving` of the way,
    /// whole by `arrived`.
    static let departTime = 0.12
    static let arriving = 0.6
    static let arrived = 0.95

    /// How much of its face's shape has risen at `m` (0 none, 1 whole). Pure.
    static func arrival(at m: Double) -> Double { smoothstep(arriving, arrived, m) }

    /// A shape gone: shrunk past nothing by the halo's reach, so no glow is
    /// left behind.
    static let gone = -Double(MapFaceHalo.fullReach)

    /// The radius of the shape it leaves at `now`, sinking.
    func leavingRadius(at now: CFTimeInterval) -> Double {
        Self.mix(leaving.radius, Self.gone, Self.smoothstep(0, Self.departTime, now - leaving.since))
    }

    /// The radius of its face's shape now, rising as it lands; gone while
    /// it fades.
    var arrivingRadius: Double {
        guard to != nil, fadingSince == nil else { return Self.gone }
        // The visible edge (#2792): a bare face's disc, not its outline;
        // from nothing, or from the target's pre-halo (#2906).
        return Self.mix(arrivalStart, target.visibleRadius, Self.arrival(at: progress))
    }

    /// How much the faces' shapes melt into the drop: their smooth union's
    /// reach, a share of the smaller face's radius.
    static let melt = 0.35

    /// The melt's reach now: the smaller face's share in flight, the face
    /// it joins' by the time it lands — what the resting halo melts by
    /// (`MapHaloHandoffUniforms.resting`), so the landing changes nothing.
    var meltReach: Double {
        let smaller = min(leaving.slot.radius, target.radius)
        return Self.melt * Self.mix(smaller, target.radius, Self.arrival(at: progress))
    }

    /// What the shader draws at `now`: the drop's head and tail, the shapes
    /// it leaves and joins, its brightness and pulse, and the quad round it.
    func uniforms(at now: CFTimeInterval, viewSize: CGSize) -> MapHaloHandoffUniforms {
        let speed = self.speed
        let back = speed > 1e-6 ? CGVector(dx: -velocity.dx / speed, dy: -velocity.dy / speed)
            : CGVector(dx: -1, dy: 0)
        let tailLength = min(speed * Self.tailTime, Self.longestTail * max(leaving.slot.radius, target.radius))
        let tip = CGPoint(x: position.x + back.dx * tailLength, y: position.y + back.dy * tailLength)
        let pad = max(leaving.slot.reach, target.reach) * (1 + Self.bloom) + Double(MapFaceHalo.fullReach) + 2
        let points = [leaving.slot.centre, target.centre, position, tip]
        let xs = points.map(\.x), ys = points.map(\.y)
        return MapHaloHandoffUniforms(
            bounds: SIMD4(
                Float((xs.min() ?? 0) - pad), Float((ys.min() ?? 0) - pad),
                Float((xs.max() ?? 0) + pad), Float((ys.max() ?? 0) + pad)
            ),
            head: SIMD4(Float(position.x), Float(position.y), Float(radius), Float(meltReach)),
            tail: SIMD4(Float(back.dx), Float(back.dy), Float(tailLength), Float(radius * Self.tailTip)),
            from: MapHaloShape(leaving.slot).shape(at: leavingRadius(at: now)),
            to: MapHaloShape(target).shape(at: arrivingRadius),
            view: SIMD4(Float(viewSize.width), Float(viewSize.height), Float(brightness), Float(level)),
            leaving: MapHaloShape(leaving.slot), joining: MapHaloShape(target),
            joiningGlow: joiningGlow
        )
    }

    /// The pre-halo's own look in the shape it joins (#2906): fully bright,
    /// its steady pulse settling to the landed halo's rest, its gradient
    /// about its centre on the scale of the head as it lands there — the
    /// pre-halo's at the release, the resting halo's at the landing. Zero:
    /// the drop's, as ever.
    private var joiningGlow: SIMD4<Float> {
        guard joinsOwnGlow else { return .zero }
        let landed = Self.arrival(at: progress)
        return SIMD4(1, MapPreHalo.quietLevel * Float(1 - landed), 1, Float(radius * landed))
    }

    /// A slot's corner in its radii, as the outline reads it: 1 the circle.
    static func cornerInRadii(_ slot: MapFaceSlot) -> Double { MapHaloShape(slot).corner }

    static func smoothstep(_ edge0: Double, _ edge1: Double, _ value: Double) -> Double {
        let unit = min(1, max(0, (value - edge0) / (edge1 - edge0)))
        return unit * unit * (3 - 2 * unit)
    }

    private static func mix(_ a: Double, _ b: Double, _ t: Double) -> Double { a + (b - a) * t }
}

/// The handoff's numbers, the MSL `HandoffUniforms`' twin (#2769).
struct MapHaloHandoffUniforms: Equatable {
    /// The quad it draws in: xy its top left, zw its bottom right, points.
    var bounds = SIMD4<Float>()
    /// The drop's head: xy its centre, z its radius (points); w how far the
    /// faces' shapes melt into it (points).
    var head = SIMD4<Float>()
    /// Its tail: xy which way it trails (a unit vector), z how long, w its
    /// tip's radius (points).
    var tail = SIMD4<Float>()
    /// The face's shape it leaves: xy its centre, z its radius (points,
    /// under 0 once gone), w its corner (its radii, 1 the circle).
    var from = SIMD4<Float>()
    /// The face's shape it joins, the same way.
    var to = SIMD4<Float>()
    /// xy: the view's size in points; z: how bright it is (0…1); w: the
    /// halo's pulse now (`MapFaceHalo.level`).
    var view = SIMD4<Float>()
    /// The mark's cut (#2792): x whether the face it leaves is shaped by it,
    /// y the face it joins (1 or 0, `MapFaceSlot.cutsHalo`); z the rim's
    /// width (points), w the screen's pixels per point — the cut's tips are
    /// measured as the faces' shader measures them.
    var cuts = SIMD4<Float>()
    /// The faces' sizes the cut is drawn at (points): x the outline of the
    /// face it leaves, y where it visibly ends; z, w the face it joins'.
    var outlines = SIMD4<Float>()
    /// The faces' shapes (#2785): x the width over the height of the face it
    /// leaves, y the face it joins' (1 a square or a circle); zw the
    /// gradient's axis, turning (#2831, `MapFaceHalo.axis`) — zero: today's
    /// diagonal.
    var aspects = SIMD4<Float>(1, 1, 0, 0)
    /// The shape it joins glowing at its own look (#2906, the swipe's
    /// target's pre-halo growing into the halo): x 1 when it does, y its
    /// pulse, z its brightness, w its gradient's radius about its own
    /// centre (points); zero: the drop's, as the rest.
    var joining = SIMD4<Float>()

    /// Until the frame says (`MapFacesScene.stepHandoff` sets it).
    static let defaultPixelsPerPoint = 3.0

    init(
        bounds: SIMD4<Float> = .zero, head: SIMD4<Float> = .zero, tail: SIMD4<Float> = .zero,
        from: SIMD4<Float> = .zero, to: SIMD4<Float> = .zero, view: SIMD4<Float> = .zero,
        cuts: SIMD4<Float> = .zero, outlines: SIMD4<Float> = .zero, aspects: SIMD4<Float> = SIMD4(1, 1, 0, 0),
        joining: SIMD4<Float> = .zero
    ) {
        self.bounds = bounds
        self.head = head
        self.tail = tail
        self.from = from
        self.to = to
        self.view = view
        self.cuts = cuts
        self.outlines = outlines
        self.aspects = aspects
        self.joining = joining
    }

    /// The same, the two faces' arrival shapes filling the cut and the sizes.
    init(
        bounds: SIMD4<Float>, head: SIMD4<Float>, tail: SIMD4<Float>, from fromShape: SIMD4<Float>,
        to toShape: SIMD4<Float>, view: SIMD4<Float>, leaving left: MapHaloShape, joining joined: MapHaloShape,
        joiningGlow: SIMD4<Float> = .zero
    ) {
        self.init(
            bounds: bounds, head: head, tail: tail, from: fromShape, to: toShape, view: view,
            cuts: SIMD4(left.cuts ? 1 : 0, joined.cuts ? 1 : 0, MapFaceRim.width, Float(Self.defaultPixelsPerPoint)),
            outlines: SIMD4(
                Float(left.outlineRadius), Float(left.visibleRadius),
                Float(joined.outlineRadius), Float(joined.visibleRadius)
            ),
            aspects: SIMD4(Float(left.aspect), Float(joined.aspect), 0, 0),
            joining: joiningGlow
        )
    }

    /// The halo AT REST on `face` (the owner on the device, 2026-12-08: the
    /// landing still jumped as the travelling halo handed over to the face's
    /// own). ONE component draws the halo, travelling or resting: at rest it
    /// is the same pass with no drop — the shape it joins whole, at the
    /// face's pulse `level` and `brightness` (its lift-off fade, #2773). The
    /// travelling halo lands on exactly this: the same shape, glow and pulse.
    static func resting(
        on face: MapHaloShape, level: Float, brightness: Float, viewSize: CGSize
    ) -> MapHaloHandoffUniforms {
        growing(on: face, inset: 0, growth: 1, level: level, brightness: brightness, viewSize: viewSize)
    }

    /// The halo on `face` growing out of the swipe's target's quiet
    /// pre-halo (#2906) where no drop travels (Reduce Motion, too far):
    /// its shape `inset` points inside the face's visible edge at `growth`
    /// 0 — the pre-halo itself, the landed drop's head not there yet — and
    /// the halo at rest at 1 (`resting`, to the bit).
    static func growing(
        on face: MapHaloShape, inset: Double, growth: Double, level: Float, brightness: Float, viewSize: CGSize
    ) -> MapHaloHandoffUniforms {
        let pad = face.reach * (1 + MapHaloHandoff.bloom) + Double(MapFaceHalo.fullReach) + 2
        let gone = Float(MapHaloHandoff.gone)
        let grown = min(max(growth, 0), 1)
        return MapHaloHandoffUniforms(
            bounds: SIMD4(
                Float(face.centre.x - pad), Float(face.centre.y - pad),
                Float(face.centre.x + pad), Float(face.centre.y + pad)
            ),
            // The drop as it landed: its head on the face, at the largest disc
            // the face holds (#2785), melted in by the face's reach — no tail.
            // Growing (#2906), the head grows from its centre with the shape,
            // and melts in with it: not there at all in the pre-halo.
            head: SIMD4(
                Float(face.centre.x), Float(face.centre.y), Float(face.inscribedRadius * grown),
                Float(MapHaloHandoff.melt * face.outlineRadius * grown)
            ),
            tail: SIMD4(-1, 0, 0, Float(face.inscribedRadius * grown * MapHaloHandoff.tailTip)),
            from: SIMD4(Float(face.centre.x), Float(face.centre.y), gone, 1),
            to: face.shape(at: face.visibleRadius - inset * (1 - grown)),
            view: SIMD4(Float(viewSize.width), Float(viewSize.height), brightness, level),
            leaving: MapHaloShape(centre: face.centre, outlineRadius: 0, visibleRadius: 0, corner: 1, cuts: false),
            joining: face
        )
    }
}

/// The shape the halo arrives at — and rests on — round a face (#2792, the
/// owner's idea, 2026-12-08: the halo's component is given the shape it
/// arrives at): a circle, a rounded square (`corner`, in radii) or either
/// LESS its badge's cut (`cuts`), measured to where the face visibly ends.
/// The travelling drop melts into it, the resting halo glows round it.
struct MapHaloShape: Equatable {
    /// Its centre; a resting halo leans off it while a swipe is read (#2803).
    var centre: CGPoint
    /// Its outline, and where the face visibly ends (points): a bare face's
    /// picture stops a rim inside its outline (`MapFaceSlot.visibleRadius`).
    let outlineRadius: Double
    let visibleRadius: Double
    /// Its corner in radii, as the outline reads it: 1 the circle.
    let corner: Double
    /// Whether it is its disc LESS its mark's cut (`MapFaceSlot.cutsHalo`).
    let cuts: Bool
    /// Its width over its height (#2785): a top face at its media's shape,
    /// its radii its square's. 1 a square or a circle.
    let aspect: Double

    init(
        centre: CGPoint, outlineRadius: Double, visibleRadius: Double, corner: Double, cuts: Bool,
        aspect: Double = 1
    ) {
        self.centre = centre
        self.outlineRadius = outlineRadius
        self.visibleRadius = visibleRadius
        self.corner = corner
        self.cuts = cuts
        self.aspect = aspect
    }

    init(_ slot: MapFaceSlot) {
        // The corner in its radii, as the outline reads it: a rectangle's on
        // its short side (#2785).
        let short = slot.inscribed(slot.radius)
        self.init(
            centre: slot.centre, outlineRadius: slot.radius, visibleRadius: slot.visibleRadius,
            corner: short > 0 ? min(max(slot.corner / short, 0), 1) : 1, cuts: slot.cutsHalo, aspect: slot.aspect
        )
    }

    /// The largest disc it holds, where it visibly ends (points): the
    /// landed drop's head (#2785).
    var inscribedRadius: Double {
        aspect == 1 ? visibleRadius : visibleRadius * min(aspect, 1 / aspect).squareRoot()
    }

    /// How far its outline reaches from its centre at most (points).
    var reach: Double {
        aspect == 1 ? outlineRadius : outlineRadius * max(aspect, 1 / aspect).squareRoot()
    }

    /// The shader's numbers for it at `radius` (points; under 0 gone): its
    /// centre, the radius, its corner.
    func shape(at radius: Double) -> SIMD4<Float> {
        SIMD4(Float(centre.x), Float(centre.y), Float(radius), Float(corner))
    }
}
