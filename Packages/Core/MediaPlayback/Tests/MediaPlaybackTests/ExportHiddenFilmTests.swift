import AVFoundation
import Foundation
import MediaPlaybackFixtures
import Testing
@testable import MediaPlayback

/// A clip another app trimmed by copying it still holds the pictures before the
/// cut, hidden from players. Published as it is, it leaves without them (#3145).
@Suite(.exclusiveMediaWork)
struct ExportHiddenFilmTests {
    /// `ColourClipWriter`'s clip, copied to play from `start` on: the sound before
    /// it stays in the file, hidden, and so do the pictures unless `picturesToo`
    /// is false, when `start` has to be a key picture.
    private func trimmedElsewhere(from start: CMTime, picturesToo: Bool = true) async throws -> URL {
        let asset = AVURLAsset(url: try await ColourClipWriter.clip())
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("elsewhere-\(UUID().uuidString).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let reader = try AVAssetReader(asset: asset)
        var copies: [(from: AVAssetReaderTrackOutput, to: AVAssetWriterInput, whole: Bool)] = []
        for (kind, whole) in [(AVMediaType.video, picturesToo), (.audio, true)] {
            let track = try #require(try await asset.loadTracks(withMediaType: kind).first)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: nil)
            let format = try await track.load(.formatDescriptions).first
            let input = AVAssetWriterInput(mediaType: kind, outputSettings: nil, sourceFormatHint: format)
            // Told so, the writer takes one track after the other.
            input.expectsMediaDataInRealTime = true
            reader.add(output)
            writer.add(input)
            copies.append((output, input, whole))
        }
        guard reader.startReading(), writer.startWriting() else { throw CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: start)
        for copy in copies {
            while let sample = copy.from.copyNextSampleBuffer() {
                guard CMSampleBufferGetNumSamples(sample) > 0 else { continue }
                guard copy.whole || CMSampleBufferGetPresentationTimeStamp(sample) >= start else { continue }
                while !copy.to.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(2)) }
                guard copy.to.append(sample) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            }
            copy.to.markAsFinished()
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        return url
    }

    private func hidden(_ kind: AVMediaType, in file: URL) async throws -> (samples: Int, seconds: Double) {
        let track = try #require(try await AVURLAsset(url: file).loadTracks(withMediaType: kind).first)
        return try await VideoExporter.hidden(in: track)
    }

    /// Every way an uncut clip may leave as a copy.
    @Test(arguments: [nil, AVAssetExportPresetPassthrough])
    func aClipTrimmedElsewhereLeavesWithoutItsHiddenPictures(preset: String?) async throws {
        // Between two key pictures: from one, a copy happens to hide nothing.
        let clip = try await trimmedElsewhere(from: CMTime(value: 5, timescale: 4))
        defer { try? FileManager.default.removeItem(at: clip) }
        #expect(try await hidden(.video, in: clip).samples == 37, "guard: the clip hides pictures")

        let exported = try await VideoExporter().exportAnswering(VideoExportPlan(sourceURL: clip, preset: preset))

        #expect(try await hidden(.video, in: exported.fileURL).samples == 0)
        #expect(try await hidden(.audio, in: exported.fileURL).seconds < VideoExporter.ordinaryLeadIn)
        #expect(abs(exported.durationSeconds - 2.75) < 0.1, "lasts \(exported.durationSeconds)s")
        let first = try await ColourClipWriter.pixel(
            of: AVURLAsset(url: exported.fileURL), composition: nil, at: 0, x: 0.1, y: 0.5
        )
        #expect(first.colour.near(.green, by: 70), "opens on \(first.colour)")
    }

    /// Sound alone can be hidden. A copy leaves most of it out by itself and keeps
    /// the packets around where the film starts, so the sound is made again.
    @Test func hiddenSoundIsLeftOutToo() async throws {
        let clip = try await trimmedElsewhere(from: CMTime(value: 1, timescale: 1), picturesToo: false)
        defer { try? FileManager.default.removeItem(at: clip) }
        #expect(try await hidden(.video, in: clip).samples == 0)
        #expect(try await hidden(.audio, in: clip).seconds > 0.9, "guard: the clip hides a second of sound")
        let reading = ExportCutTests()
        let source = try await reading.soundOfItsOwn(in: clip)

        let exported = try await VideoExporter().exportAnswering(clip)

        #expect(try await hidden(.audio, in: exported.fileURL).seconds < VideoExporter.ordinaryLeadIn)
        let copied = try await reading.stored(.audio, in: exported.fileURL).filter(source.contains)
        #expect(copied.isEmpty, "\(copied.count) packets are the clip's own")
    }

    /// ⚠️ **THE LEAD-IN OF AN ORDINARY VIDEO IS NOT HIDDEN FILM.** Nearly every clip
    /// has one, and taking it for a trim would encode them all again. (That such
    /// a clip is copied is `ExportCutTests.anUncutClipIsStillCopied`.)
    @Test func anOrdinaryClipHidesNothing() async throws {
        let clip = try await ColourClipWriter.clip()
        #expect(try await hidden(.audio, in: clip).seconds > 0, "guard: this clip has a lead-in")
        #expect(try await !VideoExporter.hidesFilm(at: clip))
    }

    /// Nor are pictures stored in another order than they are shown, which shifts
    /// where a file starts to play.
    @Test func picturesStoredOutOfOrderHideNothing() async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }
        #expect(try await !VideoExporter.hidesFilm(at: clip))
    }
}
