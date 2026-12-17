import CoreGraphics
import Foundation

/// The aim's HALO BRIDGE (#2982, r26, the owner's design 2026-12-17: « que
/// le halo fasse progressivement un pont entre le halo de l'annotation mère
/// et celui de l'annotation ciblée »; r24's 3 pt stroke before it): while a
/// finger aims, the heard face's halo itself flows out to the target and
/// joins its pre-halo (`MapPreHalo`): one halo round both. Its glow, pulse
/// and turning gradient are the halo's: it is drawn in the halo's own pass
/// (`MapFacesShaders`' `bridgeGlow`, `MapHaloHandoffUniforms.axis`).
///
/// ⚠️ A LIQUID NECK, CURVED ALL ALONG (r28, the owner's device 2026-12-17
/// on r27's hourglass of two cones: « la forme n'a pas une forme
/// organique/courbée »; r27 before it, on r26's constant neck: « un
/// tronc »): between the two outlines' nearest points, wide at each face,
/// a waist that thins with the gap, its flanks two concave arcs, melted into
/// both outlines (`Neck`, `MapHaloBridge+Neck.swift`).
///
/// ⚠️ IT FORMS ON ITS OWN AT THE LOCK, NOT WITH THE FINGER (r28, the owner
/// 2026-12-17: « ne pas le lier au scroll, juste d'animer/faire le lien au
/// swipe dès la première vibration »; r26–r27 grew it with the gesture's
/// progress toward the step):
///
/// - **The lock** (a target aimed, its tick): it forms by itself over
///   `formDuration`, eased out — the heard face's drop reaches across, then
///   joins, its waist swelling a little as it does (`joinSwell`), a
///   liquid's overshoot — wherever the finger is.
/// - **Another target** mid-gesture: it retracts into the heard face in
///   `switchRetract`, then forms toward the new one.
/// - **A cancel**: it retracts into the heard face in `retract` seconds.
/// - **A commit** hands it to the halo's travelling drop, which runs along
///   it to the target: the neck keeps only what lies ahead of the drop's
///   head, thinning away over its last `landingThin`, and is gone once the
///   drop lands. With no drop (Reduce Motion, a target too far or off the
///   screen) it goes as on a cancel, once the step has had `releaseGrace`.
/// - **Reduce Motion**: it fades in formed (`fadeIn`), never growing, and
///   fades out on a cancel or a change of target (`strength`).
///
/// Whether a release now steps is no longer its to say: the light impact
/// at the threshold and the target's pre-halo coming up to full say it
/// (`MapPreHalo.armed`).
///
/// Pure, stepped each frame: the scene places its ends from the faces where
/// they are drawn (`ends`) and sets it on the halo's pass (`apply`).
struct MapHaloBridge: Equatable {
    /// Where it goes: face `id` (its edge where it is drawn), or a point on
    /// the screen (the edge thumbnail of a target off it).
    enum End: Equatable {
        case face(String)
        case edge(CGPoint)

        var isEdge: Bool {
            if case .edge = self { return true }
            return false
        }
    }

    /// A committed step's run: the drop goes from face `from` to face `to`.
    struct Run: Equatable {
        let from: String
        let to: String
    }

    /// Where it goes now — kept while it goes away — and where the swipe
    /// aims (nil: nowhere): another end waits for it to retract first.
    private(set) var end: End?
    private(set) var next: End?
    /// How far through its forming it is, 0…1, linear in time.
    private(set) var formed = 0.0
    /// How much of its join's swell shows, 0…1: gone as it retracts.
    private(set) var swell = 0.0
    /// How much of it shows, 0…1: 1 but under Reduce Motion's fades.
    private(set) var strength = 0.0
    /// Whether the swipe aims somewhere now.
    private(set) var isAimed = false
    /// The committed step's drop running along it, and since when (s).
    private(set) var run: Run?
    private(set) var released = 0.0
    /// Whether that drop has set off: once it has landed, the bridge goes.
    private(set) var dropRan = false

    /// The swipe aims at `end` now (nil: at nothing; it goes). The first
    /// end forms at once; another waits for this one to retract. An edge
    /// thumbnail's point moving is the same end, followed in place.
    mutating func aim(_ end: End?) {
        if end != nil, run != nil { self = MapHaloBridge() }
        isAimed = end != nil
        next = end
        guard let end else { return }
        if self.end == nil { formed = 0 }
        if self.end == nil || (self.end?.isEdge == true && end.isEdge) { self.end = end }
    }

    /// The finger lifted: a commit from face `from` to the face it is
    /// formed toward runs the drop along it; a cancel takes it back.
    mutating func release(from: String?, commits: Bool) {
        let aimed = next
        isAimed = false
        next = nil
        guard commits, let from, case .face(let to)? = end, end == aimed, isShown else { return }
        run = Run(from: from, to: to)
        released = 0
        dropRan = false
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
        if run != nil, dropHeading || released < tuning.releaseGrace {
            return form(elapsed: elapsed, reduceMotion: reduceMotion, tuning: tuning)
        }
        if isAimed, let next {
            guard end != next else { return form(elapsed: elapsed, reduceMotion: reduceMotion, tuning: tuning) }
            // Another target: this one retracts (fades) first, quickly.
            if go(by: elapsed / max(tuning.switchRetract, 0.01), reduceMotion: reduceMotion) {
                end = next
                formed = 0
                strength = 0
            }
            return
        }
        // Going: retracting into the heard face, or fading in place.
        let rate = elapsed / max(reduceMotion ? tuning.fadeOut : tuning.retract, 0.01)
        if go(by: rate, reduceMotion: reduceMotion) { self = MapHaloBridge() }
    }

    /// Forming toward its end, on its own: in time, eased by `shape`; under
    /// Reduce Motion formed at once, fading in.
    private mutating func form(elapsed: Double, reduceMotion: Bool, tuning: MapAimCueTuning) {
        if reduceMotion {
            formed = 1
            strength = min(1, strength + elapsed / max(tuning.fadeIn, 0.01))
        } else {
            formed = min(1, formed + elapsed / max(tuning.formDuration, 0.01))
            strength = 1
            swell = 1
        }
    }

    /// Going by `rate` (a share of the whole way): retracting (its swell
    /// gone at once, quicker than the rest), or fading under Reduce Motion.
    /// True once gone.
    private mutating func go(by rate: Double, reduceMotion: Bool) -> Bool {
        if reduceMotion {
            strength = max(0, strength - rate)
            return strength == 0
        }
        swell = max(0, swell - rate * 3)
        formed = max(0, formed - rate)
        return formed == 0
    }

    /// Whether it shows now.
    var isShown: Bool { end != nil && formed > 0 && strength > 0 }

    /// Whether it still asks for frames.
    var isMoving: Bool {
        if run != nil || !isAimed { return end != nil }
        return end != next || formed < 1 || strength < 1
    }

    /// Its shape now (`Form.at`).
    func form(tuning: MapAimCueTuning) -> Form {
        Form.at(formed, swelling: swell, toEdge: end?.isEdge == true, tuning: tuning)
    }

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
}
