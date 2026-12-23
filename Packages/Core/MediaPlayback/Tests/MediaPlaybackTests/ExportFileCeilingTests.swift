import AVFoundation
import CoreModels
import Foundation
import MediaPlaybackFixtures
import Testing
@testable import MediaPlayback

/// A long video stays at 1080p and gets a lower bit rate, so its file fits what
/// the backend takes; a short one is exported as if there were no ceiling
/// (#3114, the owner 2026-12-22).
///
/// The exports use a small ceiling and four seconds of noise, which an encoder
/// writes at its full rate: the same squeeze as three minutes under 200 MiB.
@Suite(.serialized, .exclusiveMediaWork)
struct ExportFileCeilingTests {
    enum Route: String, CaseIterable, Sendable {
        case untouched, trimmed, cut, drawn, passthrough

        func plan(for clip: URL) -> VideoExportPlan {
            switch self {
            case .untouched: return VideoExportPlan(sourceURL: clip)
            case .trimmed: return VideoExportPlan(sourceURL: clip, timeRange: 0.2...3.8)
            case .cut:
                let pieces = [VideoExportSegment(start: 0, end: 1.8), VideoExportSegment(start: 2, end: 3.8)]
                return VideoExportPlan(sourceURL: clip, segments: pieces)
            case .drawn:
                return VideoExportPlan(sourceURL: clip, finish: FrameFinish(look: FrameLook(preset: .mono)))
            case .passthrough:
                return VideoExportPlan(sourceURL: clip, preset: AVAssetExportPresetPassthrough)
            }
        }

        var seconds: Double { self == .trimmed || self == .cut ? 3.6 : 4 }
    }

    private func folder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    /// Whole, at 1080p, and under the ceiling, whichever way it is made.
    @Test func aHeavyClipIsSqueezedUnderTheCeilingAndKeepsItsEnd() async throws {
        let clip = try await ShotClip.write(seconds: 4, width: 1_920, height: 1_080, noisy: true)
        defer { try? FileManager.default.removeItem(at: clip) }
        let ceiling: UInt64 = 3_000_000
        let free = try await VideoExporter().exportAnswering(clip)
        #expect(free.byteSize > ceiling, "guard: left alone it weighs \(free.byteSize)")

        for route in Route.allCases {
            let exported = try await VideoExporter(largestFile: ceiling).exportAnswering(route.plan(for: clip))
            #expect(exported.byteSize <= ceiling, "\(route.rawValue): \(exported.byteSize) bytes")
            #expect(exported.byteSize > ceiling / 2, "\(route.rawValue) is squeezed to \(exported.byteSize)")
            #expect(exported.pixelWidth == 1_920 && exported.pixelHeight == 1_080,
                    "\(route.rawValue): \(exported.pixelWidth)x\(exported.pixelHeight)")
            let film = try #require(try await AVURLAsset(url: exported.fileURL).loadTracks(withMediaType: .video).first)
            let seconds = try await film.load(.timeRange).duration.seconds
            #expect(abs(seconds - route.seconds) < 0.1, "\(route.rawValue) lasts \(seconds)s")
        }
    }

    /// A film with no room for a decent picture is refused before it is
    /// encoded, with the length that would fit, and leaves no file behind.
    @Test(arguments: [Route.untouched, .drawn, .passthrough])
    func aFilmThatCannotFitIsRefusedWithTheLengthThatWould(by route: Route) async throws {
        let clip = try await ShotClip.write(seconds: 4, width: 1_920, height: 1_080, noisy: true)
        defer { try? FileManager.default.removeItem(at: clip) }
        let exports = folder()
        defer { try? FileManager.default.removeItem(at: exports) }

        await #expect(throws: VideoExportError.tooLong(maximumSeconds: 1)) {
            try await VideoExporter(folder: exports, largestFile: 1_000_000).export(route.plan(for: clip))
        }
        UploadMediaFile.waitForDeletions()
        let left = (try? FileManager.default.contentsOfDirectory(atPath: exports.path)) ?? []
        #expect(left.isEmpty, "\(left)")
    }

    /// ⚠️ **A LIGHT H.264 CLIP IS COPIED, NOT ENCODED, AND THAT IS WHY IT IS SO
    /// FAST.** Three minutes leave in about a second (#3132): the system keeps
    /// the samples of a clip already within the preset and the limit. Fast must
    /// not mean cut: every picture is there.
    @Test(arguments: [MediaUploadCeiling.video, 3_000_000])
    func aLightClipGoesOutWithEveryPicture(ceiling: UInt64) async throws {
        let clip = try await ShotClip.write(seconds: 4, width: 1_920, height: 1_080)
        defer { try? FileManager.default.removeItem(at: clip) }

        let exported = try await VideoExporter(largestFile: ceiling).exportAnswering(clip)

        #expect(try await pictures(in: exported.fileURL) == 120)
        #expect(abs(exported.durationSeconds - 4) < 0.1, "lasts \(exported.durationSeconds)s")
    }

    private func pictures(in file: URL) async throws -> Int {
        let asset = AVURLAsset(url: file)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
        reader.add(output)
        reader.startReading()
        var count = 0
        while let sample = output.copyNextSampleBuffer() { count += CMSampleBufferGetNumSamples(sample) }
        return count
    }

    // MARK: - The rule

    private let backend = VideoFileBudget(ceiling: MediaUploadCeiling.video)

    /// ⚠️ **A SHORT CLIP'S EXPORT IS NOT TOLD OF A CEILING AT ALL**, so its file is
    /// the one it always was.
    @Test(arguments: [1.0, 15, 60])
    func aShortClipIsHeldToNothing(seconds: Double) {
        #expect(backend.limit(forSeconds: seconds) == nil)
    }

    /// Three minutes, the longest the camera takes, are aimed under the ceiling
    /// at a rate well above the least a picture is given.
    @Test func threeMinutesFitWithADecentPicture() throws {
        let limit = try #require(backend.limit(forSeconds: 180))
        #expect(limit < MediaUploadCeiling.video)
        let rate = Double(limit) * 8 / 180
        #expect(rate > 8_500_000 && rate < 9_000_000, "\(rate) bits a second")
        #expect(backend.longestSeconds(forPixels: 1_920 * 1_080) > 360)
    }

    @Test func aFileWithoutItsEndIsSeen() {
        #expect(VideoExporter.isCutShort(written: 170, of: 180))
        #expect(VideoExporter.isCutShort(written: .nan, of: 180))
        #expect(!VideoExporter.isCutShort(written: 179.95, of: 180))
        #expect(!VideoExporter.isCutShort(written: 180.05, of: 180))
    }

    @Test func aRefusalSaysWhatToDo() {
        #expect(VideoExportError.tooLong(maximumSeconds: 384).advice
            == "This video is too long to upload. Trim it to 6 minutes or less.")
        #expect(VideoExportError.tooLong(maximumSeconds: 75).advice
            == "This video is too long to upload. Trim it to 1 minute or less.")
        #expect(VideoExportError.tooLong(maximumSeconds: 40).advice
            == "This video is too long to upload. Trim it to 40 seconds or less.")
        #expect(VideoExportError.tooHeavy.advice == "This video is too large to upload. Trim it and try again.")
        #expect(VideoExportError.exportFailed.advice == nil)
    }
}
