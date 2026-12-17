import AVFoundation
import UIKit

// MARK: - Reveal gating

extension VideoRenderView {
    /// Reveals this surface now if it already has a frame, otherwise keeps it
    /// hidden and reveals it the instant one arrives.
    ///
    /// **The cold-flight fix.** A surface joining a running playback is primed
    /// with the most recent frame — but only if one exists. On the first flight
    /// of a tile whose playback has just started, the renderer has not
    /// dispatched anything yet, so the new surface is empty. Unhiding it there
    /// replaces whatever the host was showing (a cover image) with an empty
    /// surface for one decode interval: the snap on the first iteration, gone
    /// by the second because by then a frame exists to prime with.
    ///
    /// Hosts call this instead of `isHidden = false` so the rule is one line
    /// and cannot be got wrong per site: **never show a surface that has
    /// nothing to show.** Whatever is behind it — the tile's cover, the flight
    /// card's cover — stays visible for those few milliseconds instead, which
    /// is the same image the viewer was already looking at.
    public func revealOnFirstFrame() {
        // `isReadyForDisplay`, NOT `enqueuedFrameCount`. The counter only ever
        // increments in sample-buffer mode, so gating on it left every surface
        // on the `AVPlayerLayer` path hidden forever: no tile showed video at
        // all, only its cover, and every transition was covers moving around.
        // That is the default path — the one that ships — and it is why fading
        // the poster changed nothing: the surface was never revealed to fade
        // against.
        guard !isReadyForDisplay else {
            isAwaitingFirstFrameToReveal = false
            reveal(crossFading: false)
            return
        }
        // A POSTERED surface is not empty, and must not be hidden. The rule
        // this method enforces is "never show a surface with nothing to
        // show" — but the poster is something: it sits above the layer and
        // `updatePosterVisibility` retires it the moment the first frame
        // lands. Hiding the VIEW buries the poster with it, and for hosts
        // that keep their cover INSIDE the surface (the feed page — the
        // render view IS the cover there) that left the cell's black floor
        // as the media area for the whole decode start-up. Traced on device
        // and in `-media-log` as the cold-open black screen: poster=SHOWN at
        // configure, entombed by this hide at warm-attach, black until the
        // first decoded frame seconds later.
        if posterView.image != nil, !posterView.isHidden {
            isAwaitingFirstFrameToReveal = false
            reveal(crossFading: false)
            return
        }
        visibilityGeneration += 1
        isAwaitingFirstFrameToReveal = true
        revealAwaitsDrawnFrame = false
        isHidden = true
        alpha = 0
    }

    /// Fades this surface up over `duration` when its first frame lands, while
    /// keeping it VISIBLE — and therefore addressable — in the meantime.
    ///
    /// ⚠️ THE DIFFERENCE FROM `revealOnFirstFrame` IS `isHidden`, and it is not
    /// cosmetic. That method hides the view until a frame exists, which is the
    /// right rule for a host that owns its surface outright. It is the wrong
    /// one for a hero card: the flight reads `isHidden` as "there is no live
    /// media here", so a hidden surface stops being posed each frame and the
    /// retry that just adopted it goes on asking for one. Transparent says the
    /// same thing to the viewer — whatever is behind it is what shows — without
    /// lying to the machinery.
    ///
    /// The long fade is the point rather than a side effect: this is the
    /// arriving page's picture coming up over the departing marker's across a
    /// transition, not a two-frame swap covering a decode gap.
    ///
    /// The caller is expected to have cleared any poster first. A poster here
    /// is a COPY of what is behind the surface, so fading one over the other
    /// changes nothing on screen and the arrival never reads as an arrival.
    public func fadeInOnFirstFrame(over duration: TimeInterval) {
        pendingRevealDuration = duration
        visibilityGeneration += 1
        isHidden = false
        alpha = 0
        guard !hasDrawnFirstFrame else {
            isAwaitingFirstFrameToReveal = false
            revealAwaitsDrawnFrame = false
            reveal(crossFading: true)
            return
        }
        isAwaitingFirstFrameToReveal = true
        revealAwaitsDrawnFrame = true
        observeDrawnFrame()
    }

    /// Whether the LAYER has drawn a frame — not merely been handed one.
    ///
    /// ⚠️ ENQUEUED IS NOT DRAWN (#2610). A surface joining a running clip is
    /// primed with its last frame at once, so `isReadyForDisplay` (frames
    /// enqueued) answers yes the instant it attaches — but an
    /// `AVSampleBufferDisplayLayer` shows nothing until it has decoded that
    /// frame, a few frames later. A fade gated on the count brought up an
    /// EMPTY layer over the flight card's cover: filmed as four black frames
    /// at the take-off of the map's live preview. The layer's own
    /// `isReadyForDisplay` is the drawn answer; the player layer's KVO flag
    /// already was.
    var hasDrawnFirstFrame: Bool {
        if let drawnFirstFrameOverride { return drawnFirstFrameOverride }
        if let sampleBufferLayer { return enqueuedFrameCount > 0 && sampleBufferLayer.isReadyForDisplay }
        return playerLayer?.isReadyForDisplay ?? false
    }

    /// Whether this surface is visible AND its layer has drawn a frame — what
    /// a hand-off that takes something else off screen must wait for.
    ///
    /// ⚠️ NOT `isRenderingVisibly`, which counts frames ENQUEUED (#3003). A
    /// surface joining a running clip is primed at once, so a hero card's
    /// surface answered "drawing" in the very commit that attached it, while
    /// its layer showed nothing for a pass or two. The grab hid the page's
    /// picture on that answer, and what showed through was the card's own
    /// still: the post's cover, for one frame, at the start of a grab (the
    /// owner's 120 fps film). A layer that never reports lets go after
    /// `drawnFrameFallback` frames, like the reveal; a frozen clip has only its
    /// primed frame, and the callers' ceilings bound the wait.
    public var isDrawingVisibly: Bool {
        guard isRenderingVisibly else { return false }
        if hasDrawnFirstFrame { return true }
        return drawnFirstFrameOverride == nil && enqueuedFrameCount >= Self.drawnFrameFallback
    }

