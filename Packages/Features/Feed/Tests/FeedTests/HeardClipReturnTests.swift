import CoreVideo
import FeedInterface
import Foundation
import MediaPlayback
import Testing
@testable import Feed

/// The heard face's player kept for its reader's close (#2926): parked while
/// the reader is elsewhere, leased for the close's flight, given back at the
/// landing — to the face, no reload — and at an abandon.
///
/// ⚠️ IN `FeedClipHandoffTests`' SUITE, which is serialized: a kept open
/// names its clip to `FeedClipHandoff`, process-wide state that suite's
/// tests read. Run beside them, the two would race on it.
extension FeedClipHandoffTests {
    private static let keptClip = URL(string: "mock://video/clip-2926")!

    private struct KeptStubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    private static func keptRules() -> HeardSoundRules {
        var rules = HeardSoundRules(session: FeedSoundSession(
            otherAudioPlaying: { false }, observe: { _ in nil }, tick: { _ in nil }
        ))
        rules.otherAudioPlaying = { false }
        return rules
    }

    /// The heard face, playing, opened into its page and kept for the close.
    private static func keptOpen(
        _ pool: VideoPlaybackController, fader: HeardSoundFade
    ) async throws -> (face: VideoRenderView, page: VideoRenderView, kept: any FeedHeardReturn) {
        let heard = HeardClipPlayback(pool: pool, url: keptClip, scope: "post-2926", rules: keptRules(), fader: fader)
        heard.start()
        for _ in 0..<1_000 where !pool.hasPlayer(in: heard.debugSurface) { await Task.yield() }
        #expect(pool.hasPlayer(in: heard.debugSurface), "the heard face never started")
        let page = VideoRenderView()
        await pool.play(keptClip, in: page, scope: "post-2926")
        let kept = try #require(heard.keepForReturn())
        return (heard.debugSurface, page, kept)
    }

    @Test func readingOnParksTheKeptPlayerAndPagingBackRejoinsIt() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: KeptStubSource(), poolSize: 2, capacity: 2)
        let fader = HeardSoundFade()
        let (face, page, kept) = try await Self.keptOpen(pool, fader: fader)
        defer { kept.release(); fader.finish(); FeedClipHandoff.reset(); pool.stop(page) }

        pool.stop(page) // The reader pages away.
        kept.readerShowsOpenedPost(false)
        #expect(pool.hasPlayer(in: face), "the face's player went back to the pool while parked")
        #expect(pool.isPaused(in: face) == true, "a parked player plays on")

        await pool.play(Self.keptClip, in: page, scope: "post-2926") // And back.
        kept.readerShowsOpenedPost(true)
        #expect(pool.sharesPlayback(page, with: face), "paging back started another player")
        #expect(pool.isPaused(in: face) == false)
    }

    @Test func aCloseLeasesTheFacesPlayerAndTheLandingGivesItToTheFace() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: KeptStubSource(), poolSize: 2, capacity: 2)
        let fader = HeardSoundFade()
        let (face, page, kept) = try await Self.keptOpen(pool, fader: fader)
        defer { fader.finish(); FeedClipHandoff.reset(); pool.stop(page) }
        pool.stop(page)
        kept.readerShowsOpenedPost(false)
        let items = pool.itemCreations

        let arrival = try #require(kept.beginArrival() as? VideoRenderView)
        #expect(pool.heroLeaseCount >= 1, "the close's flight holds no lease on the face's player")
        #expect(pool.sharesPlayback(arrival, with: face), "the card does not fly the face's own player")
        #expect(pool.isPaused(in: face) == false, "the face's picture is still during the close")

        let landed = try #require(kept.land())
        defer { landed.end(opened: false) }
        #expect(pool.heroLeaseCount == 0, "the landing kept its lease")
        #expect(pool.itemCreations == items, "the landing reloaded the clip")
        #expect(pool.currentAudibleSurface === face, "the face is not the map's heard sound after the landing")
        #expect(pool.isMuted(in: face) == false)
    }

    @Test func anAbandonedCloseEndsTheLeaseAndParksAgain() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: KeptStubSource(), poolSize: 2, capacity: 2)
        let fader = HeardSoundFade()
        let (face, page, kept) = try await Self.keptOpen(pool, fader: fader)
        defer { kept.release(); fader.finish(); FeedClipHandoff.reset(); pool.stop(page) }
        pool.stop(page)
        kept.readerShowsOpenedPost(false)

        _ = try #require(kept.beginArrival())
        kept.crossArrival(0.5)
        kept.abandonArrival()
        #expect(pool.heroLeaseCount == 0, "the abandon kept its lease")
        #expect(pool.hasPlayer(in: face), "the abandon gave the face's player away")
        #expect(pool.isPaused(in: face) == true, "back in the reader, the face's player plays on")
        #expect(pool.isMuted(in: face) == true, "back in the reader, the face is heard")
        #expect(kept.land() == nil, "an abandoned close still lands")
    }
}
