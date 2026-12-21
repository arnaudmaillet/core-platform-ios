import CoreModels
import Foundation
import Testing
import UIKit
@testable import MediaPlayback
@testable import PostGrid

/// A source that hands back a fixed URL without touching the disk.
private struct StubVideoSource: VideoSource {
    let url: URL
    func playableURL(for url: URL) async throws -> URL { self.url }
}

/// A landing tile is ready for the hero's card to leave once its surface has
/// DRAWN a frame, not once a frame was handed to it (#3003, the landing's
/// side of "enqueued is not drawn"). A surface joining a running clip is
/// primed at once and shows nothing for a pass or two: the hold, released on
/// the primed frame, dropped the card while the tile's fresh layer was still
/// empty, and the tile's cover showed for a pass.
@MainActor
struct LandingTileDrawnGateTests {
    @Test func aLandingTileIsReadyOnlyOnceItsSurfaceHasDrawn() async throws {
        let pool = VideoPlaybackController(
            source: StubVideoSource(url: FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")),
            poolSize: 3
        )
        let coordinator = GridVideoPlaybackCoordinator(pool: pool, maxConcurrent: 3)
        coordinator.setSurfaceVisible(true)
        let id = PostID("landing")
        let cell = PostGridTileCell(frame: CGRect(x: 0, y: 0, width: 120, height: 120))
        coordinator.update(candidates: [
            .init(id: id, url: URL(string: "mock://video/landing")!, cell: cell, distanceFromCentre: 0),
        ])
        let surface = try #require(cell.loadedVideoRenderView)
        // Primed: a frame handed to the layer, not yet drawn by it.
        surface.drawnFirstFrameOverride = false
        surface.debugSimulateFirstFrame()
        surface.isHidden = false
        surface.alpha = 1
        #expect(surface.isRenderingVisibly, "the stage: a frame is queued and the surface is opaque")
        #expect(!coordinator.isSurfaceRendering(for: id),
                "a primed tile counted as showing its clip: the card left over an empty layer")

        surface.drawnFirstFrameOverride = true
        #expect(coordinator.isSurfaceRendering(for: id), "a drawn tile held the landing")
        await coordinator.debugAwaitStarts()
    }
}
