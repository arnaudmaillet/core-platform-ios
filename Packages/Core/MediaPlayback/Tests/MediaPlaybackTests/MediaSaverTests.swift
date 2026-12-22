import AVFoundation
import CoreGraphics
import Foundation
import ImageIO
import MediaPlaybackFixtures
import Testing
import UniformTypeIdentifiers
@testable import MediaPlayback

/// A post saved to Photos (#3111): what lands in the library, for a photograph,
/// a clip and a whole collection, with the credit and without; and that no path
/// carries where or when it was shot.
@Suite(.exclusiveMediaWork)
struct MediaSaverTests {
    /// Keeps what it was handed, files copied: a save's own are gone with it.
    private final class Library: PhotoLibrarySaving, @unchecked Sendable {
        enum Kept {
            case photo(Data)
            case film(URL, namesItsShot: Bool)
        }

        private let lock = NSLock()
        private var _kept: [Kept] = []
        private var _changes = 0
        var kept: [Kept] { lock.withLock { _kept } }
        var changes: Int { lock.withLock { _changes } }

        func requestAccess() async -> Bool { true }

        func save(_ copies: [PhotoLibraryCopy]) async throws {
            let new: [Kept] = try copies.map { copy in
                switch copy {
                case .photo(let data): return .photo(data)
                case .video(let file, let source):
                    let own = FileManager.default.temporaryDirectory
                        .appendingPathComponent("library-\(UUID().uuidString).mp4")
                    try FileManager.default.copyItem(at: file, to: own)
                    return .film(own, namesItsShot: source != nil)
                }
            }
            lock.withLock {
                _kept += new
                _changes += 1
            }
        }
    }

    private struct Films: VideoSource {
        var files: [URL: URL] = [:]
        func playableURL(for url: URL) async throws -> URL { files[url] ?? url }
    }

    private static let credit = MediaCredit(handle: "ava.moreau")
    private static let picture = URL(string: "https://example.test/a.jpg")!

    private func saver(_ library: Library, picture: Data = Data(), films: Films = Films()) -> MediaSaver {
        MediaSaver(library: library, fetchPicture: { _ in picture }, films: films)
    }

    // MARK: - Photographs

