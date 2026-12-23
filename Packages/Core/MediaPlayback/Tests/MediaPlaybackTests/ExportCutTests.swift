import AVFoundation
import Foundation
import Testing
@testable import MediaPlayback

/// Nothing of what an author cut is in the published file, hidden from players
/// or not (#3144). Each file is read as it is stored, edit list left aside.
///
/// The clip is `ColourClipWriter`'s: 30 pictures a second, a key frame every
/// half second, light enough for the session to copy it.
@Suite(.exclusiveMediaWork)
struct ExportCutTests {
    /// Every way a film leaves with a part of the clip left out. The marks fall
    /// in the middle of a picture, so the pictures kept are not a matter of
    /// rounding.
    enum Route: String, CaseIterable, CustomTestStringConvertible {
        case start = "cut at the start"
        case end = "cut at the end"
        case both = "cut at both ends"
        case middle = "cut in the middle"
        case passthrough
        case look = "a look on a piece"
        case spedUp = "sped up"

        var testDescription: String { rawValue }

        var pieces: [VideoExportSegment] {
            switch self {
            case .start: [VideoExportSegment(start: 1.25, end: 4)]
            case .end: [VideoExportSegment(start: 0, end: 2.75)]
            case .both, .passthrough: [VideoExportSegment(start: 1.25, end: 2.75)]
            case .middle: [VideoExportSegment(start: 0.25, end: 0.75), VideoExportSegment(start: 1.25, end: 1.75)]
            case .look: [VideoExportSegment(start: 1.25, end: 2.75, look: .mono)]
            case .spedUp: [VideoExportSegment(start: 1.25, end: 2.75, speed: 2)]
            }
        }

        /// The pictures whose moment is in the pieces, wholly or in part.
        var kept: Int {
            pieces.map { Int(($0.end * 30).rounded(.up)) - Int($0.start * 30) }.reduce(0, +)
        }

        func plan(for clip: URL) -> VideoExportPlan {
            let preset = self == .passthrough ? AVAssetExportPresetPassthrough : nil
            return VideoExportPlan(sourceURL: clip, segments: pieces, preset: preset)
        }
    }

    @Test(arguments: Route.allCases)
    func aCutFileHoldsNothingFromOutsideTheCut(by route: Route) async throws {
        let clip = try await ColourClipWriter.clip()
        let source = try await soundOfItsOwn(in: clip)

        let exported = try await VideoExporter().exportAnswering(route.plan(for: clip))

        let pictures = try await stored(.video, in: exported.fileURL)
        #expect(pictures.count <= route.kept, "\(pictures.count) pictures stored, \(route.kept) kept")
        #expect(pictures.count > route.kept / 3, "guard: the film itself came through")
        let sound = try await stored(.audio, in: exported.fileURL)
        #expect(!sound.isEmpty, "without its sound")
        let copied = sound.filter(source.contains)
        #expect(copied.isEmpty, "\(copied.count) of \(sound.count) packets are the clip's own")
    }

    /// The film kept is the right one, at both ends, and lasts what it should.
    @Test func aTrimmedFilmStartsAndEndsWhereItsAuthorSaid() async throws {
        let clip = try await ColourClipWriter.clip()

        let exported = try await VideoExporter().exportAnswering(Route.both.plan(for: clip))

        #expect(abs(exported.durationSeconds - 1.5) < 0.05, "lasts \(exported.durationSeconds)s")
        let film = AVURLAsset(url: exported.fileURL)
        // Under the square and the band, the second the picture is from.
        let first = try await ColourClipWriter.pixel(of: film, composition: nil, at: 0, x: 0.1, y: 0.5)
        let last = try await ColourClipWriter.pixel(of: film, composition: nil, at: 1.45, x: 0.1, y: 0.5)
        #expect(first.colour.near(.green, by: 70), "opens on \(first.colour)")
        #expect(last.colour.near(.blue, by: 70), "ends on \(last.colour)")
    }

    /// Drawn again, a clip shot upright stays upright.
    @Test(arguments: [Route.both, .middle])
    func aCutClipShotUprightStaysUpright(by route: Route) async throws {
        let clip = try await ColourClipWriter.clip(rotated: true)

        let exported = try await VideoExporter().exportAnswering(route.plan(for: clip))

        #expect(exported.pixelWidth == ColourClipWriter.height && exported.pixelHeight == ColourClipWriter.width)
        let film = AVURLAsset(url: exported.fileURL)
        #expect(try await film.loadTracks(withMediaType: .video).first?.load(.preferredTransform) == .identity)
        let top = try await ColourClipWriter.pixel(of: film, composition: nil, at: 0.2, x: 0.5, y: 0.03)
        #expect(top.colour.near(.yellow, by: 70), "its top is \(top.colour)")
    }

    /// A clip nobody cut hides nothing: it is copied, picture and sound, which is
    /// faster and loses nothing.
    @Test func anUncutClipIsStillCopied() async throws {
        let clip = try await ColourClipWriter.clip()

        let exported = try await VideoExporter().exportAnswering(clip)

        #expect(try await stored(.video, in: exported.fileURL) == stored(.video, in: clip))
        #expect(try await stored(.audio, in: exported.fileURL) == stored(.audio, in: clip))
    }

    /// The witness for the tests above: a cut that is copied does hold pictures
    /// and sound from outside it, and this reading finds them.
    @Test func theReadingFindsWhatACopyKeeps() async throws {
        let clip = try await ColourClipWriter.clip()
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).mp4")
        defer { try? FileManager.default.removeItem(at: copy) }
        let session = try #require(AVAssetExportSession(
            asset: AVURLAsset(url: clip), presetName: AVAssetExportPresetPassthrough
        ))
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: 1.25, preferredTimescale: 600), end: CMTime(seconds: 2.75, preferredTimescale: 600)
        )
        try await session.export(to: copy, as: .mp4)

        #expect(try await stored(.video, in: copy).count > Route.both.kept)
        let source = try await soundOfItsOwn(in: clip)
        #expect(try await stored(.audio, in: copy).contains(where: source.contains))
    }

    /// The packets of sound found once in `file`. The others are silence. So are
    /// the packets of a few bytes that open and close any recording, alike in
    /// every file; one of the tone takes about a hundred.
    private func soundOfItsOwn(in file: URL) async throws -> Set<Data> {
        let times = Dictionary(try await stored(.audio, in: file).map { ($0, 1) }, uniquingKeysWith: +)
        let packets = Set(times.filter { $0.value == 1 && $0.key.count > 16 }.keys)
        #expect(packets.count > 50, "guard: \(packets.count) packets of the tone")
        return packets
    }

    /// What `file` stores of one kind, piece by piece: every picture or packet of
    /// sound, those a player skips included.
    ///
    /// ⚠️ **NOT THROUGH `AVAssetReader`**: it leaves out whole groups of hidden
    /// pictures, 15 of 180 in a clip trimmed by copy. This follows the file's own
    /// table of samples and takes their bytes from the file.
    private func stored(_ kind: AVMediaType, in file: URL) async throws -> [Data] {
        let track = try #require(try await AVURLAsset(url: file).loadTracks(withMediaType: kind).first)
        let cursor = try #require(track.makeSampleCursorAtFirstSampleInDecodeOrder())
        let bytes = try Data(contentsOf: file)
        var found: [Data] = []
        repeat {
            let place = cursor.currentSampleStorageRange
            try #require(place.offset >= 0, "the sample is in one piece")
            found.append(bytes.subdata(in: Int(place.offset)..<Int(place.offset + place.length)))
        } while cursor.stepInDecodeOrder(byCount: 1) == 1
        return found
    }
}
