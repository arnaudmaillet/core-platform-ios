import CoreGraphics
import Foundation

// THE AIM'S CUE (#2982, r24, the owner's design 2026-12-16): while a finger
// aims a snapped swipe, nothing moves but the target, and three things say
// where the release goes and whether it will:
//
// 1. **A halo bridge** (`MapHaloBridge`, r26, the owner's design
//    2026-12-17; r24's stroke before it): the heard face's halo itself
//    flows out toward the target with the gesture's progress toward the
//    step (`MapStepScrub.commitProgress`) and joins the target's pre-halo:
//    joined, a release now steps; short of it, a release cancels.
// 2. **A pre-halo** on the target (`MapPreHalo`): the halo's own pass in a
//    quiet state round its shape — at the commit the travelling halo lands
//    on it and it gives way (#2906's pre-halo, back without its flag).
// 3. **The other satellites dim** a little, in place (`satelliteDim`).
//
// The haptics are the navigator's (`MapSnappedNavigator.scrub`): a tick at
// each target, a light impact as the bridge joins.

/// Every number of the aim's cue, in one place.
struct MapAimCueTuning: Equatable {
    /// The halo bridge's HOURGLASS (`MapHaloBridge`, r27, the owner's
    /// device 2026-12-17: r26's constant 6 pt neck read as « un tronc »;
    /// « une sorte de forme de sablier »): two drops pulling toward each
    /// other, one rooted in each face, joined at a waist. A root's radius is
    /// `rootFraction` of its face's half-extent across the bridge's axis
    /// (its facing side), at most `rootCap` (points); the waist is
    /// `waistFraction` of the smaller root, thinning with the gap between
    /// the faces (× `waistFalloff` / (`waistFalloff` + gap), points), never
    /// under `waistMin` (points) nor over the smaller root. `melt`, how far
    /// each root flows into its face's outline (points): no seam.
    var rootFraction = 0.35
    var rootCap = 24.0
    var waistFraction = 0.6
    var waistMin = 3.0
    var waistFalloff = 40.0
    var melt = 12.0
    /// Over what share of its reach the heard face's drop rises (its root
    /// and its waist grown from nothing).
    var flareGrowth = 0.5
    /// From what share of its reach the target's drop flares back toward it
    /// (its outline round its root melting in too), and how far round that
    /// root its outline joins (points, past the root's radius).
    var joinFrom = 0.7
    var joinSpread = 18.0
    /// How long the bridge takes, at most, to flow out over its whole reach
    /// toward the finger, and to retract on a cancel (seconds).
    var regrow = 0.12
    var retract = 0.15
    /// On a commit, over how much of the travelling drop's way to the
    /// target's root (points) the hourglass thins away: the drop lands on
    /// the target with nothing left of it.
    var landingThin = 24.0
    /// How long the pre-halo takes to show, and the cue to go on a cancel
    /// (seconds; the bridge's fade under Reduce Motion): quick.
    var fadeIn = 0.12
    var fadeOut = 0.15
    /// After a commit, how long the cue waits for the halo to set off
    /// before it goes (seconds): the step's focus lands a moment later.
    var releaseGrace = 0.15
    /// The pre-halo's steady pulse (`MapFaceHalo.level`, never beating) and
    /// how far inside the face's visible edge its shape is drawn (points):
    /// only the outer part of its glow shows past the face — a thin ring.
    var preHaloLevel: Float = 0.5
    var preHaloInset = 2.5
    /// The other satellites' opacity while a target is aimed, and how long
    /// they take to dim and to come back (seconds). None under Reduce
    /// Transparency: the halo bridge and the pre-halo say it.
    var satelliteDim = 0.7
    var dimFade = 0.15

    static let standard = MapAimCueTuning()
}

/// The aimed target's QUIET PRE-HALO (#2906, back in r24): the halo's own
/// component in a quiet state — a thin ring in its gradient round the
/// target's own shape (`MapHaloShape`), at a steady pulse. It comes up from
/// under the face (its shape rising from inside the edge), or fades in under
/// Reduce Motion. ONE at most: a new target takes it over where it is.
///
/// At a commit it stays on its face while the travelling halo heads there,
/// then fades under the landed halo (`release(commits:)`): the drop lands on
/// a face already ringed, no second light ever turning. Pure, stepped each
/// frame.
struct MapPreHalo: Equatable {
    /// The face it is round; nil, none (or gone).
    private(set) var id: String?
    /// How far up it is, 0 hidden … 1 quiet, linear in time.
    private(set) var progress: Double = 0
    /// Whether the swipe aims at it now.
    private(set) var isAimed = false
    /// Since a commit onto it (seconds): held while the halo heads there.
    private(set) var released: Double?

