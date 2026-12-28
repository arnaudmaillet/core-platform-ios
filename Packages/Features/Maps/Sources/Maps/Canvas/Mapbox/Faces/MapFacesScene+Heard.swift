import CoreVideo
import QuartzCore

// The halo and the heard face on the faces (#2769). The largest of the top
// three, whatever its post, wears a halo that breathes once and turns slowly
// (the owner's picks, 2026-12-07: over equaliser bars and a ring; then on
// every kind of post, apart from the sound; #2922); when another face is
// heard, the halo cross-fades in place. When that face has a sound, it
// is the heard face too: its clip's live picture takes its sheet's place
// once a frame is decoded, so the swap shows no jump. The map draws at the
// clip's rate meanwhile, at the halo's breath's with a halo alone, and back
// at the sheets' (or nothing) after.

extension MapFacesScene {
    /// The pace the map draws at while a face is heard: the clip's.
    static let heardPace: Float = 30
    /// The pace with a halo alone: enough for a breath of 3.5 s.
    static let haloPace: Float = 20
    /// A clip with no new frame for this long is not playing: paused,
    /// stalled, still loading (a frame is 33 ms, a loop's seam far less than
    /// this).
    static let heardFrameLife: CFTimeInterval = 0.5

    /// The frames a second a still map draws at `now` (#3128): its sheets'
    /// `sheets`, the halo's, the heard clip's, the fastest of them.
    ///
    /// ⚠️ EACH IS THE WHOLE MAP DRAWN AGAIN, basemap included. So each asks
    /// for as long as it moves and no longer: the clip while its frames come
    /// — a text, a voice or a track heard has none —, and the sheets and the
    /// halo's turn, which only decorate, until the app rests (`IdleCalm`: 30 s
    /// untouched). The halo's one breath always ends.
    func stillRate(sheets: Float, rests: Bool, at now: CFTimeInterval) -> Float {
        var rate = rests ? 0 : sheets
        if haloID != nil, heardHalo.isMoving || (!rests && heardHalo.asksFrames(reducesMotion: model.reduceMotion)) {
            rate = max(rate, Self.haloPace)
        }
        if heardID != nil, now - heardFrameAt < Self.heardFrameLife { rate = max(rate, Self.heardPace) }
        return rate
    }

