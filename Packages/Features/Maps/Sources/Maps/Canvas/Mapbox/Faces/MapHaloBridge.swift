import CoreGraphics
import Foundation

/// The aim's HALO BRIDGE (#2982, r26, the owner's design 2026-12-17: « que
/// le halo fasse progressivement un pont entre le halo de l'annotation mère
/// et celui de l'annotation ciblée »; r24's 3 pt stroke before it): while a
/// finger aims, the heard face's halo itself flows out toward the target
/// with the gesture's progress toward the step
/// (`MapStepScrub.commitProgress`) and joins the target's pre-halo
/// (`MapPreHalo`) as it arrives: one halo round both, exactly when a release
/// now steps. Its glow, pulse and turning gradient are the halo's: it is
/// drawn in the halo's own pass (`MapFacesShaders`' `bridgeShape`,
/// `MapHaloHandoffUniforms.axis`).
///
/// ⚠️ AN HOURGLASS, NEVER A STICK (r27, the owner's device 2026-12-17: r26's
/// constant 6 pt neck read as « ce trait fin droit qui ressemble à un
/// tronc »; « une sorte de forme de sablier »): two liquid drops pulling
/// toward each other (`hourglass`) — each rooted inside its face, as wide as
/// a share of that face's facing side, narrowing to a waist at the gap's
/// middle that thins with the gap — melted into each other and into both
/// outlines.
///
/// - **Reach** (`reach`, 0…1): the heard face's drop rises and leans out
///   toward the target, its tip reaching the waist at 1; from `joinFrom` the
///   target's drop flares back toward it, meeting it at the waist at 1 —
///   exactly when a release steps (or the heard face's drop alone reaches an
///   off-screen target's edge thumbnail). It follows the finger as it
///   shrinks, and grows toward it no faster than `regrow` a whole reach: a
///   new target, a flick, a re-aim — it flows out, it never jumps.
/// - **A cancel**: it retracts into the heard face in `retract` seconds;
///   under Reduce Motion it fades where it stands (`strength`).
/// - **A commit** hands it to the halo's travelling drop, which runs along
///   it to the target: the hourglass keeps only what lies ahead of the
///   drop's head, thinning away over its last `landingThin`, and is gone
///   once the drop lands. With no drop (Reduce Motion, a target too far or
///   off the screen) it goes as on a cancel, once the step has had
///   `releaseGrace`.
///
/// Pure, stepped each frame: the scene places its ends from the faces where
/// they are drawn (`ends`) and sets it on the halo's pass (`apply`).
struct MapHaloBridge: Equatable {
    /// Where it goes: face `id` (its edge where it is drawn), or a point on
    /// the screen (the edge thumbnail of a target off it).
    enum End: Equatable {
        case face(String)
        case edge(CGPoint)
    }

    /// A committed step's run: the drop goes from face `from` to face `to`.
    struct Run: Equatable {
        let from: String
        let to: String
    }

    /// Where it goes, kept while it goes away.
    private(set) var end: End?
    /// The gesture's progress toward the step, 0…1.
    private(set) var fill = 0.0
    /// How far it reaches now, 0…1.
    private(set) var reach = 0.0
    /// How much of it shows, 0…1: 1 but under Reduce Motion's fade.
    private(set) var strength = 0.0
    /// Whether the swipe aims somewhere now.
    private(set) var isAimed = false
    /// The committed step's drop running along it, and since when (s).
    private(set) var run: Run?
    private(set) var released = 0.0
    /// Whether that drop has set off: once it has landed, the bridge goes.
    private(set) var dropRan = false

    /// The swipe aims at `end` now, `fill` of the way to the step (nil: at
    /// nothing; it goes). A new end grows from the heard face again.
    mutating func aim(_ end: End?, fill: Double) {
        isAimed = end != nil
        guard let end else { return }
        if end != self.end || run != nil { reach = 0 }
        self.end = end
        self.fill = min(max(fill, 0), 1)
        run = nil
    }

    /// The finger lifted: a commit from face `from` runs the drop along it;
    /// a cancel takes it back.
    mutating func release(from: String?, commits: Bool) {
        isAimed = false
        guard commits, let from, case .face(let to)? = end, isShown else { return }
        run = Run(from: from, to: to)
        released = 0
        dropRan = false
        fill = 1
    }

