import Testing
import UIKit
@testable import Maps
@testable import MediaPlayback

/// When a map face's flight card says it is "drawing": the answer the
/// present's frame-0 gate waits for before it hides the face under the card.
///
/// ⚠️ THE OWNER'S FILM (2026-12-18, 3.05–3.10 s): on every open of a map face
/// the face stayed on the map under the card that had just lifted off it — the
/// face and its halo twice, offset. The present mirrors the face's clip onto
/// the card's OWN surface mid-flight, and #3003 had that surface answer only
/// once its layer had DRAWN: a mirror joining a running clip is primed at once
/// and draws a pass or more later, so the gate ran to its 0.15 s ceiling
/// (`gate released t6 (TIMEOUT)`, `present hide-source drawing=NO`). Until its
/// layer draws, that surface shows its poster or the cover under it, so a
/// primed mirror is a picture. A DONATED surface — the page's own, at a grab —
/// has no poster, and keeps waiting for the draw (#3003).
@MainActor
struct PinCardPresentHandOffTests {
    private func makeCard() -> PinCardView {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: 60, height: 60))
        card.setFace(.media)
        return card
    }

    /// A surface handed a frame its layer has not drawn yet.
    private func prime(_ surface: VideoRenderView) {
        surface.drawnFirstFrameOverride = false
        surface.debugSimulateFirstFrame()
    }

    @Test func aPrimedMirrorOfTheFacesClipIsAlreadyAPicture() {
        let card = makeCard()
        card.adoptZoomLiveMedia { _ in true }
        prime(card.videoRenderView)
        #expect(card.zoomLiveMediaIsDrawing,
                "a primed mirror held the present's source hide: the face stays on the map under the card")
    }

    @Test func aDonatedSurfaceStillWaitsForItsLayerToDraw() {
        let card = makeCard()
        let surface = VideoRenderView()
        prime(surface)
        card.adoptZoomLiveMediaView(surface)
        #expect(!card.zoomLiveMediaIsDrawing,
                "a primed donated surface counted as drawn: the cover shows when the page leaves (#3003)")
        surface.drawnFirstFrameOverride = true
        #expect(card.zoomLiveMediaIsDrawing, "a drawn donated surface held the hand-off")
    }
}
