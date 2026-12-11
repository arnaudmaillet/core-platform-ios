import CoreMedia
import CoreVideo
import Foundation
import MediaPlayback
import Testing
@testable import Feed

/// The map's heard clip handed back by its page as it closes (#2798): the
/// page's player plays on, heard, and the map's face takes it at full level.
@MainActor
@Suite(.serialized)
struct FeedClipHandoffTests {
    private static let clip = URL(string: "mock://video/clip-2798")!
    private static let other = URL(string: "mock://video/clip-other")!

    private struct StubSource: VideoSource {
        func playableURL(for url: URL) async throws -> URL {
            FileManager.default.temporaryDirectory.appendingPathComponent("stub.mp4")
        }
    }

    private static func rules() -> HeardSoundRules {
        var rules = HeardSoundRules(session: FeedSoundSession(
            otherAudioPlaying: { false }, observe: { _ in nil }, tick: { _ in nil }
        ))
        rules.otherAudioPlaying = { false }
        return rules
    }

    /// The page heard on its clip, about to leave.
    private static func leavingPage(_ pool: VideoPlaybackController) async -> VideoRenderView {
        let page = VideoRenderView()
        await pool.play(clip, in: page, scope: "post-2798")
        pool.setAudibleSurface(page)
        return page
    }

    @Test func aPageLeavingWithTheMapsClipHandsItBackHeard() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let page = await Self.leavingPage(pool)
        defer { FeedClipHandoff.reset(); pool.stop(page) }
        FeedClipHandoff.didOpen(Self.clip)

        #expect(FeedClipHandoff.handBack(from: page, pool: pool))
        pool.setPaused(true, in: page) // The page's resign, after the hand-back.
        let carrier = try #require(pool.currentAudibleSurface)
        #expect(carrier !== page, "the leaving page is still the one heard")
        #expect(pool.isMuted(in: carrier) == false, "the clip went silent as its page left")
        #expect(FeedClipHandoff.isParked)
    }

    /// Only the clip the map opened: a page on another clip silences it as
    /// it always did.
    @Test func anotherClipIsNotHandedBack() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let page = await Self.leavingPage(pool)
        defer { FeedClipHandoff.reset(); pool.stop(page); pool.setAudibleSurface(nil) }
        FeedClipHandoff.didOpen(Self.other)

        #expect(!FeedClipHandoff.handBack(from: page, pool: pool))
        #expect(pool.currentAudibleSurface === page && !FeedClipHandoff.isParked)
    }

    /// The map's face for that clip takes it over: heard on through the
    /// carrier until its own surface joins, at full level — no fade from 0.
    @Test func theMapsFaceTakesTheClipBackAtFullLevel() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let page = await Self.leavingPage(pool)
        FeedClipHandoff.didOpen(Self.clip)
        #expect(FeedClipHandoff.handBack(from: page, pool: pool))
        let carrier = try #require(pool.currentAudibleSurface)
        let fader = HeardSoundFade()
        let heard = HeardClipPlayback(pool: pool, url: Self.clip, scope: "post-2798", rules: Self.rules(), fader: fader)
        defer { heard.end(opened: false); fader.finish(); FeedClipHandoff.reset(); pool.stop(page) }

        heard.start()
        #expect(!FeedClipHandoff.isParked, "the map's face left the clip parked")
        #expect(pool.currentAudibleSurface === heard.debugSurface)
        #expect(pool.isMuted(in: carrier) == false, "the clip went silent before the face joined it")
        #expect(fader.level == 1, "the clip came back from silence")
    }

    /// Nobody takes it — the map picks another post, or none: silenced as
    /// the page's leaving left it.
    @Test func aClipNobodyTakesIsSilenced() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let page = await Self.leavingPage(pool)
        defer { FeedClipHandoff.reset(); pool.stop(page) }
        FeedClipHandoff.didOpen(Self.clip)
        #expect(FeedClipHandoff.handBack(from: page, pool: pool))

        let fader = HeardSoundFade()
        let another = HeardClipPlayback(
            pool: pool, url: Self.other, scope: "post-other", rules: Self.rules(), fader: fader
        )
        defer { another.end(opened: false); fader.finish() }
        another.start()
        #expect(!FeedClipHandoff.isParked, "another post's face left the clip parked")
        #expect(pool.currentAudibleSurface == nil, "the clip nobody took is still heard")
    }

    /// Held under a cover (#2839): the face is heard no more and leaves the
    /// pool's level whole; played on, its next frame takes the sound again
    /// from silence, faded in — never cut in at full level.
    @Test func aHeldClipGivesTheSoundBackAndTakesItAgainFadedIn() async throws {
        FeedClipHandoff.reset()
        let pool = VideoPlaybackController(source: StubSource(), poolSize: 2, capacity: 2)
        let page = await Self.leavingPage(pool)
        FeedClipHandoff.didOpen(Self.clip)
        #expect(FeedClipHandoff.handBack(from: page, pool: pool))
        let fader = HeardSoundFade()
        let heard = HeardClipPlayback(pool: pool, url: Self.clip, scope: "post-2798", rules: Self.rules(), fader: fader)
        defer { heard.end(opened: false); fader.finish(); FeedClipHandoff.reset(); pool.stop(page) }
        heard.start()
        #expect(pool.currentAudibleSurface === heard.debugSurface)

        heard.hold()
        #expect(pool.currentAudibleSurface == nil, "a held face is still heard")

        heard.playOn()
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(nil, 4, 4, kCVPixelFormatType_32BGRA, nil, &buffer)
        heard.consume(try #require(buffer), at: .zero)
        #expect(pool.currentAudibleSurface === heard.debugSurface, "played on, the face stayed silent")
        #expect(fader.level < 1, "the sound came back at full level")
    }
}
