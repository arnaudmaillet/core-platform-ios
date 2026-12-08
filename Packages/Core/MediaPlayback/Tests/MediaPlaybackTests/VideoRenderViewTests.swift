import Testing
import UIKit
@testable import MediaPlayback

@MainActor
struct VideoRenderViewTests {
    @Test func posterShowsWhileNoFrameIsReadyAndClearsWhenRemoved() {
        let view = VideoRenderView()
        // No poster set yet → nothing to show.
        #expect(view.isPosterVisible == false)

        // With no player attached the layer is never ready, so a set poster shows.
        view.setPoster(UIImage())
        #expect(view.isPosterVisible == true)

        // Clearing the poster hides it.
        view.setPoster(nil)
        #expect(view.isPosterVisible == false)
    }

    /// A fade-in waits for the LAYER to draw, not for a frame to be handed to
    /// it (#2610): until then the surface stays transparent over whatever is
    /// behind it — a flight card's cover — and it fades in once the layer
    /// reports ready. The layer's readiness is injected: no player here.
    @Test func aFadeInWaitsForTheLayerToDraw() {
        let view = VideoRenderView()
        view.drawnFirstFrameOverride = false
        view.fadeInOnFirstFrame(over: 0.2)
        #expect(!view.isHidden && view.alpha == 0, "the surface is not held back")
        view.revealWhenDrawn()
        #expect(view.alpha == 0, "the surface came up before its layer drew")
        view.drawnFirstFrameOverride = true
        view.revealWhenDrawn()
        #expect(view.alpha == 1, "the surface stayed down once its layer drew")
    }

    /// ⚠️ ENQUEUED IS NOT DRAWN, FOR THE POSTER TOO (#2786): a frame handed to
    /// the layer leaves the poster up, and the ground clear under a host's
    /// cover, until the layer has DRAWN it; then the poster goes and the
    /// picture is announced.
    @Test func thePosterWaitsForTheLayerToDraw() {
        let view = VideoRenderView()
        var announced: [Bool] = []
        view.onPictureAvailabilityChange = { announced.append($0) }
        view.setPoster(UIImage())
        view.drawnFirstFrameOverride = false
        view.frameDidEnqueue()
        view.frameDidEnqueue()
        #expect(view.isPosterVisible, "the poster went before the layer drew")
        #expect(announced.isEmpty, "a picture was announced before it was drawn")
        view.drawnFirstFrameOverride = true
        view.frameDidEnqueue()
        #expect(!view.isPosterVisible || view.posterView.alpha == 0, "the poster stayed once the layer drew")
        #expect(announced == [true])
    }

    /// No poster: until the layer draws, the ground stays CLEAR, so the
    /// host's own cover shows, never the surface's black (#2786).
    @Test func noPosterTheGroundStaysClearUntilDrawn() {
        let view = VideoRenderView()
        view.drawnFirstFrameOverride = false
        view.frameDidEnqueue()
        #expect(view.backgroundColor == .clear, "the empty layer showed black")
        view.drawnFirstFrameOverride = true
        view.frameDidEnqueue()
        #expect(view.backgroundColor == .black, "a drawn frame lost its floor")
    }

    /// A layer that never reports drawing (off screen, a system that stops
    /// posting) still lets the poster go after `drawnFrameFallback` frames.
    @Test func theFallbackLetsThePosterGo() {
        let view = VideoRenderView()
        view.setPoster(UIImage())
        for _ in 1..<VideoRenderView.drawnFrameFallback { view.frameDidEnqueue() }
        #expect(view.isPosterVisible, "the poster went before the fallback")
        view.frameDidEnqueue()
        #expect(!view.isPosterVisible || view.posterView.alpha == 0, "the poster outlived the fallback")
    }
}

/// What a surface answers when asked for a PICTURE of itself.
///
/// A video page had no answer at all, and the nil travelled: a transition that
/// carries the departing page's picture — so the media scales with its window
/// instead of being clipped by it — got nothing from a video and fell back to
/// clipping the live page. The frame is retained already; the gap was that
/// nothing could ask.
@MainActor
struct VideoRenderViewStillTests {
    private func picture() -> UIImage {
        UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
    }

    /// Nothing attached and nothing to show: genuinely no picture, and the
    /// callers are all written around that nil.
    @Test func anEmptySurfaceHasNoStill() {
        #expect(VideoRenderView().currentStill == nil)
    }

    /// ⚠️ THE POSTER IS NOT A LESSER ANSWER. Before the first frame it is what
    /// the surface is literally drawing, and under `-avplayer-render` — no
    /// renderer, so no retained buffer — it is the whole answer.
    @Test func aSurfaceShowingItsPosterAnswersWithIt() {
        let view = VideoRenderView()
        let poster = picture()
        view.setPoster(poster)

        #expect(view.currentStill === poster)
    }

    /// Cleared with the poster: an answer that outlived the picture it was
    /// about would hand a stale frame to the next flight.
    @Test func clearingThePosterClearsTheStill() {
        let view = VideoRenderView()
        view.setPoster(picture())
        view.setPoster(nil)

        #expect(view.currentStill == nil)
    }
}

