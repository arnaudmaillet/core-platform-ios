import CoreGraphics
import QuartzCore
import UIKit

// The aim's cue on the faces (#2982, r24, `MapAimCue`): while a finger aims,
// the target wears the quiet pre-halo (`MapPreHalo`), a bridge in the halo's
// gradient runs to it from the heard face and fills with the gesture
// (`MapAimBridge`), and the heard face's other satellites dim in place
// (`MapAimDim`). Nothing else moves: the target alone keeps the bridge's
// room from the heard face (`aimRoom`). At a commit the halo travels as
// ever: the drop runs along the bridge and erases it, then lands on the
// ringed target, whose pre-halo gives way; on a cancel all three fade.

extension MapFacesScene {
    var aimTuning: MapAimCueTuning { .standard }

    /// What the finger aims at now: `target`, standing `onScreen` (it wears
    /// the pre-halo and the bridge runs to it) or off it (the bridge runs to
    /// `edge`, its thumbnail's point, in the view's points), the bridge
    /// `fill` full. Nil: nothing — the cue fades.
    func setAim(target: String?, onScreen: Bool, edge: CGPoint?, fill: Double) {
        guard let target else {
            preHalo.aim(nil)
            aimBridge.aim(nil, fill: 0)
            aimDim.dim(nil)
            return setNeedsFrame()
        }
        preHalo.aim(onScreen ? target : nil)
        aimBridge.aim(onScreen ? .face(target) : edge.map { .edge($0) }, fill: fill)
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
        aimBridge.release(from: haloID ?? topIDs.first, commits: commits)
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
        let heading = aimBridge.run.map { haloHandoff?.isHeading(to: $0.to) == true } ?? false
        aimBridge.step(elapsed: elapsed, dropHeading: heading, tuning: tuning)
        aimDim.step(elapsed: elapsed, tuning: tuning)
        let alpha = aimDim.alpha(tuning: tuning)
        let dimmed = alpha < 0.999 ? aimDim.ids : []
        for id in aimDim.applied.subtracting(dimmed) { model.setVisualAlpha(1, of: id) }
        for id in dimmed { model.setVisualAlpha(alpha, of: id) }
        aimDim.applied = dimmed
    }

    /// Whether the cue still moves.
    var aimIsMoving: Bool { preHalo.isMoving || aimBridge.isMoving || aimDim.isMoving }

    /// The room the aimed `id` keeps from the heard face's outline
    /// (`aimNudge`): the lens's gap, grown to the bridge's room as its
    /// pre-halo comes up and back as it goes; the gap alone under Reduce
    /// Motion.
    func aimRoom(of id: String) -> Double {
        let gap = PlacementLens.Rules.standard.gap
        guard !model.reduceMotion, preHalo.id == id else { return gap }
        return gap + max(aimTuning.bridgeRoom - gap, 0) * preHalo.eased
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

    /// The bridge's pass, its ends on the faces where they are drawn now:
    /// from the heard face — the one a committed step leaves — to the
    /// target's edge, or to the thumbnail's point. Nil with none.
    func bridgeUniforms(_ frame: MapFacesFrame) -> MapAimBridgeUniforms? {
        guard !haloSuppressed, aimBridge.isShown, let end = aimBridge.end,
              let fromID = aimBridge.run?.from ?? haloID ?? topIDs.first,
              let fromSlot = model.slot(of: fromID, includingHidden: true, placing: { frame.placed($0) }),
              !fromSlot.isDot else { return nil }
        let from = MapHaloShape(fromSlot)
        let pixels = renderer.pixelsPerPoint
        let ends: (start: CGPoint, end: CGPoint)?
        switch end {
        case .face(let id):
            guard let slot = model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot else { return nil }
            ends = MapAimBridge.ends(from: from, to: MapHaloShape(slot), pixelsPerPoint: pixels)
        case .edge(let point):
            ends = MapAimBridge.ends(from: from, toward: point, pixelsPerPoint: pixels)
        }
        guard let ends else { return nil }
        let drop = aimBridge.run.flatMap { run in
            haloHandoff?.isHeading(to: run.to) == true ? haloHandoff?.position : nil
        }
        return aimBridge.uniforms(
            start: ends.start, end: ends.end, drop: drop, viewSize: CGSize(width: frame.width, height: frame.height),
            pixelsPerPoint: pixels, tuning: aimTuning
        )
    }
}
