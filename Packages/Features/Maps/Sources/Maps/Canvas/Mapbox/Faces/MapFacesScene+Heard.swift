import CoreVideo
import QuartzCore

// The halo and the heard face on the faces (#2769). The largest of the top
// three, whatever its post, wears a halo pulsing at a slow, steady beat (the
// owner's picks, 2026-12-07: over equaliser bars and a ring; then on every
// kind of post, apart from the sound); when the largest changes the halo
// travels to the new one (`MapHaloHandoff`). When that face has a sound, it
// is the heard face too: its clip's live picture takes its sheet's place
// once a frame is decoded, so the swap shows no jump. The map draws at the
// clip's rate meanwhile, at the halo's breath's with a halo alone, and back
// at the sheets' (or nothing) after.

extension MapFacesScene {
    /// The pace the map draws at while a face is heard: the clip's.
    static let heardPace: Float = 30
    /// The pace with a halo alone: enough for a breath of 3.5 s.
    static let haloPace: Float = 20

    /// `id` is heard now (nil: none): it shows its clip's live picture from
    /// its first frame (`heardFrame`) — picture and sound start together.
    func setHeard(_ id: String?) {
        guard id != heardID else { return }
        heardID = id
        renderer.live.setFrame(nil)
        setLiveFlag(id, false)
        setNeedsFrame()
    }

    /// `id` wears the halo now (nil: none) — the largest of the three. From
    /// another face, the halo travels over first and `id` wears it when it
    /// lands; a new face mid-flight turns it there, and none (or one it
    /// cannot reach) fades it out — then `id` wears it in place.
    func setHaloFace(_ id: String?) {
        guard id != haloID else { return }
        let previous = haloID
        let level = heardHalo.level
        haloID = id
        heardHalo.reset()
        renderer.haloLevel = heardHalo.level
        heardHaloStep = 0
        handHalo(from: previous, to: id, level: level)
        setHaloFlag(haloHandoff?.isHeading(to: id) == true ? nil : id)
        setNeedsFrame()
    }

    /// The halo's way from `previous` to `id` (the last frame's places): a
    /// handoff in flight turns to `id` or fades out; otherwise one starts,
    /// if it travels.
    private func handHalo(from previous: String?, to id: String?, level: Float) {
        guard let frame = lastFrame else {
            haloHandoff = nil
            return
        }
        let viewSize = CGSize(width: frame.width, height: frame.height)
        let now = CACurrentMediaTime()
        if var handoff = haloHandoff {
            let turned = id.map {
                handoff.retarget(to: $0, slot: place($0, in: frame), viewSize: viewSize, now: now)
            } ?? false
            if !turned { handoff.fade(at: now) }
            haloHandoff = handoff
            return
        }
        guard let previous, let id else { return }
        haloHandoff = MapHaloHandoff.begin(
            from: (previous, place(previous, in: frame)), to: (id, place(id, in: frame)), level: level,
            reduceMotion: model.reduceMotion, viewSize: viewSize, now: now
        )
    }

    /// Face `id` where `frame` draws it, if it is on the screen.
    private func place(_ id: String, in frame: MapFacesFrame) -> MapFaceSlot? {
        guard let slot = model.slot(of: id, placing: { frame.placed($0) }),
              CGRect(x: 0, y: 0, width: frame.width, height: frame.height).contains(slot.centre) else { return nil }
        return slot
    }

    /// One frame of the handoff: what the shader draws, or nil — and once it
    /// lands, its face wears its halo; once it has faded out, it is gone.
    func stepHandoff(_ frame: MapFacesFrame, at now: CFTimeInterval) -> MapHaloHandoffUniforms? {
        guard var handoff = haloHandoff else { return nil }
        let outcome = handoff.step(
            at: now, leavingSlot: place(handoff.leaving.id, in: frame),
            targetSlot: handoff.to.flatMap { place($0, in: frame) },
            viewSize: CGSize(width: frame.width, height: frame.height)
        )
        switch outcome {
        case .draw(var uniforms):
            haloHandoff = handoff
            uniforms.cuts.w = Float(renderer.pixelsPerPoint)
            return uniforms
        case .landed(let id):
            haloHandoff = nil
            if id == haloID { setHaloFlag(id) }
            return nil
        case .vanished:
            haloHandoff = nil
            return nil
        }
    }

