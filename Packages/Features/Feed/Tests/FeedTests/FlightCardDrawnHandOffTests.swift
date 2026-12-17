import CoreModels
import PostGrid
import Testing
import Transitions
import UIKit
@testable import MediaPlayback
@testable import PostSurfaces

/// A flight card answers "drawing" only once its live surface has DRAWN
/// (#3003). Every hand-off of the hero waits on that answer before it takes
/// the other copy off screen — the page's picture at a grab, the page at a
/// back tap, the tile at a landing. A surface joining a running clip is
/// primed with its last frame at once and draws it a pass or two later; the
/// card answered on the priming, the grab hid the page's picture, and the
/// card's own cover showed for one frame.
@MainActor
struct FlightCardDrawnHandOffTests {
    private func makeCard() -> PostGridFlightCard {
        let post = GalleryPost(
            id: PostID("p1"), kind: .video, isRepost: false, thumbnailURL: nil,
            caption: "a caption", publishedAtMS: 0, reactionCount: 0
        )
        let cover = UIGraphicsImageRenderer(size: CGSize(width: 4, height: 4)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
        }
        let card = PostGridFlightCard(post: post, cover: cover, style: .tile)
        card.frame = CGRect(x: 0, y: 0, width: 130, height: 130)
        card.layoutIfNeeded()
        return card
    }

    @Test func aPrimedSurfaceIsNotDrawingUntilItsLayerDraws() {
        let card = makeCard()
        let surface = VideoRenderView()
        // Primed: a frame handed to the layer, not yet drawn by it.
        surface.drawnFirstFrameOverride = false
        surface.debugSimulateFirstFrame()
        card.adoptZoomLiveMediaView(surface)
        let flying: any ZoomFlightCard = card
        #expect(flying.zoomLiveMediaSurface === surface)
        #expect(!flying.zoomLiveMediaIsDrawing,
                "a primed surface counted as drawn: the cover shows when the page leaves")

        surface.drawnFirstFrameOverride = true
        #expect(flying.zoomLiveMediaIsDrawing, "a drawn surface held the hand-off")
    }
}
