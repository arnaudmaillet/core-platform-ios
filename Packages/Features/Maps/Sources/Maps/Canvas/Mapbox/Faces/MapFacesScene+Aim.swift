import CoreGraphics
import QuartzCore
import UIKit

// The aim's cue on the faces (#2982, r24, `MapAimCue`): while a finger aims,
// the target wears the quiet pre-halo (`MapPreHalo`, up to full once a
// release now steps), the heard face's halo flows out to it on its own as it
// locks and joins it (`MapHaloBridge`, r26, r28), and
// the heard face's other satellites dim in place (`MapAimDim`). Nothing else
// moves: the target grows from its seat, never toward the heard face
// (`aimRoom`). At a commit the halo travels as ever: the drop runs along the
// bridge, then lands on the ringed target, whose pre-halo gives way; on a
// cancel the bridge retracts and the rest fades.

extension MapFacesScene {
    var aimTuning: MapAimCueTuning { .standard }

    /// What the finger aims at now: `target`, standing `onScreen` (it wears
    /// the pre-halo and the halo bridge runs to it) or off it (the bridge
    /// runs to `edge`, its thumbnail's point, in the view's points);
    /// `armed`, a release now steps (the pre-halo comes up to full). Nil:
    /// nothing — the cue goes.
    func setAim(target: String?, onScreen: Bool, edge: CGPoint?, armed: Bool) {
        guard let target else {
            preHalo.aim(nil)
            haloBridge.aim(nil)
            aimDim.dim(nil)
            return setNeedsFrame()
        }
        preHalo.aim(onScreen ? target : nil, armed: armed)
        haloBridge.aim(onScreen ? .face(target) : edge.map { .edge($0) })
        // The heard face's other satellites, in place; none under Reduce
        // Transparency.
        let others = (activeSatellites?.ids ?? []).subtracting([target])
        aimDim.dim(UIAccessibility.isReduceTransparencyEnabled ? [] : others)
        setNeedsFrame()
    }

    /// The finger lifted: a commit hands the cue to the halo's travel, a
    /// cancel fades it.
    func endAim(commits: Bool) {
        preHalo.release(commits: commits)
        haloBridge.release(from: haloID ?? topIDs.first, commits: commits)
        aimDim.dim(nil)
        setNeedsFrame()
    }

    /// One frame of the cue. A first frame after a rest counts as one
    /// display frame, not the rest.
    func stepAim(at now: CFTimeInterval) {
        let elapsed = aimStep == 0 || now - aimStep > 0.1 ? 1.0 / 60 : now - aimStep
        aimStep = now
        let tuning = aimTuning
        let arriving = preHalo.id.map { haloHandoff?.isHeading(to: $0) == true } ?? false
        preHalo.step(elapsed: elapsed, haloArriving: arriving, tuning: tuning)
        let heading = haloBridge.run.map { haloHandoff?.isHeading(to: $0.to) == true } ?? false
        haloBridge.step(elapsed: elapsed, dropHeading: heading, reduceMotion: model.reduceMotion, tuning: tuning)
        aimDim.step(elapsed: elapsed, tuning: tuning)
        let alpha = aimDim.alpha(tuning: tuning)
        let dimmed = alpha < 0.999 ? aimDim.ids : []
        for id in aimDim.applied.subtracting(dimmed) { model.setVisualAlpha(1, of: id) }
        for id in dimmed { model.setVisualAlpha(alpha, of: id) }
        aimDim.applied = dimmed
    }

    /// Whether the cue still moves.
    var aimIsMoving: Bool { preHalo.isMoving || haloBridge.isMoving || aimDim.isMoving }

    /// The room the aimed `id` keeps from the heard face's outline
    /// (`aimNudge`): a satellite its crown seat's gap — it grows from its
    /// seat outward, its edge by the heard face where the crown put it, the
    /// halo bridge across the same 8 pt (r26: r24's 18 pt slide is gone,
    /// the owner: nothing moves during the aim but the target's growth) —
    /// any other face the lens's gap.
    func aimRoom(of id: String) -> Double {
        let gap = PlacementLens.Rules.standard.gap
        guard activeSatellites?.ids.contains(id) == true else { return gap }
        return max(gap, model.placement.satelliteCrownGap)
    }

    /// The faces the halo lifts (#2814), and the pre-halo's: its face over
    /// its ring.
    func aimLift(
        _ lift: (belowHalo: [String], aboveHalo: [String])
    ) -> (belowHalo: [String], aboveHalo: [String]) {
        guard preHalo.isShown, let id = preHalo.id, !lift.aboveHalo.contains(id) else { return lift }
        return (lift.belowHalo.filter { $0 != id }, lift.aboveHalo + [id])
    }

    /// The pre-halo's pass round its face where it is drawn now; nil with
    /// none, or its face a dot.
    func preHaloUniforms(_ frame: MapFacesFrame) -> MapHaloHandoffUniforms? {
        guard !haloSuppressed, preHalo.isShown, let id = preHalo.id,
              let slot = model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot else { return nil }
        var uniforms = preHalo.uniforms(
            on: MapHaloShape(slot), reduceMotion: model.reduceMotion, tuning: aimTuning,
            viewSize: CGSize(width: frame.width, height: frame.height)
        )
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        return uniforms
    }

    /// The heard face's `halo` — at rest, or the committed step's drop in
    /// flight along the bridge — with the halo bridge, its ends on the faces
    /// where they are drawn now: from the heard face (the one a committed
    /// step leaves) to the target's edge, or to the thumbnail's point.
    /// Unchanged with none, or when the pass is another halo's (a drop
    /// heading elsewhere, a halo on another face).
    func bridged(_ halo: MapHaloHandoffUniforms, _ frame: MapFacesFrame) -> MapHaloHandoffUniforms {
        guard !haloSuppressed, haloBridge.isShown, let end = haloBridge.end,
              let fromID = haloBridge.run?.from ?? haloID ?? topIDs.first else { return halo }
        if let handoff = haloHandoff {
            guard let run = haloBridge.run, handoff.isHeading(to: run.to) else { return halo }
        } else if haloID != fromID {
            return halo
        }
        guard let fromSlot = model.slot(of: fromID, includingHidden: true, placing: { frame.placed($0) }),
              !fromSlot.isDot else { return halo }
        let from = MapHaloShape(fromSlot)
        let pixels = renderer.pixelsPerPoint
        var target: MapHaloShape?
        let ends: (start: CGPoint, end: CGPoint)?
        switch end {
        case .face(let id):
            guard let slot = model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot else { return halo }
            target = MapHaloShape(slot)
            ends = target.flatMap { MapHaloBridge.ends(from: from, to: $0, pixelsPerPoint: pixels) }
        case .edge(let point):
            ends = MapHaloBridge.ends(from: from, toward: point, pixelsPerPoint: pixels)
        }
        guard let ends else { return halo }
        var bridged = halo
        haloBridge.apply(
            to: &bridged, start: ends.start, end: ends.end, heard: from, target: target, pixelsPerPoint: pixels,
            tuning: aimTuning
        )
        return bridged
    }
}
