import FeedInterface
import Foundation
import MediaPlayback
import Testing
import TestSupport
@testable import Feed

/// Level 1 of the load suite (#3128): a hundred posts opened from the map's
/// heard face and closed back onto it — the pool holds what it held after the
/// first: players, frame loops, observers, surfaces, leases.
///
/// ⚠️ IN `FeedClipHandoffTests`' SUITE, serialized, as `HeardClipReturnTests`:
/// an open names its clip to `FeedClipHandoff`, process-wide.
extension FeedClipHandoffTests {
    /// The face heard, its page opened over it, read past, closed live onto
    /// the face, and the face let go for the next.
    private static func openAndClose(_ post: Int, pool: VideoPlaybackController) async throws {
        FeedClipHandoff.reset()
        let fader = HeardSoundFade()
        let clip = try #require(URL(string: "mock://video/clip-3128-\(post)"))
        let heard = HeardClipPlayback(
            pool: pool, url: clip, scope: "post-3128-\(post)", rules: keptRules(), fader: fader
        )
        heard.start()
        for _ in 0..<1_000 where !pool.hasPlayer(in: heard.debugSurface) { await Task.yield() }
        let page = VideoRenderView()
        await pool.play(clip, in: page, scope: "post-3128-\(post)")
        let kept = try #require(heard.keepForReturn())
        pool.stop(page)
        kept.readerShowsOpenedPost(false)
        _ = try #require(kept.beginArrival())
        let landed = try #require(kept.land())
        landed.end(opened: false)
        fader.finish()
        FeedClipHandoff.reset()
    }

    @Test func aHundredOpensHoldWhatTheFirstHeld() async throws {
        let pool = VideoPlaybackController(source: KeptStubSource(), poolSize: 2, capacity: 2)
        for post in 0..<3 { try await Self.openAndClose(post, pool: pool) }
        // The count starts once the last page's surfaces are let go, a turn or
        // more after its close: read at once, they are still bound (3, seen).
        let released = await settle(looks: 300) { pool.heldCounts["pool.bound"] == 0 }
        #expect(released, "the first pages' surfaces stay bound: \(pool.heldCounts)")
        let start = pool.heldCounts
        for post in 3..<103 { try await Self.openAndClose(post, pool: pool) }
        let same = await settle(looks: 300) { pool.heldCounts == start }
        #expect(same, "\(start) → \(pool.heldCounts)")
    }
}
