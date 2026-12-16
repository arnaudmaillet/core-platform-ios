import CoreGraphics
import Foundation

/// The aim's HALO BRIDGE (#2982, r26, the owner's design 2026-12-17: « que
/// le halo fasse progressivement un pont entre le halo de l'annotation mère
/// et celui de l'annotation ciblée »; r24's 3 pt stroke before it): while a
/// finger aims, the heard face's halo itself flows out toward the target —
/// its shape grows a neck, melted into it like liquid, reaching across with
/// the gesture's progress toward the step (`MapStepScrub.commitProgress`),
/// and joins the target's pre-halo (`MapPreHalo`) as it arrives: one halo
/// round both, exactly when a release now steps. Its glow, pulse and turning
/// gradient are the halo's: it is drawn in the halo's own pass
/// (`MapFacesShaders`' `bridgeShape`, `MapHaloHandoffUniforms.neck`).
///
/// - **Reach** (`reach`, 0…1): the neck's end runs from the heard face's
///   visible edge to `MapAimCueTuning.joinDepth` inside the target's, on the
///   line between them (or to an off-screen target's edge thumbnail) — at 1
///   exactly when a release steps. It thickens over its first
///   `neckGrowth`, and the target's shape melts in over its last part
///   (`joinFrom`). It follows the finger as it shrinks, and grows toward it
///   no faster than `regrow` a whole reach: a new target, a flick, a
///   re-aim — the neck flows out, it never jumps.
/// - **A cancel**: the neck retracts into the heard face in `retract`
///   seconds; under Reduce Motion it fades where it stands (`strength`).
/// - **A commit** hands it to the halo's travelling drop: the neck stays at
///   full reach, rooted at the drop's head, which runs along it to the
///   target — the neck shortening ahead of it, thinning away over the
///   drop's last `landingThin` — and is gone once the drop lands. With no drop (Reduce Motion, a target too far or off the
///   screen) it goes as on a cancel, once the step has had `releaseGrace`.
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
    /// How far the neck reaches now, 0…1.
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

    // MARK: - On the halo's pass

    /// `halo` — the heard face's halo, at rest or travelling — with the
    /// bridge from `start` (the heard face's edge) toward `end` (the
    /// target's edge, or the thumbnail's point); `target`, the target's
    /// shape where it is drawn (nil: off the screen). Its quad grows to hold
    /// it.
    func apply(
        to halo: inout MapHaloHandoffUniforms, start: CGPoint, end: CGPoint, target: MapHaloShape?,
        tuning: MapAimCueTuning
    ) {
        guard isShown else { return }
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let length = max((wayX * wayX + wayY * wayY).squareRoot(), 1e-6)
        // Into the target, under its face, so the neck meets its pre-halo.
        let depth = target == nil ? 0 : tuning.joinDepth
        let span = length + depth
        let tipX = Double(start.x) + wayX / length * span * reach
        let tipY = Double(start.y) + wayY / length * span * reach
        // In flight, the neck thins away as the drop's head nears its end:
        // it lands on a face with nothing left to snap off.
        var grown = Self.smooth(reach / max(tuning.neckGrowth, 0.01))
        if run != nil {
            let left = hypot(Double(halo.head.x) - tipX, Double(halo.head.y) - tipY)
            grown *= Self.smooth(left / max(tuning.landingThin, 0.01))
        }
        halo.neck = SIMD4(
            Float(tipX), Float(tipY), Float(tuning.neckRadius * grown), Float(tuning.rootMelt * grown)
        )
        var spread = 0.0
        if let target {
            let joined = grown * Self.smooth((reach - tuning.joinFrom) / max(1 - tuning.joinFrom, 0.01))
            spread = tuning.joinSpread * joined
            halo.joint = target.shape(at: joined > 0 ? target.visibleRadius - tuning.preHaloInset : 0)
            halo.link = SIMD4(Float(target.aspect), Float(tuning.joinMelt * joined), Float(spread), Float(strength))
        } else {
            halo.link = SIMD4(1, 0, 0, Float(strength))
        }
        // The quad holds the neck's end, its melt and its glow.
        let pad = Float(max(tuning.neckRadius + tuning.rootMelt, spread + tuning.joinMelt))
            + MapFaceHalo.fullReach + 4
        halo.bounds = SIMD4(
            min(halo.bounds.x, Float(tipX) - pad), min(halo.bounds.y, Float(tipY) - pad),
            max(halo.bounds.z, Float(tipX) + pad), max(halo.bounds.w, Float(tipY) + pad)
        )
    }

    private static func smooth(_ value: Double) -> Double {
        let unit = min(max(value, 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}
