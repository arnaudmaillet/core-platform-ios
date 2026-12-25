import AVFoundation
import CoreModels
import Testing
import UIKit
@testable import MediaPlayback

/// A clip that yields to a voice (#3173): its sound out, then paused where it
/// is; back in from there. On a real clip: the pool's player.
@MainActor
@Suite(.serialized, .exclusiveMediaWork)
struct ClipHoldingTests {
    private struct Passthrough: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    private final class Speaker {}

    /// Looks at the condition until it holds, a bounded number of times.
    private func settle(until done: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    private func pool(_ focus: AudioFocus) -> VideoPlaybackController {
        let pool = VideoPlaybackController(source: Passthrough(), poolSize: 2, capacity: 2)
        pool.feedSound = FeedSoundSession(
            otherAudioPlaying: { false }, observe: { _ in nil }, probeSilent: { _ in }, tick: { _ in nil }, focus: focus
        )
        return pool
    }

    private func heardClip(in pool: VideoPlaybackController) async throws -> (VideoRenderView, AVPlayer) {
        let view = VideoRenderView()
        view.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        await pool.play(try await ColourClipWriter.clip(), in: view)
        pool.setAudibleSurface(view)
        return (view, try #require(pool.watchedPlayer(in: view)))
    }

    @Test func aHeardClipFadesOutThenPausesAndFadesBackIn() async throws {
        let pool = pool(AudioFocus())
        let (view, player) = try await heardClip(in: pool)
        defer { pool.setAudibleSurface(nil); pool.stop(view) }

        #expect(pool.hold(view))
        #expect(pool.isPaused(in: view) == true && player.rate > 0, "cut rather than faded")
        #expect(!pool.isAdvancing(in: view))
        #expect(await settle { player.rate == 0 })
        #expect(player.volume == 1, "the level was left down for the next clip heard")

        #expect(pool.resume(view))
        #expect(player.rate > 0 && player.volume < 0.5, "back at full level at once")
        #expect(await settle { player.volume == 1 })
        #expect(pool.isPaused(in: view) == false)
    }

    @Test func aClipNobodyHearsHoldsAtOnce() async throws {
        let pool = pool(AudioFocus())
        let (view, player) = try await heardClip(in: pool)
        defer { pool.stop(view) }
        pool.setAudibleSurface(nil)
        #expect(pool.hold(view) && player.rate == 0)
    }

    /// The person's tap while the sound goes out: it lands paused, then plays.
    @Test func aClipPlayedWhileItGoesOutPlays() async throws {
        let pool = pool(AudioFocus())
        let (view, player) = try await heardClip(in: pool)
        defer { pool.setAudibleSurface(nil); pool.stop(view) }
        pool.hold(view)
        pool.setPaused(false, in: view)
        #expect(player.rate > 0 && pool.isPaused(in: view) == false)
        try? await Task.sleep(for: .milliseconds(200))
        #expect(player.rate > 0, "the hold it had left paused it after all")
    }

    /// ⚠️ A SILENT PHONE STAYS SILENT AFTER A VOICE: its `.playback` session,
    /// heard through the silent switch, is put back before anything resumes.
    @Test func theSessionAVoiceLeftIsPutBackBeforeTheMediaResume() async throws {
        let focus = AudioFocus(after: { $1() })
        let pool = pool(focus)
        let voice = Speaker(), screen = Speaker()
        let session = AVAudioSession.sharedInstance()
        var seen: AVAudioSession.Category?
        focus.follow(screen) { if $0 == .resume { seen = session.category } }
        focus.take(.voice, by: voice) { _ in }
        try session.setCategory(.playback, mode: .spokenAudio)
        pool.settleAudioSession()
        #expect(session.mode == .spokenAudio, "the session changed under the voice")
        focus.release(by: voice)
        #expect(seen == .ambient && session.mode != .spokenAudio)
    }
}
