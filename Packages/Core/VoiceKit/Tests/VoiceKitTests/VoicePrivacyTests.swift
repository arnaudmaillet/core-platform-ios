import AVFoundation
import Testing
@testable import VoiceKit

/// A voice recording leaves the phone as the recorder wrote it, or as two takes
/// joined into one: neither says where, when or with what it was made (#3099).
@MainActor
struct VoicePrivacyTests {
    private static let position = "+48.8566+002.3522+035.000/"
    private static let moment = "2026-05-04T10:11:12+0200"

    private let directory = FileManager.default.temporaryDirectory
        .appending(path: "voice-privacy-\(UUID().uuidString)", directoryHint: .isDirectory)

    /// A second of silence in the recorder's own format.
    private func take() throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appending(path: "\(UUID().uuidString).m4a")
        let file = try AVAudioFile(forWriting: url, settings: VoiceRecorder.settings)
        let frames = AVAudioFrameCount(file.processingFormat.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: frames))
        buffer.frameLength = frames
        try file.write(from: buffer)
        return url
    }

    /// The same take, wearing a position and a date.
    private func placedTake() async throws -> URL {
        let url = directory.appending(path: "\(UUID().uuidString).m4a")
        let session = try #require(AVAssetExportSession(
            asset: AVURLAsset(url: try take()), presetName: AVAssetExportPresetPassthrough
        ))
        session.metadata = [
            Self.item(.commonIdentifierLocation, Self.position), Self.item(.commonIdentifierCreationDate, Self.moment)
        ]
        try await session.export(to: url, as: .m4a)
        return url
    }

    private static func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.extendedLanguageTag = "und"
        return item
    }

    /// What `file` says beside its sound: a position, a date or a device.
    private static func traces(in file: URL) async throws -> [String] {
        let asset = AVURLAsset(url: file)
        var items = try await asset.load(.metadata)
        for track in try await asset.load(.tracks) { items += try await track.load(.metadata) }
        let personal: [AVMetadataKey] = [
            .commonKeyLocation, .commonKeyCreationDate, .commonKeyMake, .commonKeyModel, .commonKeyAuthor
        ]
        let bytes = try Data(contentsOf: file)
        return items.compactMap(\.commonKey).filter(personal.contains).map(\.rawValue)
            + [position, "2026-05-04"].filter { bytes.range(of: Data($0.utf8)) != nil }
    }

    @Test func aTakeSaysNothingOfWhereItWasMade() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        #expect(try await Self.traces(in: take()).isEmpty)
    }

    /// Even two takes that did say it: joining copies the sound alone.
    @Test func joinedTakesSayNothingOfWhereTheyWereMade() async throws {
        defer { try? FileManager.default.removeItem(at: directory) }
        let first = try await placedTake()
        #expect(try await !Self.traces(in: first).isEmpty, "guard: the reading finds what is there")
        let silence = Array(repeating: UInt8(0), count: VoiceWaveform.levelCount)

        let joined = try await VoiceTakeJoin.join(
            VoiceDraft(fileURL: first, duration: 1, waveform: silence),
            VoiceDraft(fileURL: try await placedTake(), duration: 1, waveform: silence), in: directory
        )

        let traces = try await Self.traces(in: joined.fileURL)
        #expect(traces.isEmpty, "\(traces)")
    }
}