    /// `id` is heard now (nil: none): it shows its clip's live picture from
    /// its first frame (`heardFrame`) — picture and sound start together,
    /// the frame cross-fading in (#2950). The face heard till now freezes
    /// on the frame it showed, not its cover (`MapHeardPicture`).
    func setHeard(_ id: String?) {
        guard id != heardID else { return }
        if let leaving = heardID, renderer.live.frame != nil, let still = renderer.live.snapshot() {
            freeze(leaving, on: still)
        }
        heardID = id
        refreshSeat()
        heardPicture.heardChanged()
        heardFrameAt = -.infinity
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
    /// frame, else the one whose sharp cover it holds — never over a frozen
    /// still (#2950, `MapHeardPicture.liveFace`); none when it can draw
    /// neither.
    func refreshLiveOwner() {
        let live = renderer.live
        let face = MapHeardPicture.liveFace(
            heard: heardID, hasFrame: live.frame != nil, still: live.still == nil ? nil : stillID,
            isFrozen: heardPicture.isFrozen
        )
        live.drawsStill = face.drawsStill
        setLiveFlag(face.id, face.id != nil && live.canDraw)
        setNeedsFrame()
    }

    /// One frame's step of the heard face's cross-fade (#2950).
    func stepHeardPicture(at now: CFTimeInterval) {
        renderer.live.share = heardPicture.share(at: now)
    }

    /// Whether a change of the halo's face sends the drop of light: one
    /// asked for only (`haloTravelsNext`, #2922), never under Reduce Motion — the halos
    /// cross-fade there (#2951). Pure.
    nonisolated static func haloTravels(viewerStepped: Bool, reducesMotion: Bool) -> Bool {
        viewerStepped && !reducesMotion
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
        // One meaning for the light (#2922): a change cross-fades in place,
        // unless the drop of light was asked for (`haloTravelsNext`) —
        // and every change under Reduce Motion (#2951): the halos cross-fade.
        let travels = Self.haloTravels(viewerStepped: haloTravelsNext, reducesMotion: model.reduceMotion)
        haloTravelsNext = false
        if travels {
            handHalo(from: previous, to: id, level: level)
        } else {
            fadeHalo(from: previous, to: id, level: level)
        }
        setHaloFlag(haloHandoff?.isHeading(to: id) == true ? nil : id)
        setNeedsFrame()
    }

    /// The halo's way from `previous` to `id` (the last frame's places): a
    /// handoff in flight turns to `id` or fades out; otherwise one starts,
    /// if it travels.
    private func handHalo(from previous: String?, to id: String?, level: Float) {
        // No halo, no travel (the owner 2026-12-09: while the map is free,
        // no halo at all and nothing travelling between the faces).
        guard let frame = lastFrame, !haloSuppressed else {
            haloHandoff = nil
            return
        }
        let viewSize = CGSize(width: frame.width, height: frame.height)
        let now = CACurrentMediaTime()
        let target = id.flatMap { place($0, in: frame) }
        if var handoff = haloHandoff {
            let turned = id.map { handoff.retarget(to: $0, slot: target, viewSize: viewSize, now: now) } ?? false
            if !turned { handoff.fade(at: now) }
            haloHandoff = handoff
            return
        }
        guard let previous, let id else { return }
        haloHandoff = MapHaloHandoff.begin(
            from: (previous, place(previous, in: frame)), to: (id, target), level: level,
            reduceMotion: model.reduceMotion, viewSize: viewSize, now: now
        )
    }

    /// A change the viewer did not make (#2922: a re-rank, a pan, a post
    /// already seen): no drop of light — the old halo fades where it stands
    /// while the new one fades in on its face.
    private func fadeHalo(from previous: String?, to id: String?, level: Float) {
        haloHandoff = nil
        haloQuietFade = nil
        if let frame = lastFrame, !haloSuppressed, let previous, previous != id,
           let slot = place(previous, in: frame), !slot.isDot {
            haloQuietFade = MapHaloHandoff.fadeInPlace(previous, slot: slot, level: level, now: CACurrentMediaTime())
        }
        if id != nil { haloFade.restart() }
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
        // Suppressed (the map free), nothing travels: the halo lights again
        // in place, on the focus, once it is shown.
        guard !haloSuppressed else {
            haloHandoff = nil
            return nil
        }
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

    /// Asked by a hero's card held over the heard face as it lands (#3003):
    /// whether the face SHOWS its clip now — a frame the shader can draw, at
    /// its full share. The card covers the face, so a frame shown is taken
    /// whole at once: the face was revealed under the card before its clip
    /// was heard again, and its first frame began the cross-fade (#2950) from
    /// the still it froze on at the open — a fade seen once the card left.
    func heardShowsLiveUnderCard() -> Bool {
        heardPicture.showWhole()
        setNeedsFrame()
        return heardID != nil && renderer.live.canDraw && heardPicture.share(at: CACurrentMediaTime()) >= 1
    }

    /// The heard clip's latest frame, for face `id`: the face turns live
    /// with the first one the shader can draw, cross-fading in over what it
    /// showed (#2950) — at once under the hero's card, which flies it.
    func heardFrame(_ buffer: CVPixelBuffer, for id: String) {
        guard id == heardID else { return }
        let now = CACurrentMediaTime()
        // Playing again: a still map asks for no frame, so it is woken.
        if now - heardFrameAt >= Self.heardFrameLife { setNeedsFrame() }
        heardFrameAt = now
        let wasDrawn = renderer.live.canDraw
        let hadFrame = renderer.live.frame != nil
        renderer.live.setFrame(buffer)
        if renderer.live.frame != nil {
            heardPicture.frameShown(at: CACurrentMediaTime(), instant: model.records[id]?.isConcealed == true)
        }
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

    /// One frame's step of the halo's breath, whatever the sound.
    func stepHalo(at now: CFTimeInterval) {
        let wasGone = haloFade.progress < 0.05
        haloFade.step(shown: haloIsShown, elapsed: haloFadeStep == 0 ? 0 : now - haloFadeStep)
        // Its face's twin lands: with it, at least (#3206).
        if let landing, landing.id == haloID, haloIsShown { haloFade.reach(Float(landing.progress(at: now))) }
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
        guard haloHandoff == nil, let haloID, haloFade.value > 0.002 else { return nil }
        // A face that joined the map after its halo (a step's landing).
        if model.records[haloID]?.wearsHalo == false { setHaloFlag(haloID) }
        guard let slot = model.slot(of: haloID, includingHidden: true, placing: { frame.placed($0) }),
              !slot.isDot else { return nil }
        var uniforms = MapHaloHandoffUniforms.resting(
            on: MapHaloShape(slot), level: heardHalo.level, brightness: haloFade.value,
            viewSize: CGSize(width: frame.width, height: frame.height)
        )
        uniforms.cuts.w = Float(renderer.pixelsPerPoint)
        // The reticle's ring becoming it (#3073).
        if let reticle, let blend = reticleHandover.blend(at: CACurrentMediaTime()) {
            uniforms.fromReticle(at: reticle, blend: blend)
        }
        return uniforms
    }

    /// Whether the halo's face is on the map, not lifted off into a flight
    /// (its twin flying in its place, #2773) — or its twin on its way home.
    var haloIsShown: Bool {
        guard let haloID else { return true }
        return !haloSuppressed && (model.records[haloID]?.isConcealed != true || isLanding(haloID))
    }

    /// The halo out (it fades, `haloFade`) while the map is free, back on its
    /// face once a post is heard again (`MapFocusNavigator`).
    func setHaloSuppressed(_ suppressed: Bool) {
        guard suppressed != haloSuppressed else { return }
        haloSuppressed = suppressed
        if suppressed { haloHandoff = nil }
        freeNavHaloSuppressed(suppressed)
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
        guard let haloID, haloFade.value > 0.002 else { return ([], []) }
        return ([], [haloID])
    }

    /// Whether the heard face shows its live picture now. Tests and the HUD.
    var heardIsLive: Bool {
        guard let heardID else { return false }
        return model.records[heardID]?.isLive == true
    }
}
