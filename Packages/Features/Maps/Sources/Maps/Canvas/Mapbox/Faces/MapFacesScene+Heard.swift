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
        refreshLiveOwner()
    }

    /// `id`'s sharp cover (#2811, nil: none): drawn on that face through the
    /// live path till the heard clip's first frame takes over.
    func setStill(_ buffer: CVPixelBuffer?, for id: String?) {
        stillID = buffer == nil ? nil : id
        renderer.live.setStill(buffer)
        refreshLiveOwner()
    }

    /// The face the live path draws on: the heard one once its clip has a
    /// frame, else the one whose sharp cover it holds; none when it can draw
    /// neither.
    func refreshLiveOwner() {
        let owner = renderer.live.frame != nil ? heardID : stillID
        setLiveFlag(owner, owner != nil && renderer.live.canDraw)
        setNeedsFrame()
    }

    /// `id` wears the halo now (nil: none) — the largest of the three. From
    /// another face, the halo travels over first and `id` wears it when it
    /// lands; a new face mid-flight turns it there, and none (or one it
    /// cannot reach) fades it out — then `id` wears it in place.
    func setHaloFace(_ id: String?) {
        guard id != haloID else { return }
        haloRidesEntry = false
        haloLanding = nil
        haloGrowth = nil
        let previous = haloID
        let level = heardHalo.level
        haloID = id
        heardHalo.reset()
        renderer.haloLevel = heardHalo.level
        heardHaloStep = 0
        // The MVP (#2922): the drop of light answers the viewer's own step
        // only; any other change cross-fades in place.
        let travels = !Self.haloStill || haloTravelsNext
        haloTravelsNext = false
        if travels {
            handHalo(from: previous, to: id, level: level)
        } else {
            fadeHalo(from: previous, to: id, level: level)
        }
        setHaloFlag(haloHandoff?.isHeading(to: id) == true ? nil : id)
        setNeedsFrame()
    }

    /// A reach's landing (#2803): the halo travels from the old face to
    /// `id` as on a step, but sets off with `id`'s first frame (`id` may not
    /// be placed yet) — the drop flies while the face grows, and lands as
    /// its size settles (the drop lands on the face's growing shape): they
    /// start and end together (the owner 2026-12-09: it set off from the old
    /// face once the new one had grown, then — riding the face with no
    /// drop — it did not travel at all). Where the drop cannot travel (the
    /// old face off the screen, too far, Reduce Motion), the halo rides the
    /// face's entrance in place: its size and brightness grow with it.
    func landHalo(on id: String) {
        guard id != haloID else { return }
        let previous = haloHandoff == nil ? haloID : nil
        haloHandoff = nil
        haloID = id
        haloRidesEntry = false
        haloGrowth = nil
        heardHalo.reset()
        renderer.haloLevel = heardHalo.level
        heardHaloStep = 0
        haloLanding = HaloLanding(from: previous)
        setHaloFlag(nil)
        setNeedsFrame()
    }

    /// The landing's first frame with its face drawn: the drop sets off from
    /// the old face, else the halo rides the face's entrance. Nothing till
    /// then.
    private func startLanding(_ frame: MapFacesFrame, at now: CFTimeInterval) {
        guard let landing = haloLanding, let id = haloID, let slot = place(id, in: frame) else { return }
        haloLanding = nil
        haloFade.show()
        if let from = landing.from, let handoff = MapHaloHandoff.begin(
            from: (from, place(from, in: frame)), to: (id, slot), level: heardHalo.level,
            reduceMotion: model.reduceMotion, viewSize: CGSize(width: frame.width, height: frame.height), now: now
        ) {
            haloHandoff = handoff
            return
        }
        haloRidesEntry = !model.reduceMotion
        setHaloFlag(id)
    }

    /// How far the halo's face has grown to its size, 0…1, while the halo
    /// rides its entrance; 1 once it has (the ride ends there).
    private func entryGrowth(of id: String) -> Float {
        guard haloRidesEntry, let record = model.records[id] else { return 1 }
        let target = record.motion.target.scale
        let growth = target > 0 ? min(1, max(0, record.current.scale / target)) : 1
        if growth >= 0.999 { haloRidesEntry = false }
        return Float(growth)
    }

    /// The halo's way from `previous` to `id` (the last frame's places): a
    /// handoff in flight turns to `id` or fades out; otherwise one starts,
    /// if it travels. Onto the swipe's target (#2906), the halo grows out
    /// of its pre-halo: the drop runs along the bridge, or — where it does
    /// not travel — the ring grows into the halo in place.
    private func handHalo(from previous: String?, to id: String?, level: Float) {
        // No halo, no travel (#2809, the owner 2026-12-09: in free mode, no
        // halo at all and nothing travelling between the faces).
        guard let frame = lastFrame, !haloSuppressed else {
            haloHandoff = nil
            return
        }
        let viewSize = CGSize(width: frame.width, height: frame.height)
        let now = CACurrentMediaTime()
        let target = id.flatMap { place($0, in: frame) }
        let preInset = id.flatMap { preHalo.handOver(to: $0) }
        let preRadius = preInset.flatMap { inset in target.map { $0.visibleRadius - inset } }
        if var handoff = haloHandoff {
            let turned = id.map {
                handoff.retarget(to: $0, slot: target, viewSize: viewSize, now: now, preHalo: preRadius)
            } ?? false
            if !turned { handoff.fade(at: now) }
            haloHandoff = handoff
            aimReleased(from: previous, to: id, travels: turned, inset: preInset)
            return
        }
        guard let previous, let id else { return aimReleased(from: previous, to: id, travels: false, inset: preInset) }
        haloHandoff = MapHaloHandoff.begin(
            from: (previous, place(previous, in: frame)), to: (id, target), level: level,
            reduceMotion: model.reduceMotion, viewSize: viewSize, now: now, preHalo: preRadius
        )
        aimReleased(from: previous, to: id, travels: haloHandoff != nil, inset: preInset)
    }

    /// A change the viewer did not make (#2922, the MVP: a re-rank, a pan,
    /// a post already seen): no drop of light — the old halo fades where it
    /// stands while the new one fades in on its face.
    private func fadeHalo(from previous: String?, to id: String?, level: Float) {
        haloHandoff = nil
        haloQuietFade = nil
        let preInset = id.flatMap { preHalo.handOver(to: $0) }
        if let frame = lastFrame, !haloSuppressed, let previous, previous != id,
           let slot = place(previous, in: frame), !slot.isDot {
            haloQuietFade = MapHaloHandoff.fadeInPlace(previous, slot: slot, level: level, now: CACurrentMediaTime())
        }
        if id != nil { haloFade.restart() }
        aimReleased(from: previous, to: id, travels: false, inset: preInset)
    }

    /// One frame of the quiet fade (#2922): what the shader draws, nil once
    /// it has faded.
    func stepQuietFade(_ frame: MapFacesFrame, at now: CFTimeInterval) -> MapHaloHandoffUniforms? {
        guard var fade = haloQuietFade, !haloSuppressed else {
            haloQuietFade = nil
            return nil
        }
        let outcome = fade.step(
            at: now, leavingSlot: place(fade.leaving.id, in: frame), targetSlot: nil,
            viewSize: CGSize(width: frame.width, height: frame.height)
        )
        guard case .draw(var uniforms) = outcome else {
            haloQuietFade = nil
            return nil
        }
        haloQuietFade = fade
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        return uniforms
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
        // Suppressed (free mode), nothing travels: the halo lights again in
        // place, on the focus, once it is shown.
        guard !haloSuppressed else {
            haloHandoff = nil
            haloLanding = nil
            return nil
        }
        startLanding(frame, at: now)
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
            aimBridge.finish()
            if id == haloID { setHaloFlag(id) }
            return nil
        case .vanished:
            haloHandoff = nil
            aimBridge.finish()
            return nil
        }
    }

    /// The heard clip's latest frame, for face `id`: the face turns live
    /// with the first one the shader can draw.
    func heardFrame(_ buffer: CVPixelBuffer, for id: String) {
        guard id == heardID else { return }
        let wasDrawn = renderer.live.canDraw
        let hadFrame = renderer.live.frame != nil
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
        // The first frame takes the face from its sharp cover (#2811).
        if !wasDrawn || !hadFrame, renderer.live.canDraw {
            refreshLiveOwner()
        }
    }

    /// One frame's step of the halo's breath: steady, whatever the sound.
    func stepHalo(at now: CFTimeInterval) {
        let wasGone = haloFade.progress < 0.05
        stepHaloLean(elapsed: haloFadeStep == 0 ? 0 : now - haloFadeStep)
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
        guard haloHandoff == nil, haloLanding == nil, let haloID, haloFade.value > 0.002 else { return nil }
        // A face that joined the map after its halo (a reach's landing).
        if model.records[haloID]?.wearsHalo == false { setHaloFlag(haloID) }
        guard let slot = model.slot(of: haloID, includingHidden: true, placing: { frame.placed($0) }),
              !slot.isDot else { return nil }
        var shape = MapHaloShape(slot)
        shape.centre.x += haloLean.dx
        shape.centre.y += haloLean.dy
        let brightness = haloFade.value * entryGrowth(of: haloID)
        let viewSize = CGSize(width: frame.width, height: frame.height)
        // Grown in place out of the swipe's target's pre-halo (#2906).
        let growth = haloGrowth.flatMap { $0.id == haloID ? $0 : nil }
        var uniforms = growth.map {
            MapHaloHandoffUniforms.growing(
                on: shape, inset: $0.inset, growth: $0.growth, level: $0.level(halo: heardHalo.level),
                brightness: brightness, viewSize: viewSize
            )
        } ?? .resting(on: shape, level: heardHalo.level, brightness: brightness, viewSize: viewSize)
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        return uniforms
    }

    /// Whether the halo's face is on the map, not lifted off into a flight
    /// (its twin flying in its place, #2773).
    var haloIsShown: Bool {
        guard let haloID else { return true }
        return !haloSuppressed && model.records[haloID]?.isConcealed != true
    }

    /// The resting halo leans by `offset` (#2803), eased there frame by frame.
    func setHaloLean(_ offset: CGVector) {
        guard offset != haloLeanTarget else { return }
        haloLeanTarget = offset
        setNeedsFrame()
    }

    /// One frame of the lean: a soft follow, snapped home once close.
    func stepHaloLean(elapsed: Double) {
        guard haloLean != haloLeanTarget else { return }
        let follow = 1 - pow(0.7, max(0, min(elapsed, 0.1)) * 60)
        haloLean.dx += (haloLeanTarget.dx - haloLean.dx) * follow
        haloLean.dy += (haloLeanTarget.dy - haloLean.dy) * follow
        if hypot(haloLeanTarget.dx - haloLean.dx, haloLeanTarget.dy - haloLean.dy) < 0.05 { haloLean = haloLeanTarget }
    }

    /// The halo out (it fades, `haloFade`) while the map is free, back on its
    /// face once snapped (#2803).
    func setHaloSuppressed(_ suppressed: Bool) {
        guard suppressed != haloSuppressed else { return }
        haloSuppressed = suppressed
        if suppressed {
            haloHandoff = nil
            haloLanding = nil
            haloGrowth = nil
            aimBridge.finish()
        }
        setNeedsFrame()
    }

    /// The faces the halo lifts over every other (#2814, the owner
    /// 2026-12-09: the neighbours covered the halo), bottom to top around
    /// its pass: travelling, the face being left stays under it till the
    /// drop has cleared it and the face it heads for rises over it from the
    /// take-off; at rest — or fading out — the face wearing it, till the fade
    /// ends. No halo: none.
    var haloLift: (belowHalo: [String], aboveHalo: [String]) {
        if let handoff = haloHandoff {
            return (handoff.hasClearedLeaving ? [] : [handoff.leaving.id], handoff.to.map { [$0] } ?? [])
        }
        guard let haloID, haloLanding != nil || haloFade.value > 0.002 else { return ([], []) }
        return ([], [haloID])
    }

    /// Whether the heard face shows its live picture now. Tests and the HUD.
    var heardIsLive: Bool {
        guard let heardID else { return false }
        return model.records[heardID]?.isLive == true
    }
}