    /// The heard clip's latest frame, for face `id`: the face turns live
    /// with the first one the shader can draw.
    func heardFrame(_ buffer: CVPixelBuffer, for id: String) {
        guard id == heardID else { return }
        let wasDrawn = renderer.live.canDraw
        renderer.live.setFrame(buffer)
        if renderer.live.frameCount == 1, MapboxCanvas.logsTopThree {
            let type = CVPixelBufferGetPixelFormatType(buffer)
            let bytes = (0..<4).reversed().map { UInt8((type >> ($0 * 8)) & 0xFF) }
            let code = String(bytes: bytes, encoding: .ascii) ?? "?"
            print("MAPFACES heard frame format=\(code) planes=\(CVPixelBufferGetPlaneCount(buffer)) "
                + "size=\(CVPixelBufferGetWidth(buffer))x\(CVPixelBufferGetHeight(buffer)) "
                + "converted=\(renderer.live.isConverted ? 1 : 0) drawable=\(renderer.live.canDraw ? 1 : 0) "
                + "bound=\(renderer.live.bind() == nil ? 0 : 1)")
        }
        if !wasDrawn, renderer.live.canDraw {
            setLiveFlag(id, true)
            setNeedsFrame()
        }
    }

    /// One frame's step of the halo's breath: steady, whatever the sound.
    func stepHalo(at now: CFTimeInterval) {
        let wasGone = haloFade.progress < 0.05
        haloFade.step(shown: haloIsShown, elapsed: haloFadeStep == 0 ? 0 : now - haloFadeStep)
        haloFadeStep = now
        renderer.haloFade = haloFade.value
        // Back from gone, the breath starts at its cycle's start (the owner
        // 2026-12-08), not where it was when the face lifted off.
        if wasGone, haloFade.progress > 0 {
            heardHalo.reset()
            heardHaloStep = 0
            renderer.haloLevel = heardHalo.level
        }
        // In flight the drop carries the old pulse down to rest; the face's
        // own beat starts from rest once it lands (#2792), where the drop
        // left it — one pulse, no jump.
        guard haloID != nil, haloHandoff?.isHeading(to: haloID) != true else { return }
        heardHalo.step(heard: true, elapsed: heardHaloStep == 0 ? 0 : now - heardHaloStep)
        heardHaloStep = now
        renderer.haloLevel = heardHalo.level
    }

    /// The halo at rest on its face (#2792): the same pass as the travelling
    /// halo, so the landing hands nothing over (`MapHaloHandoffUniforms
    /// .resting`); faded with the face's lift-off (#2773). Nil while the halo
    /// travels, with no halo, or with its face off the screen.
    func restingHalo(_ frame: MapFacesFrame) -> MapHaloHandoffUniforms? {
        guard haloHandoff == nil, let haloID, haloFade.value > 0.002,
              let slot = model.slot(of: haloID, includingHidden: true, placing: { frame.placed($0) }),
              !slot.isDot else { return nil }
        var uniforms = MapHaloHandoffUniforms.resting(
            on: MapHaloShape(slot), level: heardHalo.level, brightness: haloFade.value,
            viewSize: CGSize(width: frame.width, height: frame.height)
        )
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        return uniforms
    }

    /// Whether the halo's face is on the map, not lifted off into a flight
    /// (its twin flying in its place, #2773).
    var haloIsShown: Bool {
        guard let haloID else { return true }
        return model.records[haloID]?.isConcealed != true
    }

    /// Whether the heard face shows its live picture now. Tests and the HUD.
    var heardIsLive: Bool {
        guard let heardID else { return false }
        return model.records[heardID]?.isLive == true
    }
}
