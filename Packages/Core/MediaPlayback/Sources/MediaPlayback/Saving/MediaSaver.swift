import AVFoundation
import Foundation

/// What to put in the photo library, and how it is dressed (#3111).
public struct MediaSaveOrder: Sendable, Equatable {
    /// One photograph or one clip, by the URL the reader is served.
    public enum Piece: Sendable, Equatable {
        case picture(URL)
        case film(URL)
    }

    /// In the author's order.
    public let pieces: [Piece]
    /// The author's mark, or nil for a post its own author saves.
    public let credit: MediaCredit?
    /// False: the clips go without their sound.
    public let keepsSound: Bool

    public init(pieces: [Piece], credit: MediaCredit?, keepsSound: Bool) {
        self.pieces = pieces
        self.credit = credit
        self.keepsSound = keepsSound
    }
}

/// What was saved.
public struct MediaSaveReceipt: Sendable, Equatable {
    public let count: Int
    /// Whether a sound that was there was left out — what the viewer is told.
    /// False for a clip that had none.
    public let leftSoundOut: Bool

    public init(count: Int, leftSoundOut: Bool) {
        self.count = count
        self.leftSoundOut = leftSoundOut
    }
}

public enum MediaSaveError: Error, Equatable {
    /// The file served is not a picture or a clip that can be opened.
    case unreadable
    /// The clip is only served as a stream, which cannot become a file.
    case streamOnly
}

/// Saves a post's media to the photo library: a seam, so a screen's tests
/// neither download, encode nor touch the library.
public protocol MediaSaving: Sendable {
    /// Asks for add-only access, prompting the first time.
    func requestAccess() async -> Bool
    /// Saves every piece in one change, all of them or none. `progress` hears
    /// 0 to 1; cancelling the task stops it before anything is added.
    func save(
        _ order: MediaSaveOrder, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> MediaSaveReceipt
}

/// The real one: reads each piece at the best quality the reader is served,
/// draws the credit on it, and hands the files to the library (#3111).
///
/// ⚠️ **NOTHING SAVED SAYS WHERE OR WHEN IT WAS SHOT (#3099), ON ANY PATH.** A
/// photograph is written again from its pixels (`SavedPicture`); a clip always
/// goes through `VideoExporter`, whose every path writes none of it, even one
/// saved exactly as it is served; and no copy names a clip its place could be
/// read from (`shotAs: nil`).
public struct MediaSaver: MediaSaving {
    /// Fetches a remote clip into a file of ours, saying how far it is.
    public typealias Download = @Sendable (
        _ url: URL, _ progress: @escaping @Sendable (Double) -> Void
    ) async throws -> UploadMediaFile

    private let library: any PhotoLibrarySaving
    private let fetchPicture: @Sendable (URL) async throws -> Data
    private let films: any VideoSource
    private let download: Download
    private let exporter: VideoExporter

    /// - Parameters:
    ///   - fetchPicture: the encoded bytes of a picture, at its full size.
    ///   - films: where a clip's URL plays from (`VideoPlaybackController`'s).
    ///   - exporter: ⚠️ NO CEILING ON ITS FILES. The backend's is for uploads
    ///     (#3114): here it would squeeze a clip past a minute, refuse one past
    ///     six, and write some twice, their progress starting over.
    public init(
        library: any PhotoLibrarySaving = PhotoLibrarySaver(),
        fetchPicture: @escaping @Sendable (URL) async throws -> Data,
        films: any VideoSource,
        exporter: VideoExporter = VideoExporter(largestFile: .max),
        download: @escaping Download = FilmDownload.run
    ) {
        self.library = library
        self.fetchPicture = fetchPicture
        self.films = films
        self.exporter = exporter
        self.download = download
    }

    public func requestAccess() async -> Bool { await library.requestAccess() }

    public func save(
        _ order: MediaSaveOrder, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> MediaSaveReceipt {
        var copies: [PhotoLibraryCopy] = []
        // Each one owns its file until the library has read it (`UploadMediaFile`).
        var exports: [ExportedVideo] = []
        var leftSoundOut = false
        let share = 1 / Double(max(order.pieces.count, 1))
        for (index, piece) in order.pieces.enumerated() {
            let done = Double(index) * share
            let step: @Sendable (Double) -> Void = { progress(done + min(max($0, 0), 1) * share) }
            switch piece {
            case .picture(let url):
                let bytes = try await fetchPicture(url)
                copies.append(.photo(try SavedPicture.encoded(bytes, credit: order.credit)))
                step(1)
            case .film(let url):
                let film = try await self.film(at: url, for: order, progress: step)
                leftSoundOut = leftSoundOut || film.leftSoundOut
                exports.append(film.exported)
                copies.append(.video(film.exported.fileURL, shotAs: nil))
            }
            try Task.checkCancellation()
        }
        try await library.save(copies)
        withExtendedLifetime(exports) {}
        return MediaSaveReceipt(count: copies.count, leftSoundOut: leftSoundOut)
    }

    /// Whether `url` names a stream (an HLS manifest) rather than a file: it
    /// plays, and no copy can be made of it.
    public static func isStream(_ url: URL) -> Bool {
        url.pathExtension.lowercased() == "m3u8"
    }

    private func film(
        at url: URL, for order: MediaSaveOrder, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> (exported: ExportedVideo, leftSoundOut: Bool) {
        let served = try await films.playableURL(for: url)
        guard !Self.isStream(served) else { throw MediaSaveError.streamOnly }
        // A clip already on the device has nothing to download.
        let downloaded = served.isFileURL ? nil : try await download(served) { progress($0 / 2) }
        let started = downloaded == nil ? 0.0 : 0.5
        let file = downloaded?.url ?? served

        let asset = AVURLAsset(url: file)
        guard let picture = try? await asset.loadTracks(withMediaType: .video).first,
              let natural = try? await picture.load(.naturalSize),
              let turn = try? await picture.load(.preferredTransform)
        else { throw MediaSaveError.unreadable }
        let sounds = (try? await asset.loadTracks(withMediaType: .audio)) ?? []
        let keepsSound = order.keepsSound || sounds.isEmpty
        let upright = natural.applying(turn)
        let mark = order.credit?.mark(on: CGSize(width: abs(upright.width), height: abs(upright.height)))

        func plan(preset: String) -> VideoExportPlan {
            VideoExportPlan(
                sourceURL: file, preset: preset,
                finish: FrameFinish(overlays: mark.map { [$0.overlay] } ?? []),
                artwork: mark?.artwork, keepsSound: keepsSound
            )
        }
        let step: @Sendable (Double) -> Void = { progress(started + $0 * (1 - started)) }
        // Drawn on, it is encoded again at the best the phone has. Untouched, it
        // is copied as it is, less what its file says of the shot; a codec an
        // MP4 cannot carry is encoded after all.
        let exported: ExportedVideo
        if mark == nil, keepsSound {
            do {
                exported = try await exporter.export(plan(preset: AVAssetExportPresetPassthrough), progress: step)
            } catch VideoExportError.exportFailed {
                exported = try await exporter.export(plan(preset: AVAssetExportPresetHighestQuality), progress: step)
            }
        } else {
            exported = try await exporter.export(plan(preset: AVAssetExportPresetHighestQuality), progress: step)
        }
        withExtendedLifetime(downloaded) {}
        return (exported, !keepsSound)
    }
}
