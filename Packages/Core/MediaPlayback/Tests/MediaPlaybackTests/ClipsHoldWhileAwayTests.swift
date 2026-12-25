import AVFoundation
import CoreModels
import Testing
import UIKit
@testable import MediaPlayback

/// Every clip of the pool holds while the app is not active (#3175), whatever
/// screen plays it, and what goes on outside of the app is never paused.
@MainActor
@Suite(.serialized, .exclusiveMediaWork)
struct ClipsHoldWhileAwayTests {
    private struct Passthrough: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    private let activity = AppActivity()

    private func pool() -> VideoPlaybackController {
        let pool = VideoPlaybackController(source: Passthrough(), poolSize: 3, capacity: 3, activity: activity)
        pool.feedSound = FeedSoundSession(
            otherAudioPlaying: { false }, observe: { _ in nil }, probeSilent: { _ in }, tick: { _ in nil },
            focus: AudioFocus()
        )
        return pool
    }

    private func clip(in pool: VideoPlaybackController, scope: String = "clip") async throws -> VideoRenderView {
        let view = VideoRenderView()
        view.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        await pool.play(try await ColourClipWriter.clip(), in: view, scope: scope)
        return view
    }

    private func settle(until done: () -> Bool) async -> Bool {
        for _ in 0..<500 {
            if done() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return done()
    }

    @Test func aClipHoldsAsTheAppLeavesAndRunsAgainOnItsReturn() async throws {
        let pool = pool(), view = try await clip(in: pool)
        defer { pool.stop(view) }
        let player = try #require(pool.watchedPlayer(in: view))
        activity.move(to: .inactive)
        #expect(player.rate == 0 && !pool.isAdvancing(in: view))
        #expect(pool.isPaused(in: view) == false, "its owner reads it as paused: a mark would show")
        activity.move(to: .active)
        #expect(player.rate > 0 && pool.isAdvancing(in: view))
    }

    /// The heard one goes out in a tenth of a second, and comes back in.
    @Test func theHeardClipFadesOutAndBackIn() async throws {
        let pool = pool(), view = try await clip(in: pool)
        pool.setAudibleSurface(view)
        defer { pool.setAudibleSurface(nil); pool.stop(view) }
        let player = try #require(pool.watchedPlayer(in: view))
        activity.move(to: .inactive)
        #expect(player.rate > 0, "cut rather than faded")
        #expect(await settle { player.rate == 0 })
        activity.move(to: .active)
        #expect(player.rate > 0 && player.volume < 0.5)
        #expect(await settle { player.volume == 1 })
    }

    /// The fade's clock stops with the screen: the background ends it.
    @Test func theBackgroundLandsAFadeUnderWay() async throws {
        let pool = pool(), view = try await clip(in: pool)
        pool.setAudibleSurface(view)
        defer { pool.setAudibleSurface(nil); pool.stop(view) }
        activity.move(to: .inactive)
        activity.move(to: .background)
        #expect(pool.watchedPlayer(in: view)?.rate == 0)
    }

    @Test func aClipPausedBeforeOrMeanwhileStaysPaused() async throws {
        let pool = pool()
        let before = try await clip(in: pool, scope: "before"), meanwhile = try await clip(in: pool, scope: "meanwhile")
        defer { pool.stop(before); pool.stop(meanwhile) }
        pool.setPaused(true, in: before)
        activity.move(to: .inactive)
        pool.setPaused(true, in: meanwhile)
        activity.move(to: .active)
        #expect(pool.isPaused(in: before) == true && !pool.isAdvancing(in: before))
        #expect(pool.isPaused(in: meanwhile) == true && !pool.isAdvancing(in: meanwhile))
    }

    /// What starts while the app is away, a page coming back from the
    /// background, stands on its frame until the app is active.
    @Test func aClipStartedWhileAwayWaitsForTheReturn() async throws {
        let pool = pool()
        activity.move(to: .inactive)
        let view = try await clip(in: pool)
        defer { pool.stop(view) }
        #expect(pool.isPaused(in: view) == false && !pool.isAdvancing(in: view))
        activity.move(to: .active)
        #expect(pool.isAdvancing(in: view))
    }

    @Test func aClipGivenBackWhileAwayIsOwedNothing() async throws {
        let pool = pool(), view = try await clip(in: pool)
        let player = try #require(pool.watchedPlayer(in: view))
        activity.move(to: .inactive)
        pool.stop(view)
        activity.move(to: .active)
        #expect(player.rate == 0)
    }

    /// ⚠️ NEVER PAUSED FIRST: the system opens the floating window from a clip it
    /// sees playing, and Background Play keeps the sound without a hole.
    @Test func whatGoesOnOutsideOfTheAppIsNeverPaused() async throws {
        let pool = pool()
        let kept = try await clip(in: pool, scope: "kept"), other = try await clip(in: pool, scope: "other")
        pool.setAudibleSurface(kept)
        defer { pool.setAudibleSurface(nil); pool.stop(kept); pool.stop(other) }
        pool.keepWhenAway { kept }
        activity.move(to: .inactive)
        #expect(pool.isAdvancing(in: kept) && !pool.isAdvancing(in: other))
        activity.move(to: .background)
        #expect(pool.continueInBackground(kept, nowPlaying: NowPlayingInfo(title: "Clip", artist: "")))
        #expect(pool.isAdvancing(in: kept))
        activity.move(to: .inactive)
        activity.move(to: .active)
        pool.endBackgroundPlayback()
        #expect(pool.isAdvancing(in: kept) && pool.isAdvancing(in: other))
    }

    /// The one reader of the system's signals, on a center of the test's own.
    @Test func theReaderTellsTheSystemsSignals() {
        let center = NotificationCenter(), activity = AppActivity()
        let reader = AppActivityReader(activity: activity, center: center, now: .active)
        for (name, state) in [
            (UIApplication.willResignActiveNotification, AppActivity.State.inactive),
            (UIApplication.didEnterBackgroundNotification, .background),
            (UIApplication.willEnterForegroundNotification, .inactive),
            (UIApplication.didBecomeActiveNotification, .active),
        ] {
            center.post(name: name, object: nil)
            #expect(activity.state == state)
        }
        withExtendedLifetime(reader) {}
    }

    @Test func anAppLaunchedInTheBackgroundStartsThere() {
        let activity = AppActivity()
        let reader = AppActivityReader(activity: activity, center: NotificationCenter(), now: .background)
        #expect(activity.state == .background)
        withExtendedLifetime(reader) {}
    }
}
