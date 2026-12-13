import CoreGraphics
import QuartzCore

// The swipe's target on the faces (#2906, `-map-swipe-target`, the owner
// 2026-12-13: on a dense map the lifted target could not be told apart).
// While the finger is down the target wears a quiet pre-halo (`MapPreHalo`)
// and a dotted bridge (`MapAimBridge`) runs to it from the selection's halo
// — or to the edge light's arc for a target off the screen. At the release
// the halo takes the pre-halo over: the drop runs along the bridge and the
// ring grows into the turning halo (`handHalo`), or grows in place where no
// drop travels. Only one halo ever turns.

extension MapFacesScene {
    /// What the swipe aims at now: `target`, a face on the screen, wears the
    /// pre-halo and the bridge runs to it; else the bridge runs to `edge`,
    /// the arc's point (the view's points). Both nil: nothing — they fade.
    func setAim(target: MapSnappedPick.Candidate?, edge: CGPoint?) {
        preHalo.aim(target?.id)
        aimBridge.aim(target.map { .face($0.id, $0.centre) } ?? edge.map { .edge($0) })
        setNeedsFrame()
    }

    /// A released step's halo went from `previous` to `id` (`handHalo`):
    /// out of the target's pre-halo, `inset` inside its edge, the drop
    /// running along the bridge if it `travels`, else growing in place.
    func aimReleased(from previous: String?, to id: String?, travels: Bool, inset: Double?) {
        guard let id, let inset else { return }
        if travels, let previous {
            aimBridge.release(from: previous, to: id)
        } else {
            haloGrowth = MapHaloGrowth(id: id, inset: inset)
        }
    }

    /// One frame of the pre-halo, the bridge and the halo's growth. A first
    /// frame after a rest counts as one display frame, not the rest.
    func stepAim(at now: CFTimeInterval) {
        let elapsed = aimStep == 0 || now - aimStep > 0.1 ? 1.0 / 60 : now - aimStep
        aimStep = now
        preHalo.step(elapsed: elapsed)
        aimBridge.step(elapsed: elapsed, reduceMotion: model.reduceMotion)
        if var growth = haloGrowth {
            growth.step(elapsed: elapsed, reduceMotion: model.reduceMotion)
            haloGrowth = growth.isDone ? nil : growth
        }
    }

    /// Whether the pre-halo, the bridge or the growth still move.
    var aimIsMoving: Bool {
        preHalo.isMoving || aimBridge.isMoving(reduceMotion: model.reduceMotion) || haloGrowth != nil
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
    /// none, or on the face wearing the halo.
    func preHaloUniforms(_ frame: MapFacesFrame) -> MapHaloHandoffUniforms? {
        guard !haloSuppressed, preHalo.isShown, let id = preHalo.id, id != haloID,
              let slot = model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot else { return nil }
        let viewSize = CGSize(width: frame.width, height: frame.height)
        var uniforms = preHalo.uniforms(on: MapHaloShape(slot), viewSize: viewSize)
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        return uniforms
    }

    /// The bridge's pass, its ends on the faces where they are drawn now:
    /// from the selection's halo — the face a released step leaves — to the
    /// target's pre-halo, or to the arc's point. Nil with none.
    func bridgeUniforms(_ frame: MapFacesFrame) -> MapAimBridgeUniforms? {
        guard !haloSuppressed, aimBridge.isShown, let end = aimBridge.end,
              let fromID = aimBridge.run?.from ?? haloID,
              let fromSlot = model.slot(of: fromID, includingHidden: true, placing: { frame.placed($0) }),
              !fromSlot.isDot else { return nil }
        let from = MapHaloShape(fromSlot)
        let pixels = renderer.pixelsPerPoint
        let ends: (start: CGPoint, end: CGPoint)?
        switch end {
        case .face(let id, let point):
            if let slot = model.slot(of: id, placing: { frame.placed($0) }), !slot.isDot {
                ends = MapAimBridge.ends(from: from, to: MapHaloShape(slot), pixelsPerPoint: pixels)
            } else {
                ends = MapAimBridge.ends(from: from, toward: point, pixelsPerPoint: pixels)
            }
        case .edge(let point):
            ends = MapAimBridge.ends(from: from, toward: point, pixelsPerPoint: pixels)
        }
        guard let ends else { return nil }
        let drop = aimBridge.run == nil ? nil : haloHandoff?.position
        return aimBridge.uniforms(
            start: ends.start, end: ends.end, drop: drop, viewSize: CGSize(width: frame.width, height: frame.height),
            pixelsPerPoint: pixels
        )
    }
}