    /// The swipe aims at `target` now (nil: at nothing; it goes).
    mutating func aim(_ target: String?) {
        if let target {
            id = target
            released = nil
        }
        isAimed = target != nil
    }

    /// The finger lifted: a commit keeps it till the halo has landed.
    mutating func release(commits: Bool) {
        isAimed = false
        released = commits && id != nil && progress > 0 ? 0 : nil
    }

    /// One frame, `elapsed` seconds after the last; `haloArriving`, the
    /// travelling halo heads for its face.
    mutating func step(elapsed: Double, haloArriving: Bool, tuning: MapAimCueTuning) {
        let elapsed = max(0, min(elapsed, 0.1))
        if isAimed {
            progress = min(1, progress + elapsed / tuning.fadeIn)
            return
        }
        if let held = released, haloArriving || held < tuning.releaseGrace {
            released = held + elapsed
            return
        }
        released = nil
        progress = max(0, progress - elapsed / tuning.fadeOut)
        if progress == 0 { id = nil }
    }

    /// Its progress eased in and out.
    var eased: Double { progress * progress * (3 - 2 * progress) }

    /// Whether it shows now.
    var isShown: Bool { id != nil && progress > 0 }

    /// Whether it still has a way to go.
    var isMoving: Bool { isAimed ? progress < 1 : progress > 0 || released != nil }

    /// Its numbers for the halo's pass round `shape`: the halo at its very
    /// start (`MapHaloHandoffUniforms.growing`, growth 0), its shape rising
    /// from where no glow shows to `preHaloInset` inside the face's edge —
    /// under Reduce Motion there at once, fading in.
    func uniforms(
        on shape: MapHaloShape, reduceMotion: Bool, tuning: MapAimCueTuning, viewSize: CGSize
    ) -> MapHaloHandoffUniforms {
        let level = tuning.preHaloLevel
        let hidden = Double(MapFaceHalo.restReach + (MapFaceHalo.fullReach - MapFaceHalo.restReach) * level)
        let inset = reduceMotion ? tuning.preHaloInset : hidden + (tuning.preHaloInset - hidden) * eased
        return .growing(
            on: shape, inset: inset, growth: 0, level: level, brightness: reduceMotion ? Float(eased) : 1,
            viewSize: viewSize
        )
    }
}

/// The other satellites dimming while a target is aimed (#2982, r24): in
/// place, to `MapAimCueTuning.satelliteDim`, and back on a release. Pure,
/// stepped each frame; the scene applies it (`MapFacesModel.setVisualAlpha`).
struct MapAimDim: Equatable {
    /// How far dimmed, 0…1, linear in time.
    private(set) var share = 0.0
    /// Whether a target is aimed now.
    private(set) var isOn = false
    /// The faces it dims: the heard face's satellites but the target.
    private(set) var ids: Set<String> = []
    /// The faces the scene dimmed last frame.
    var applied: Set<String> = []

    /// A target aimed, the faces to dim `ids` (nil: none aimed; they come
    /// back).
    mutating func dim(_ ids: Set<String>?) {
        isOn = ids != nil
        if let ids { self.ids = ids }
    }

    mutating func step(elapsed: Double, tuning: MapAimCueTuning) {
        let elapsed = max(0, min(elapsed, 0.1))
        let rate = elapsed / max(tuning.dimFade, 0.01)
        share = isOn ? min(1, share + rate) : max(0, share - rate)
        if share == 0, !isOn { ids = [] }
    }

    /// The dimmed faces' opacity now.
    func alpha(tuning: MapAimCueTuning) -> Double { 1 - (1 - tuning.satelliteDim) * share }

    var isMoving: Bool { isOn ? share < 1 : share > 0 || !applied.isEmpty }
}

extension MapHaloShape {
    /// Where the ray from its centre toward `point` first leaves its edge
    /// (`edgeDistance`): marched in half points, then halved to under a
    /// thousandth of a point. Nil when `point` is on its centre or inside it.
    func edgePoint(
        toward point: CGPoint, pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> CGPoint? {
        let dx = Double(point.x - centre.x), dy = Double(point.y - centre.y)
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0.5 else { return nil }
        let originX = Double(centre.x), originY = Double(centre.y)
        func along(_ distance: Double) -> CGPoint {
            CGPoint(x: originX + dx / length * distance, y: originY + dy / length * distance)
        }
        func isOutside(_ distance: Double) -> Bool {
            edgeDistance(to: along(distance), pixelsPerPoint: pixelsPerPoint) >= 0
        }
        if isOutside(0) { return centre }
        var inside = 0.0, outside = 0.5
        while !isOutside(outside) {
            inside = outside
            outside += 0.5
            if outside > length { return nil }
        }
        for _ in 0..<12 {
            let middle = (inside + outside) / 2
            if isOutside(middle) { outside = middle } else { inside = middle }
        }
        return along(outside)
    }
}