    /// One frame, `elapsed` seconds after the last; `dropHeading`, the
    /// travelling halo heads for its run's face.
    mutating func step(elapsed: Double, dropHeading: Bool, reduceMotion: Bool, tuning: MapAimCueTuning) {
        let elapsed = max(0, min(elapsed, 0.1))
        // The drop landed: the bridge it ran along is behind it.
        if run != nil, dropRan, !dropHeading {
            self = MapHaloBridge()
            return
        }
        if dropHeading { dropRan = true }
        if run != nil { released += elapsed }
        let holds = isAimed || (run != nil && (dropHeading || released < tuning.releaseGrace))
        if holds {
            // Following the finger; flowing out toward it, never jumping
            // (under Reduce Motion, following it alone).
            reach = reduceMotion ? fill : min(fill, reach + elapsed / max(tuning.regrow, 0.01))
            strength = 1
            return
        }
        // Going: retracting into the heard face, or fading in place.
        if reduceMotion {
            strength = max(0, strength - elapsed / max(tuning.fadeOut, 0.01))
        } else {
            reach = max(0, reach - elapsed / max(tuning.retract, 0.01))
        }
        if reach == 0 || strength == 0 { self = MapHaloBridge() }
    }

    /// Whether it shows now.
    var isShown: Bool { end != nil && reach > 0 && strength > 0 }

    /// Whether it still asks for frames.
    var isMoving: Bool { isAimed ? reach < fill : end != nil }

    // MARK: - Its ends

    /// Its ends between two faces: on `from`'s visible edge and `to`'s
    /// (`MapHaloShape.edgePoint`), on the line between their centres. Nil
    /// when the two overlap there.
    static func ends(
        from: MapHaloShape, to: MapHaloShape,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let start = from.edgePoint(toward: to.centre, pixelsPerPoint: pixelsPerPoint),
              let end = to.edgePoint(toward: from.centre, pixelsPerPoint: pixelsPerPoint),
              runsForward(start, end, from: from.centre, to: to.centre) else { return nil }
        return (start, end)
    }

    /// Its ends from `from`'s visible edge to `point`. Nil when `point` is
    /// inside it.
    static func ends(
        from: MapHaloShape, toward point: CGPoint,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let start = from.edgePoint(toward: point, pixelsPerPoint: pixelsPerPoint),
              runsForward(start, point, from: from.centre, to: point) else { return nil }
        return (start, point)
    }

    private static func runsForward(_ start: CGPoint, _ end: CGPoint, from: CGPoint, to: CGPoint) -> Bool {
        let wayX = Double(to.x - from.x), wayY = Double(to.y - from.y)
        return Double(end.x - start.x) * wayX + Double(end.y - start.y) * wayY > 0
    }

    // MARK: - Its hourglass

    /// The hourglass now (points), on the axis from the heard face's edge
    /// (0) toward the target's: two drops, each a root circle inside its
    /// face narrowing to a tip at the waist (`MapFacesShaders`'
    /// `bridgeDrop`), and how far they melt.
    struct Hourglass: Equatable {
        /// x the root's place on the axis, y its radius (0: none), z the
        /// tip's place, w its radius.
        var near = SIMD4<Double>()
        var far = SIMD4<Double>()
        /// Into the halo's shape, at the waist, into the target's shape, and
        /// how far round the far root the target's shape joins.
        var melts = SIMD4<Double>()
    }

    /// The hourglass across `gap` points from `heard` to `target` (nil: to
    /// an edge thumbnail, the heard face's drop alone, its tip there), on
    /// the unit way (`wayX`, `wayY`), `reach` of the way to the step; `head`,
    /// in flight, how far along the axis the travelling drop's head is: what
    /// lies behind it is gone, and it all thins away as it lands.
    ///
    /// The heard face's drop rises over the first `flareGrowth` of the reach,
    /// its tip running to the waist at the gap's middle by 1; the target's
    /// flares back from `joinFrom`, its tip meeting it there at 1 — joined
    /// exactly when a release steps.
    static func hourglass(
        gap: Double, wayX: Double, wayY: Double, heard: MapHaloShape, target: MapHaloShape?,
        reach: Double, head: Double?, tuning: MapAimCueTuning
    ) -> Hourglass {
        let heardRoot = rootRadius(heard, wayX: wayX, wayY: wayY, tuning: tuning)
        let targetRoot = target.map { rootRadius($0, wayX: wayX, wayY: wayY, tuning: tuning) } ?? 0
        let smaller = target == nil ? heardRoot : min(heardRoot, targetRoot)
        let thinned = tuning.waistFraction * smaller * tuning.waistFalloff / max(tuning.waistFalloff + gap, 1)
        let waist = min(max(thinned, tuning.waistMin), smaller)
        // Places on the axis: each root its radius inside its face, the
        // waist at the gap's middle (at an edge thumbnail, the whole way).
        let nearRoot = -heardRoot, farRoot = gap + targetRoot
        let middle = target == nil ? gap : gap / 2
        let grown = smooth(reach / max(tuning.flareGrowth, 0.01))
        let flaring = target == nil ? 0 : min(max((reach - tuning.joinFrom) / max(1 - tuning.joinFrom, 0.01), 0), 1)
        let joined = smooth(flaring)
        var near = SIMD4(nearRoot, heardRoot * grown, middle * min(max(reach, 0), 1), waist * grown)
        var far = SIMD4(farRoot, targetRoot * joined, gap - (gap - middle) * flaring, waist * joined)
        var thin = 1.0
        if let head {
            // In flight: each drop keeps only what lies ahead of the head,
            // its cross-section there its root.
            if head > nearRoot {
                let share = min((head - nearRoot) / max(middle - nearRoot, 1e-6), 1)
                near.x = min(head, middle)
                near.y = share >= 1 ? 0 : (heardRoot + (waist - heardRoot) * share) * grown
            }
            if head > far.z {
                let share = min((farRoot - head) / max(farRoot - middle, 1e-6), 1)
                far.z = min(head, farRoot)
                far.w = max(targetRoot + (waist - targetRoot) * share, 0) * joined
                if head >= farRoot { far.y = 0 }
            }
            thin = smooth((farRoot - head) / max(tuning.landingThin, 0.01))
        }
        near.y *= thin
        near.w = min(near.w * thin, near.y)
        far.y *= thin
        far.w = min(far.w * thin, far.y)
        let melts = SIMD4(
            tuning.melt * grown * thin, waist * grown * thin, tuning.melt * joined * thin,
            (tuning.joinSpread + targetRoot) * joined
        )
        return Hourglass(near: near, far: far, melts: melts)
    }

