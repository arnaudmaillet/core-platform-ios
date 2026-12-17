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
/// drawn in the halo's own pass (`MapFacesShaders`' `bridgeGlow`,
/// `MapHaloHandoffUniforms.axis`).
///
/// ⚠️ A LIQUID NECK, CURVED ALL ALONG (r28, the owner's device 2026-12-17
/// on r27's hourglass of two cones: « la forme n'a pas une forme
/// organique/courbée »; r27 before it, on r26's constant neck: « un
/// tronc »): between the two outlines' nearest points, wide at each face,
/// a waist that thins with the gap, its flanks two concave arcs, melted into
/// both outlines (`Neck`, `MapHaloBridge+Neck.swift`).
///
/// - **Reach** (`reach`, 0…1): the heard face's drop reaches out toward the
///   target, its round tip past the target's edge at `joinFrom`; then it
///   joins, its waist sliding back and its far flank flaring into the
///   target, joined at 1 — exactly when a release steps (or the heard
///   face's drop alone reaches an off-screen target's edge thumbnail). It
///   follows the finger as it shrinks, and grows toward it no faster than
///   `regrow` a whole reach: a new target, a flick, a re-aim — it flows
///   out, it never jumps.
/// - **A cancel**: it retracts into the heard face in `retract` seconds;
///   under Reduce Motion it fades where it stands (`strength`).
/// - **A commit** hands it to the halo's travelling drop, which runs along
///   it to the target: the neck keeps only what lies ahead of the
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

    // MARK: - On the halo's pass

    /// `halo` — the heard face's halo, at rest or travelling — with the
    /// bridge from `start` (the heard face's edge) toward `end` (the
    /// target's edge, or the thumbnail's point); `heard`, the heard face's
    /// shape, and `target` the target's, where they are drawn (nil: off the
    /// screen). Its quad grows to hold it.
    func apply(
        to halo: inout MapHaloHandoffUniforms, start: CGPoint, end: CGPoint, heard: MapHaloShape,
        target: MapHaloShape?, pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint,
        tuning: MapAimCueTuning
    ) {
        guard isShown else { return }
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let gap = (wayX * wayX + wayY * wayY).squareRoot()
        guard gap > 1e-6 else { return }
        // In flight: how far along the axis the drop's head is.
        var head: Double?
        if run != nil {
            let headX = Double(halo.head.x) - Double(start.x), headY = Double(halo.head.y) - Double(start.y)
            head = (headX * wayX + headY * wayY) / gap
        }
        guard let neck = Self.neck(
            start: start, end: end, heard: heard, target: target, form: form(tuning: tuning), head: head,
            pixelsPerPoint: pixelsPerPoint, tuning: tuning
        ) else { return }
        halo.axis = SIMD4<Float>(neck.axis)
        halo.near = SIMD4<Float>(neck.near)
        halo.far = SIMD4<Float>(neck.far)
        halo.melts = SIMD4<Float>(neck.melts)
        if let target, neck.far.w > 0 {
            halo.joint = target.shape(at: target.visibleRadius - tuning.preHaloInset)
            halo.link = SIMD4(Float(target.aspect), 0, 0, Float(strength))
        } else {
            halo.joint = SIMD4<Float>()
            halo.link = SIMD4(1, 0, 0, Float(strength))
        }
        // The quad holds the neck, its melt and its glow — and, joined, the
        // target's outline round its root.
        let pad = neck.width + max(neck.melts.x, neck.melts.y, neck.far.w > 0 ? neck.melts.w : 0)
            + Double(MapFaceHalo.fullReach) + 4
        let lowX = neck.axis.x + neck.axis.z * neck.span.x, highX = neck.axis.x + neck.axis.z * neck.span.y
        let lowY = neck.axis.y + neck.axis.w * neck.span.x, highY = neck.axis.y + neck.axis.w * neck.span.y
        halo.bounds = SIMD4(
            min(halo.bounds.x, Float(min(lowX, highX) - pad)), min(halo.bounds.y, Float(min(lowY, highY) - pad)),
            max(halo.bounds.z, Float(max(lowX, highX) + pad)), max(halo.bounds.w, Float(max(lowY, highY) + pad))
        )
    }

    /// How far it has formed, from its reach: the heard face's drop reaches
    /// across till `joinFrom`, then joins the target.
    func form(tuning: MapAimCueTuning) -> Form {
        let join = (reach - tuning.joinFrom) / max(1 - tuning.joinFrom, 0.01)
        return Form(extend: min(reach / max(tuning.joinFrom, 0.01), 1), join: Self.smooth(join))
    }
}