    /// A flat photograph saying where and when it was taken, turned as a phone
    /// held upright writes it when `turned`.
    private static func shot(width: Int = 1_200, height: Int = 800, turned: Bool = false) throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.1, green: 0.3, blue: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        let place: [CFString: Any] = [
            kCGImagePropertyGPSLatitude: 48.8566, kCGImagePropertyGPSLatitudeRef: "N",
            kCGImagePropertyGPSLongitude: 2.3522, kCGImagePropertyGPSLongitudeRef: "E"
        ]
        let properties: [CFString: Any] = [
            kCGImagePropertyGPSDictionary: place,
            kCGImagePropertyExifDictionary: [kCGImagePropertyExifDateTimeOriginal: "2026:05:04 10:11:12"],
            kCGImagePropertyTIFFDictionary: [kCGImagePropertyTIFFModel: "iPhone 99 Pro"],
            kCGImagePropertyOrientation: turned ? 6 : 1
        ]
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data, UTType.jpeg.identifier as CFString, 1, nil
        ))
        CGImageDestinationAddImage(destination, try #require(context.makeImage()), properties as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    /// `data` read back: its size, what it says of the shot, and its brightest
    /// value inside `box` (shares of the picture, y down).
    private static func read(_ data: Data, box: CGRect) throws -> (size: CGSize, traces: [String], brightest: Int) {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let said = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        var traces: [String] = []
        if said[kCGImagePropertyGPSDictionary] != nil { traces.append("a position") }
        let exif = said[kCGImagePropertyExifDictionary] as? [CFString: Any] ?? [:]
        if exif[kCGImagePropertyExifDateTimeOriginal] != nil { traces.append("a date") }
        traces += ["2026:05:04", "iPhone 99 Pro"].filter { data.range(of: Data($0.utf8)) != nil }
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return (CGSize(width: image.width, height: image.height), traces, try brightest(of: image, in: box))
    }

    private static func brightest(of image: CGImage, in box: CGRect) throws -> Int {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        var brightest = 0
        for y in Int(box.minY * CGFloat(height))..<Int(box.maxY * CGFloat(height)) {
            for x in Int(box.minX * CGFloat(width))..<Int(box.maxX * CGFloat(width)) {
                brightest = max(brightest, Int(bytes[(y * width + x) * 4]))
            }
        }
        return brightest
    }

    /// Where the mark stands, and the rest of the picture's foot.
    private static let corner = CGRect(x: 0.5, y: 0.88, width: 0.5, height: 0.12)
    private static let elsewhere = CGRect(x: 0, y: 0, width: 1, height: 0.8)

    private func savedPhoto(_ data: Data, credit: MediaCredit?) async throws -> Data {
        let library = Library()
        let order = MediaSaveOrder(pieces: [.picture(Self.picture)], credit: credit, keepsSound: false)
        let receipt = try await saver(library, picture: data).save(order) { _ in }
        #expect(receipt == MediaSaveReceipt(count: 1, leftSoundOut: false))
        guard case .photo(let saved)? = library.kept.first else { throw MediaSaveError.unreadable }
        return saved
    }

    @Test func aPhotographIsSavedWithItsAuthorsCreditAtItsCorner() async throws {
        let saved = try Self.read(try await savedPhoto(Self.shot(), credit: Self.credit), box: Self.corner)
        #expect(saved.size == CGSize(width: 1_200, height: 800), "at its full size")
        #expect(saved.brightest > 200, "the mark is white: \(saved.brightest)")
        #expect(saved.traces.isEmpty, "\(saved.traces)")
    }

    @Test func theCreditLeavesTheRestOfThePictureAlone() async throws {
        let saved = try Self.read(try await savedPhoto(Self.shot(), credit: Self.credit), box: Self.elsewhere)
        #expect(saved.brightest < 60, "\(saved.brightest)")
    }

    /// The author's own copy: no mark, and still nothing of the shot.
    @Test func anAuthorsOwnPhotographIsSavedPlainAndSaysNothingOfTheShot() async throws {
        let saved = try Self.read(try await savedPhoto(Self.shot(), credit: nil), box: Self.corner)
        #expect(saved.brightest < 60, "\(saved.brightest)")
        #expect(saved.traces.isEmpty, "\(saved.traces)")
    }

    @Test func aTurnedPhotographIsSavedUpright() async throws {
        let saved = try Self.read(try await savedPhoto(Self.shot(turned: true), credit: Self.credit), box: Self.corner)
        #expect(saved.size == CGSize(width: 800, height: 1_200))
        #expect(saved.brightest > 200, "the mark is on the upright picture: \(saved.brightest)")
    }

    /// The longest handle a profile can have (30) still fits, set smaller.
    @Test(arguments: [
        CGSize(width: 1_080, height: 1_920), CGSize(width: 4_032, height: 3_024), CGSize(width: 320, height: 640)
    ])
    func theCreditNeverLeavesThePicture(size: CGSize) throws {
        let mark = try #require(MediaCredit(handle: String(repeating: "w", count: 30)).mark(on: size))
        #expect(CGRect(origin: .zero, size: size).contains(mark.words), "\(mark.words) in \(size)")
    }

    @Test func theCreditNamesItsAuthorAndTheApp() {
        #expect(Self.credit.text == "@ava.moreau · Yuyu")
    }

    // MARK: - Clips

    private func savedFilm(_ file: URL, credit: MediaCredit?, keepsSound: Bool) async throws
        -> (file: URL, receipt: MediaSaveReceipt) {
        let library = Library()
        let post = URL(string: "https://example.test/clip.mp4")!
        let films = Films(files: [post: file])
        let order = MediaSaveOrder(pieces: [.film(post)], credit: credit, keepsSound: keepsSound)
        let receipt = try await saver(library, films: films).save(order) { _ in }
        guard case .film(let saved, let namesItsShot)? = library.kept.first else { throw MediaSaveError.unreadable }
        #expect(!namesItsShot, "the library is never told where to read a place from")
        return (saved, receipt)
    }

    /// With the credit, without the sound; without, as it is served: neither
    /// says where it was shot.
    @Test(arguments: [true, false])
    func aSavedClipSaysNothingOfTheShot(credited: Bool) async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }

        let saved = try await savedFilm(clip, credit: credited ? Self.credit : nil, keepsSound: !credited)

        let traces = try await ShotClip.traces(in: saved.file)
        #expect(traces.isEmpty, "\(traces)")
        #expect(!saved.receipt.leftSoundOut, "it had no sound to leave out")
    }

    /// A clip with a sound, 640 x 360.
    private static func sounding() async throws -> ExportedVideo {
        let clip = try await ShotClip.write(width: 640, height: 360)
        defer { try? FileManager.default.removeItem(at: clip) }
        let song = VideoSoundtrack(fileURL: try ToneWriter.steady(), title: "Tone")
        return try await VideoExporter().exportAnswering(VideoExportPlan(sourceURL: clip, soundtrack: song))
    }

    @Test func aClipWhoseSoundMayNotGoIsSavedWithoutItAndSaysSo() async throws {
        let clip = try await Self.sounding()
        let saved = try await savedFilm(clip.fileURL, credit: Self.credit, keepsSound: false)

        let asset = AVURLAsset(url: saved.file)
        #expect(try await asset.loadTracks(withMediaType: .audio).isEmpty, "no sound track at all")
        #expect(saved.receipt.leftSoundOut)
        let frame = try await AVAssetImageGenerator(asset: asset).image(at: CMTime(value: 1, timescale: 2)).image
        #expect(CGSize(width: frame.width, height: frame.height) == CGSize(width: 640, height: 360), "at its own size")
        let marked = try Self.brightest(of: frame, in: Self.corner)
        let plain = try Self.brightest(of: frame, in: Self.elsewhere)
        #expect(marked > plain + 60, "\(marked) against \(plain)")
    }

    /// ⚠️ The upload's limits are not a save's (#3114): 1080p would shrink this
    /// one, credited or not.
    @Test(arguments: [true, false])
    func aClipLargerThanAnUploadIsSavedAtItsOwnSize(credited: Bool) async throws {
        let clip = try await ShotClip.write(seconds: 1, width: 3_840, height: 2_160, upright: true)
        defer { try? FileManager.default.removeItem(at: clip) }

        let saved = try await savedFilm(clip, credit: credited ? Self.credit : nil, keepsSound: true)

        let frame = try await AVAssetImageGenerator(asset: AVURLAsset(url: saved.file)).uprightSize()
        #expect(frame == CGSize(width: 2_160, height: 3_840), "\(frame)")
    }

    @Test func aClipWhoseSoundIsItsAuthorsKeepsIt() async throws {
        let clip = try await Self.sounding()
        for credit in [Self.credit, nil] {
            let saved = try await savedFilm(clip.fileURL, credit: credit, keepsSound: true)
            #expect(!saved.receipt.leftSoundOut)
            let sounds = try await AVURLAsset(url: saved.file).loadTracks(withMediaType: .audio)
            #expect(sounds.count == 1)
        }
    }

    // MARK: - A collection, a stream, a stop

    /// ⚠️ An upload over its ceiling is refused, or written again with its
    /// progress starting over. A save has none: one pass, going forward.
    @Test func aSavesProgressNeverStartsOver() async throws {
        let clip = try await Self.sounding()
        let library = Library()
        let heard = Heard()
        let order = MediaSaveOrder(pieces: [.film(clip.fileURL)], credit: Self.credit, keepsSound: true)

        _ = try await saver(library).save(order) { heard.add($0) }

        #expect(heard.all == heard.all.sorted(), "\(heard.all)")
        #expect(heard.all.last == 1)
    }

    @Test func aWholeCollectionLandsInOneChangeInItsOrder() async throws {
        let clip = try await ShotClip.write()
        defer { try? FileManager.default.removeItem(at: clip) }
        let library = Library()
        let heard = Heard()
        let order = MediaSaveOrder(
            pieces: [.picture(Self.picture), .film(clip), .picture(Self.picture)], credit: Self.credit, keepsSound: false
        )

        let receipt = try await saver(library, picture: try Self.shot()).save(order) { heard.add($0) }

        #expect(receipt.count == 3)
        #expect(library.changes == 1, "all of them or none")
        let kinds = library.kept.map { if case .photo = $0 { "photo" } else { "film" } }
        #expect(kinds == ["photo", "film", "photo"])
        #expect(heard.all.last == 1)
    }

    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var fractions: [Double] = []
        func add(_ fraction: Double) { lock.withLock { fractions.append(fraction) } }
        var all: [Double] { lock.withLock { fractions } }
    }

    @Test func aStreamIsRefusedRatherThanSavedBroken() async throws {
        let library = Library()
        let stream = MediaSaveOrder.Piece.film(URL(string: "https://example.test/clip/master.m3u8")!)
        await #expect(throws: MediaSaveError.streamOnly) {
            try await saver(library).save(MediaSaveOrder(pieces: [stream], credit: nil, keepsSound: true)) { _ in }
        }
        #expect(library.changes == 0)
    }

    /// Stopped while its clip downloads, nothing is added.
    @Test func aStoppedSaveAddsNothing() async throws {
        let library = Library()
        let saver = MediaSaver(
            library: library, fetchPicture: { _ in Data() }, films: Films(),
            download: { _, _ in
                try await Task.sleep(for: .seconds(60))
                throw CancellationError()
            }
        )
        let order = MediaSaveOrder(
            pieces: [.film(URL(string: "https://example.test/clip.mp4")!)], credit: nil, keepsSound: true
        )
        let save = Task { try await saver.save(order) { _ in } }
        save.cancel()
        await #expect(throws: CancellationError.self) { try await save.value }
        #expect(library.changes == 0)
    }
}

private extension AVAssetImageGenerator {
    /// The size of its film's picture, the way up it is watched.
    func uprightSize() async throws -> CGSize {
        appliesPreferredTrackTransform = true
        let picture = try await image(at: CMTime(value: 1, timescale: 2)).image
        return CGSize(width: picture.width, height: picture.height)
    }
}