    /// A root's radius on `shape`: `rootFraction` of its half-extent across
    /// the axis — its rounded box's, so a disc's is its radius whatever the
    /// way —, at most `rootCap`.
    static func rootRadius(_ shape: MapHaloShape, wayX: Double, wayY: Double, tuning: MapAimCueTuning) -> Double {
        let root = shape.aspect.squareRoot()
        let halfWidth = shape.visibleRadius * root, halfHeight = shape.visibleRadius / root
        let corner = shape.corner * min(halfWidth, halfHeight)
        let across = halfWidth * abs(wayY) + halfHeight * abs(wayX) - corner * (abs(wayX) + abs(wayY) - 1)
        return min(tuning.rootFraction * max(across, 0), tuning.rootCap)
    }

    // MARK: - On the halo's pass

    /// `halo` — the heard face's halo, at rest or travelling — with the
    /// bridge from `start` (the heard face's edge) toward `end` (the
    /// target's edge, or the thumbnail's point); `heard`, the heard face's
    /// shape, and `target` the target's, where they are drawn (nil: off the
    /// screen). Its quad grows to hold it.
    func apply(
        to halo: inout MapHaloHandoffUniforms, start: CGPoint, end: CGPoint, heard: MapHaloShape,
        target: MapHaloShape?, tuning: MapAimCueTuning
    ) {
        guard isShown else { return }
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let gap = (wayX * wayX + wayY * wayY).squareRoot()
        guard gap > 1e-6 else { return }
        let unitX = wayX / gap, unitY = wayY / gap
        let head = run == nil ? nil
            : (Double(halo.head.x) - Double(start.x)) * unitX + (Double(halo.head.y) - Double(start.y)) * unitY
        let glass = Self.hourglass(
            gap: gap, wayX: unitX, wayY: unitY, heard: heard, target: target, reach: reach, head: head,
            tuning: tuning
        )
        halo.axis = SIMD4(Float(start.x), Float(start.y), Float(unitX), Float(unitY))
        halo.near = SIMD4<Float>(glass.near)
        halo.far = SIMD4<Float>(glass.far)
        halo.melts = SIMD4<Float>(glass.melts)
        if let target, glass.melts.w > 0 {
            halo.joint = target.shape(at: target.visibleRadius - tuning.preHaloInset)
            halo.link = SIMD4(Float(target.aspect), 0, 0, Float(strength))
        } else {
            halo.joint = SIMD4<Float>()
            halo.link = SIMD4(1, 0, 0, Float(strength))
        }
        // The quad holds both drops, their melt and their glow.
        let pad = max(glass.near.y, glass.far.y) + max(glass.melts.x, glass.melts.z, glass.melts.w)
            + Double(MapFaceHalo.fullReach) + 4
        let lowAlong = min(glass.near.x, glass.far.z), highAlong = max(glass.near.z, glass.far.x)
        let lowX = Double(start.x) + unitX * lowAlong, highX = Double(start.x) + unitX * highAlong
        let lowY = Double(start.y) + unitY * lowAlong, highY = Double(start.y) + unitY * highAlong
        halo.bounds = SIMD4(
            min(halo.bounds.x, Float(min(lowX, highX) - pad)), min(halo.bounds.y, Float(min(lowY, highY) - pad)),
            max(halo.bounds.z, Float(max(lowX, highX) + pad)), max(halo.bounds.w, Float(max(lowY, highY) + pad))
        )
    }

    private static func smooth(_ value: Double) -> Double {
        let unit = min(max(value, 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}
