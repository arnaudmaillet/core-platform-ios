import AVFoundation
import Foundation
import MediaPlaybackFixtures
import Testing
@testable import MediaPlayback

/// Nothing in an exported file says where, when or with what the clip was shot
/// (#3099): the file leaves the phone, whatever place its author gave the post.
@Suite(.exclusiveMediaWork)
struct ExportPrivacyTests {
    /// Every way out of the exporter.
    enum Route: String, CaseIterable, CustomTestStringConvertible {
        case untouched, trimmed
        case passthrough
        case trimmedPassthrough = "trimmed passthrough"
        case cut
        case cutPassthrough = "cut passthrough"
        case spedUp = "sped up"
        case cropped, look
        case lookOnAPiece = "look on a piece"
        case song

        var testDescription: String { rawValue }

        func plan(for clip: URL) throws -> VideoExportPlan {
            let asIs = AVAssetExportPresetPassthrough
            let pieces = [VideoExportSegment(start: 0, end: 0.6), VideoExportSegment(start: 1, end: 1.6)]
            switch self {
            case .untouched: return VideoExportPlan(sourceURL: clip)
            case .trimmed: return VideoExportPlan(sourceURL: clip, timeRange: 0.5...1.5)
            case .passthrough: return VideoExportPlan(sourceURL: clip, preset: asIs)
            case .trimmedPassthrough: return VideoExportPlan(sourceURL: clip, timeRange: 0.5...1.5, preset: asIs)
            case .cut: return VideoExportPlan(sourceURL: clip, segments: pieces)
            case .cutPassthrough: return VideoExportPlan(sourceURL: clip, segments: pieces, preset: asIs)
            case .spedUp:
                return VideoExportPlan(sourceURL: clip, segments: [VideoExportSegment(start: 0, end: 2, speed: 2)])
            case .cropped:
                let square = FrameCrop(rect: CGRect(x: 0.125, y: 0, width: 0.75, height: 1))
                return VideoExportPlan(sourceURL: clip, finish: FrameFinish(crop: square))
            case .look:
                return VideoExportPlan(sourceURL: clip, finish: FrameFinish(look: FrameLook(preset: .mono)))
            case .lookOnAPiece:
                let piece = VideoExportSegment(start: 0, end: 2, look: .mono)
                return VideoExportPlan(sourceURL: clip, segments: [piece])
            case .song:
                let song = VideoSoundtrack(fileURL: try ToneWriter.steady(), title: "Tone")
                return VideoExportPlan(sourceURL: clip, soundtrack: song)
            }
        }
    }

    @Test(arguments: Route.allCases)
    func anExportSaysNothingOfTheShot(by route: Route) async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }

        let exported = try await VideoExporter().exportAnswering(route.plan(for: clip))

        let traces = try await ShotClip.traces(in: exported.fileURL)
        #expect(traces.isEmpty, "\(route.rawValue): \(traces)")
        #expect(exported.durationSeconds > 0.5, "guard: the film itself came through")
    }

    /// The witness for the test above: the source says all of it, and the
    /// reading finds it, so an empty answer is a file that holds nothing.
    @Test func theReadingFindsWhatThePhoneWrote() async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }

        let traces = try await ShotClip.traces(in: clip)

        #expect(traces.contains("film: \(AVMetadataIdentifier.quickTimeMetadataLocationISO6709.rawValue)"))
        #expect(traces.contains("film: \(AVMetadataIdentifier.quickTimeMetadataCreationDate.rawValue)"))
        #expect(traces.contains { $0.hasPrefix("vide:") }, "\(traces)")
        #expect(traces.contains("a track of timed metadata"))
        #expect(traces.filter { $0.hasPrefix("bytes:") }.count == 3, "\(traces)")
    }
}
