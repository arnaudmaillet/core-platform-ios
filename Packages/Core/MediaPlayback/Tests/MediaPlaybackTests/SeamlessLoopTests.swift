import AVFoundation
import CoreMedia
import Foundation
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import MediaPlayback

/// **A LOOP WITH NO HOLE AND NO CLICK (#3009).**
///
/// The owner's recording of a looping post: the end's sound cut dead, 186 ms of
/// digital silence, then the start back at full level in two samples. The loop
/// was a seek on the main queue at the end notification. These tests measure
/// the two halves of the fix: the clock that keeps running across the seam,
/// and the fade on each side of it.
@MainActor
@Suite(.exclusiveMediaWork)
struct SeamlessLoopTests {
    private struct Passthrough: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    /// A look budget, never a deadline: a starved runner only makes it slower.
    private func settle(looks: Int = 6_000, _ condition: () -> Bool) async -> Bool {
        for _ in 0..<looks {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// One reading of an item's clock: the host time at which it read
    /// `itemSeconds`, while it ran at 1x.
    private struct ClockReading {
        let item: AVPlayerItem
        let itemSeconds: Double
        let hostSeconds: Double

        /// When, on the host clock, this item's clock read `seconds`.
        func host(at seconds: Double) -> Double { hostSeconds + (seconds - itemSeconds) }
    }

    private func read(_ item: AVPlayerItem) -> ClockReading? {
        guard let timebase = item.timebase, CMTimebaseGetRate(timebase) == 1 else { return nil }
        let host = CMClockGetTime(CMClockGetHostTimeClock())
        let time = CMSyncConvertTime(host, from: CMClockGetHostTimeClock(), to: timebase)
        guard time.isValid else { return nil }
        return ClockReading(item: item, itemSeconds: time.seconds, hostSeconds: host.seconds)
    }

    /// ⚠️ **THE SEAM, MEASURED ON THE PLAYER'S OWN CLOCK — NOT BY WHEN THE TEST
    /// LOOKED.** The last reading of the clip before the wrap says when it
    /// reached its end; the first reading after it says when the next turn was
    /// at zero. Both are extrapolated on the timebase that drives the sound, so
    /// a starved runner that looks late changes nothing: the gap between them
    /// is the hole the viewer hears.
    ///
    /// ⚠️ **AND THE WRAP IS THE QUEUE'S, NOT A SEEK.** In this test host a
    /// MUTED player's clock restarts after the old loop's seek within a frame
    /// too (measured: this assertion alone passed with the seek loop put back);
    /// the 186 ms the owner heard are the audio renderer's flush and restart
    /// around that seek on a device. So the test also asks that the next turn
    /// was the twin queued behind, taken over with no seek on the playing item —
    /// the one assertion that went red with the seek loop put back.
    @Test func aLoopingClipWrapsWithNoHoleInItsClock() async throws {
        let duration = 1.0
        let file = try await PlaceholderVideoFetcher(durationSeconds: duration)
            .playableURL(for: URL(string: "mock://video/seam?w=160&h=160")!)
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let surface = VideoRenderView()
        surface.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        await controller.play(file, in: surface)
        try #require(await settle { controller.playhead(in: surface) != nil }, "the item never reported a length")
        let length = try #require(controller.currentItem(in: surface)?.duration.seconds)

        var before: ClockReading?
        var after: ClockReading?
        let wrapped = await settle {
            guard let item = controller.currentItem(in: surface), let reading = read(item) else { return false }
            // A turn starts when the clock reads earlier than the last reading.
            if let last = before, reading.item !== last.item || reading.itemSeconds < last.itemSeconds - 0.2 {
                after = reading
                return true
            }
            before = reading
            return false
        }
        try #require(wrapped, "the clip never looped")
        let last = try #require(before)
        let next = try #require(after)
        let end = last.host(at: length)
        let start = next.host(at: 0)
        let hole = start - end
        #expect(abs(hole) <= 1.0 / 60,
                "the loop's seam left \(Int((hole * 1_000).rounded())) ms between the end and the next start")
        print(String(format: "[seam] the loop's clock hole: %.1f ms", hole * 1_000))
        // The queue's move reaches the loop on the main queue, after the new
        // item shows in `currentItem` (the test read it first): wait for it.
        let queueWrapped = await settle { (controller.seamlessLoops.values.first?.wraps ?? 0) >= 1 }
        #expect(queueWrapped, "the wrap was not the queue's")
        #expect(next.item !== last.item, "the next turn was a seek on the same item")
    }

    /// ⚠️ **TURN AFTER TURN, NOT ONCE (the owner's device, 2026-12-18: "at the
    /// end of a clip it does not go back to the start, it freezes and the
    /// line loads for ever").** The main queue hears of a copy's end BEFORE the
    /// queue's move shows in `currentItem` (measured in the app: the copy that
    /// ended still current, past its length). The loop took that for an
    /// unarmed queue and sought the copy back in place; the queue then dropped
    /// it all the same, so it was never queued again, and at the twin's end the
    /// queue ran dry: no item, the player waiting for ever. One wrap looked
    /// right — the twin took over — which is all the first test asks.
    @Test func aLoopingClipKeepsTurningWithBothCopiesQueued() async throws {
        let file = try await PlaceholderVideoFetcher(durationSeconds: 0.5)
            .playableURL(for: URL(string: "mock://video/seam-turns?w=160&h=160")!)
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let surface = VideoRenderView()
        surface.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        await controller.play(file, in: surface)
        let player = try #require(controller.activePlayers[ObjectIdentifier(surface)] as? AVQueuePlayer)
        let loop = try #require(controller.seamlessLoops[ObjectIdentifier(player)])
        var dry = false
        let turned = await settle {
            if player.currentItem == nil { dry = true }
            return loop.wraps >= 4 || dry
        }
        #expect(!dry, "the queue ran dry after \(loop.wraps) wraps: the clip froze")
        #expect(turned, "the clip stopped turning after \(loop.wraps) wraps")
        // Each turn hands the copy that ended back to the queue, behind the
        // one playing: both copies, and the player still running.
        let queued = await settle(looks: 200) { player.items().count == 2 }
        #expect(queued, "\(player.items().count) cop\(player.items().count == 1 ? "y" : "ies") left in the queue")
        #expect(player.currentItem != nil, "the player has no item left to play")
        controller.stop(surface)
    }

    /// The picture follows the copy that took over: the next turn's frames
    /// reach the surface, from the twin's own video output.
    ///
    /// The sample-buffer backing only: it is the one that taps each copy. Under
    /// `-avplayer-render` (CI's legacy lane) the `AVPlayerLayer` draws whatever
    /// item the queue plays, with nothing of ours to move across the wrap.
    @Test(.enabled(if: VideoRenderFlags.usesSampleBufferLayer))
    func thePictureCarriesOnAfterTheWrap() async throws {
        let file = try await PlaceholderVideoFetcher(durationSeconds: 1)
            .playableURL(for: URL(string: "mock://video/seam-picture?w=160&h=160")!)
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 200, height: 200))
        let surface = VideoRenderView()
        surface.frame = CGRect(x: 0, y: 0, width: 80, height: 80)
        window.addSubview(surface)
        window.isHidden = false
        defer {
            surface.removeFromSuperview()
            window.isHidden = true
        }
        await controller.play(file, in: surface)
        let first = try #require(controller.currentItem(in: surface))
        try #require(await settle { controller.currentItem(in: surface) !== first }, "the queue never moved on")
        let player = try #require(controller.activePlayers[ObjectIdentifier(surface)])
        let renderer = try #require(controller.renderer(for: player))
        let framesAtWrap = renderer.dispatchedFrameCount
        let drawn = await settle {
            renderer.dispatchedFrameCount > framesAtWrap + 3 && (renderer.currentFrameTime?.seconds ?? 1) < 0.5
        }
        #expect(drawn, "no frame of the next turn reached the surface after the wrap")
    }

    /// ⚠️ **A CLIP THAT FAILS STAYS THE PLAYER'S FAILED ITEM.** With the queue
    /// set to advance from the start, a failed copy was dropped, then its twin,
    /// and the player was left with no item: `playingState` read `.notReady`
    /// for a clip that will never load, and a hero lease found nothing to hold
    /// (CI's legacy lane, run 50275359799). Before the queue, an `AVPlayer`
    /// kept its failed item, and every reader of `currentItem?.status` relies
    /// on that.
    @Test func aClipThatFailsKeepsItsFailedItem() async throws {
        let missing = FileManager.default.temporaryDirectory
            .appendingPathComponent("seam-missing-\(UUID().uuidString).mp4")
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let surface = VideoRenderView()
        await controller.play(missing, in: surface, scope: "seam-missing")
        let player = try #require(controller.activePlayers[ObjectIdentifier(surface)])
        let item = try #require(player.currentItem)
        let ended = await settle { item.status == .failed || player.currentItem !== item }
        try #require(ended, "the missing file never failed")
        // The queue drops a failed copy on its own turn after the failure: a
        // few more looks, so a drop that comes is seen.
        _ = await settle(looks: 40) { player.currentItem !== item }
        #expect(player.currentItem === item,
                "the failed clip left the player with \(player.currentItem == nil ? "no item" : "another item")")
        #expect(controller.playingState(of: missing, scope: "seam-missing") == .failed)
        controller.stop(surface)
    }

    /// ⚠️ **THE FADE'S GAINS, READ FROM THE MIXED SOUND** — a loud steady tone
    /// through the mix each copy carries: silent at the seam on both sides,
    /// full `fadeSeconds` (25 ms) away from it. And the very first start keeps
    /// its attack. The engine's own shortest ramp sets that length: written
    /// 15 ms, the fade out still played 43 % of the level on its last sample.
    @Test func eachSideOfTheSeamFadesFromSilenceToFull() async throws {
        let file = try ToneWriter.steady(seconds: 1)
        let asset = AVURLAsset(url: file)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let duration = try await asset.load(.duration)
        let rate = ToneWriter.rate
        let fade = SeamlessLoop.fadeSeconds

        let looped = try await SoundProbe.listen(
            to: asset, mix: SeamlessLoop.seamMix(tracks: tracks, duration: duration, fadesIn: true)
        ).samples
        let full = peak(looped, from: 0.4, to: 0.6, rate: rate)
        try #require(full > 10_000, "guard: the tone is loud")
        let end = Double(looped.count) / rate
        #expect(peak(looped, from: 0, to: 0.001, rate: rate) < full / 10, "the next turn starts loud")
        #expect(peak(looped, from: fade, to: fade + 0.003, rate: rate) > full * 9 / 10, "not full a fade's length in")
        #expect(peak(looped, from: end - 0.001, to: end, rate: rate) < full / 10, "the turn ends loud")
        #expect(peak(looped, from: end - fade - 0.003, to: end - fade, rate: rate) > full * 9 / 10,
                "the fade out starts earlier than a fade's length before the end")
        // The seam itself: the end's last sample against the next start's
        // first, no larger a step than the tone's own between two samples.
        let ownStep = Double(full) * 2 * .pi * 1_000 / rate
        let seamStep = abs(Double(looped[looped.count - 1]) - Double(looped[0]))
        #expect(seamStep <= ownStep, "a step of \(seamStep) at the seam, the tone's own is \(ownStep)")

        let first = try await SoundProbe.listen(
            to: asset, mix: SeamlessLoop.seamMix(tracks: tracks, duration: duration, fadesIn: false)
        ).samples
        #expect(peak(first, from: 0, to: 0.003, rate: rate) > full * 9 / 10, "the first start lost its attack")
    }

    private func peak(_ samples: [Int16], from start: Double, to end: Double, rate: Double) -> Int {
        let lower = max(Int(start * rate), 0)
        let upper = min(Int(end * rate), samples.count)
        guard lower < upper else { return 0 }
        return samples[lower..<upper].map { abs(Int($0)) }.max() ?? 0
    }
}
