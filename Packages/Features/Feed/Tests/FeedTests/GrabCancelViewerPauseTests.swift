import CoreModels
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces

/// **A GRAB RELEASED SHORT LEAVES THE CLIP AS THE VIEWER LEFT IT (#3011).**
///
/// A cancelled grab ends its dismissal through the zoom destination's
/// `zoomTransitionDidEnd`, which runs the page's `reclaimPlayback` then its
/// `startDeferredPlayback` — the same hand-off whatever the hero's source (a
/// grid tile, a shelf, a map face). With nothing deferred, that start resumed
/// any paused player it found (#2721's landing on a joined, paused player),
/// so a clip the viewer had paused started again under the ▶ still on it.
///
/// ⚠️ No decoder here: "paused" and "playing" are what the pool's player was
/// TOLD, the frames are the simulator's (`-media-log`, `-zoom-live-log`).
@MainActor
struct GrabCancelViewerPauseTests {
    private struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    private static let clip = URL(string: "mock://video/umbrella")!

    /// The post page, active and playing its clip, as a hero's landing leaves it.
    private static func playingPage() async -> (cell: SnapFeedCell, pool: VideoPlaybackController)? {
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let cell = SnapFeedCell(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        cell.configure(
            with: FeedItemDisplayModel(
                id: PostID("post-umbrella"), authorID: ProfileID("a"), authorName: "Ava", metaText: "",
                avatarURL: nil, caption: "Umbrella", mediaURL: clip, mediaKind: .video,
                thumbnailURL: nil, audioText: nil, likeCount: 0
            ),
            pipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            videoPlayback: pool
        )
        cell.layoutIfNeeded()
        cell.willBecomeActive()
        for _ in 0..<400 where !pool.hasPlayer(in: cell.debugRenderSurface) {
            try? await Task.sleep(for: .milliseconds(5))
        }
        guard pool.hasPlayer(in: cell.debugRenderSurface) else { return nil }
        return (cell, pool)
    }

    /// The page's side of a grab released short, in the order the zoom
    /// destination runs it: the card's surface is taken and given back, then
    /// the end of the dismissal reclaims and starts what was deferred.
    private static func cancelGrab(on cell: SnapFeedCell) {
        if let card = cell.donateLiveRenderView() {
            cell.reclaimDonatedPlayback(card)
        }
        cell.reclaimPlayback()
        cell.startDeferredPlayback()
    }

    @Test func aClipTheViewerPausedStaysPausedUnderItsMarkAfterACancelledGrab() async throws {
        let (cell, pool) = try #require(await Self.playingPage(), "the clip never bound")
        #expect(cell.togglePlayback() == true, "the premise: the viewer's tap pauses the clip")
        #expect(cell.debugIsShowingPauseGlyph, "the premise: the paused clip wears ▶")

        Self.cancelGrab(on: cell)

        #expect(pool.isPaused(in: cell.debugRenderSurface) == true,
                "the cancelled grab resumed a clip the viewer had paused")
        #expect(cell.debugIsShowingPauseGlyph, "the ▶ left a clip that is still paused")
    }

    @Test func aPlayingClipKeepsPlayingAfterACancelledGrab() async throws {
        let (cell, pool) = try #require(await Self.playingPage(), "the clip never bound")
        #expect(pool.isPaused(in: cell.debugRenderSurface) == false, "the premise: the clip plays")

        Self.cancelGrab(on: cell)

        #expect(pool.isPaused(in: cell.debugRenderSurface) == false, "the cancelled grab stopped a playing clip")
        #expect(!cell.debugIsShowingPauseGlyph)
    }

    /// #2721 kept: a landing that joins a player paused ELSEWHERE (a post left
    /// paused on another screen, opened again from a still) still plays it —
    /// the viewer did not pause it here, so the page wears no mark.
    @Test func aPlayerPausedElsewhereStillPlaysAtTheLanding() async throws {
        let (cell, pool) = try #require(await Self.playingPage(), "the clip never bound")
        pool.setPaused(true, in: cell.debugRenderSurface)
        #expect(!cell.debugIsShowingPauseGlyph, "the premise: no viewer's pause on this page")

        cell.startDeferredPlayback()

        #expect(pool.isPaused(in: cell.debugRenderSurface) == false, "the landing left a joined player paused")
    }
}