    /// How many frames a fade-in waits for the layer's own readiness before
    /// it trusts the count: a layer that never reports (off screen, or a
    /// system that stops posting) must not stay invisible. About a quarter
    /// of a second of a 30 fps clip.
    static let drawnFrameFallback = 8

    /// A frame handed to the layer (`enqueue`): counted, then a reveal waiting
    /// for one runs (`revealWhenDrawn`), and the poster retires once the layer
    /// has drawn (`announcePictureWhenDrawn`). Every frame, not only the
    /// first: both wait for the DRAW, a few frames after the first.
    func frameDidEnqueue() {
        enqueuedFrameCount += 1
        lastFrameHostTime = CACurrentMediaTime()
        if isAwaitingFirstFrameToReveal { revealWhenDrawn() }
        announcePictureWhenDrawn()
    }

    /// The poster retires, the ground goes opaque and the picture is
    /// announced once the layer has DRAWN its first frame — not when it was
    /// handed one.
    ///
    /// ⚠️ ENQUEUED IS NOT DRAWN, FOR THE POSTER TOO (#2786). #2610 fixed the
    /// fade-in; the poster still went on the first enqueue, and for the few
    /// refreshes before the layer drew it, the surface's own black ground
    /// showed — over the host's cover too. Seen on the device at 120 Hz, a
    /// shared clip in a conversation being pushed; missed by a 60 fps screen
    /// recording. The same fallback as the fade-in: a layer that never
    /// reports lets the poster go after `drawnFrameFallback` frames.
    func announcePictureWhenDrawn() {
        guard !hasAnnouncedPicture, enqueuedFrameCount > 0 else { return }
        if !hasDrawnFirstFrame,
           drawnFirstFrameOverride != nil || enqueuedFrameCount < Self.drawnFrameFallback {
            observeDrawnFrame()
            return
        }
        updatePosterVisibility(ready: true)
        if !isAwaitingFirstFrameToReveal { stopObservingDrawnFrame() }
    }

    /// The layer's readiness moved: the reveal and the poster both ask again.
    private func drawnFrameDidChange() {
        revealWhenDrawn()
        announcePictureWhenDrawn()
    }

    /// A reveal waiting for a frame runs now if the layer has one to show: on
    /// its first enqueued frame for `revealOnFirstFrame`, once the layer has
    /// DRAWN for `fadeInOnFirstFrame`. Called by every frame, by the player
    /// layer's readiness, and by the sample-buffer layer's.
    func revealWhenDrawn() {
        guard isAwaitingFirstFrameToReveal else { return }
        if revealAwaitsDrawnFrame, !hasDrawnFirstFrame,
           drawnFirstFrameOverride != nil || enqueuedFrameCount < Self.drawnFrameFallback { return }
        isAwaitingFirstFrameToReveal = false
        revealAwaitsDrawnFrame = false
        if hasAnnouncedPicture { stopObservingDrawnFrame() }
        reveal(crossFading: true)
    }

    /// The sample-buffer layer says when it can show a frame by notification
    /// only (its `isReadyForDisplay` is not key-value observable).
    private func observeDrawnFrame() {
        guard let sampleBufferLayer, drawnFrameObserver == nil else { return }
        drawnFrameObserver = NotificationCenter.default.addObserver(
            forName: .AVSampleBufferDisplayLayerReadyForDisplayDidChange,
            object: sampleBufferLayer, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.drawnFrameDidChange() }
        }
    }

    func stopObservingDrawnFrame() {
        guard let drawnFrameObserver else { return }
        NotificationCenter.default.removeObserver(drawnFrameObserver)
        self.drawnFrameObserver = nil
    }

    /// How long the surface takes to replace whatever is behind it. Two frames
    /// at 60Hz — long enough that the swap is a blend rather than a cut, short
    /// enough that it reads as instant.
    static let revealDuration: TimeInterval = 1.0 / 30

    /// Brings the surface up over whatever is behind it — the host's cover
    /// image, in every case that matters.
    ///
    /// **This is the thumbnail pop.** A cover sits permanently beneath the
    /// video surface (the grid cell's `imageView`, the flight card's), so the
    /// surface's visibility IS the cover's visibility, inverted. Toggling
    /// `isHidden` therefore cuts between two different images in a single
    /// frame, and on a real device that reads as the thumbnail flicking in —
    /// on BOTH legs, because both legs hold a surface back until it has a
    /// frame.
    ///
    /// Cross-fading makes the same swap continuous: for two frames the cover
    /// and the video are blended, and there is no frame where the cover is the
    /// only thing on screen after the video was.
    func reveal(crossFading: Bool) {
        visibilityGeneration += 1
        let wasHidden = isHidden || alpha < 1
        let duration = pendingRevealDuration ?? Self.revealDuration
        pendingRevealDuration = nil
        isHidden = false
        guard crossFading, wasHidden else {
            // "opacity" is the key a UIView alpha animation actually lands
            // under — a direct set replaces the model value but leaves an
            // in-flight fade running, so it has to be removed by its real
            // name. (This line once said "reveal", which matched nothing.)
            layer.removeAnimation(forKey: "opacity")
            alpha = 1
            return
        }
        UIView.animate(withDuration: duration, delay: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.alpha = 1
        }
    }
}
