import AVFoundation
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import MediaPlayback

/// A surface that is not a layer (#2769): a consumer riding a pool surface
/// that is in no window gets every frame the player decodes — the very
/// buffer the renderer holds — and the frame on screen at once when it joins.
///
/// ⚠️ SAMPLE-BUFFER BACKING ONLY: under `-avplayer-render` there is no renderer.
@MainActor
@Suite(.serialized, .enabled(if: VideoRenderFlags.usesSampleBufferLayer), .exclusiveMediaWork)
struct VideoFrameConsumerTests {
    private struct Passthrough: VideoSource {
        func playableURL(for url: URL) async throws -> URL { url }
    }

    @MainActor
    private final class Recorder: VideoFrameConsumer {
        weak var surface: VideoRenderView?
        var count = 0
        var times: [Double] = []
        /// Frames that were not the one the surface's renderer holds.
        var mismatches = 0

        func consume(_ buffer: CVPixelBuffer, at itemTime: CMTime) {
            count += 1
            if itemTime.isValid { times.append(itemTime.seconds) }
            if surface?.currentFrameBuffer !== buffer { mismatches += 1 }
        }
    }

    private func clip() async throws -> URL {
        try await PlaceholderVideoFetcher(durationSeconds: 3)
            .playableURL(for: URL(string: "mock://video/consumer?w=240&h=240")!)
    }

    private func waitFor(_ condition: () -> Bool) async throws {
        _ = try await TimingTolerance.settle(looks: 3_000, step: .milliseconds(10), condition)
    }

    /// Off screen, in no window: the layer is skipped, the consumer is fed —
    /// the renderer's own buffer, frame after frame, in clip order.
    @Test func aConsumerOffScreenGetsEveryFrame() async throws {
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let surface = VideoRenderView()
        surface.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        let recorder = Recorder()
        recorder.surface = surface
        surface.frameConsumer = recorder
        defer { controller.stop(surface) }
        await controller.play(try await clip(), in: surface)

        try await waitFor { recorder.count >= 20 }
        #expect(surface.window == nil)
        #expect(recorder.count >= 20, "guard: \(recorder.count) frames consumed")
        #expect(recorder.mismatches == 0, "a frame was not the renderer's")
        #expect(surface.enqueuedFrameCount == 0, "the layer outside a window was fed")
        let forward = zip(recorder.times, recorder.times.dropFirst()).filter { $0 < $1 }.count
        #expect(forward >= recorder.times.count / 2, "the frames did not move through the clip")
    }

    /// Joining a playing surface: the frame on it at once, not a tick later.
    @Test func aConsumerJoiningGetsTheFrameOnScreenAtOnce() async throws {
        let controller = VideoPlaybackController(source: Passthrough(), poolSize: 1, capacity: 1)
        let surface = VideoRenderView()
        surface.frame = CGRect(x: 0, y: 0, width: 120, height: 120)
        let first = Recorder()
        surface.frameConsumer = first
        defer { controller.stop(surface) }
        await controller.play(try await clip(), in: surface)
        try await waitFor { first.count >= 3 }

        let joining = Recorder()
        joining.surface = surface
        surface.frameConsumer = joining
        #expect(joining.count == 1 && joining.mismatches == 0)
        #expect(surface.frameConsumer === joining)
        surface.frameConsumer = nil
        #expect(surface.frameConsumer == nil)
    }
}
