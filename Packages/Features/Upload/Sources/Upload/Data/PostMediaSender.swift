import CoreModels
import CoreNetworking
import CryptoKit
import Foundation
import MediaCore
import MediaPlayback
import OSLog
import Synchronization
import UIKit

/// The media half of a publish (#3107): every picture encoded and every clip
/// exported, its still with it, then all of it sent.
///
/// ⚠️ **ALL OF IT IS MADE BEFORE ANY OF IT IS SENT, AND ALL OF IT IS SENT AT
/// ONCE.** The app may be left, and the phone locked, a second after "Post".
/// What was begun by then goes on without the app; what was not has the little
/// time iOS gives a woken app: a frame can hardly be read there, and an upload
/// begun there is sent when iOS likes, which was seen to be when the app was
/// opened again. So nothing waits for anything else: once the bytes are in,
/// the post's creation is all that is left.
struct PostMediaSender: Sendable {
    let encoder: MediaEncoder
    let videoExporter: VideoExporter
    /// How a video's poster still is obtained.
    ///
    /// ⚠️ **INJECTED SEPARATELY FROM `videoExporter`, AND ONLY BECAUSE ITS
    /// FAILURE HAS TO BE EXERCISABLE.** When it cannot be drawn, the clip must
    /// still publish, with a plain picture for its still. A real `VideoExporter`
    /// always succeeds on a file it has just written itself, so that branch is
    /// unreachable through the normal seam — and an unreachable fallback is one
    /// nobody has ever seen run.
    let posterFrame: @Sendable (ExportedVideo) async -> UIImage?
    let uploader: MediaAssetUploader
    private let logger = Logger(subsystem: "cn.wynn.core-platform-ios", category: "compose")

    init(
        encoder: MediaEncoder, videoExporter: VideoExporter,
        posterFrame: @escaping @Sendable (ExportedVideo) async -> UIImage?, uploader: MediaAssetUploader
    ) {
        self.encoder = encoder
        self.videoExporter = videoExporter
        self.posterFrame = posterFrame
        self.uploader = uploader
    }

    /// One piece of the post, on its way or there already.
    private struct Piece: Sendable {
        /// Its files, what stands for it in the feed first: a clip's still ahead
        /// of the clip, a photo alone.
        let files: [PostFile]
        let exported: ExportedVideo?
        /// What is drawn for it before any fetch; nil when nothing was made of
        /// it this time.
        let face: UIImage?
    }

    /// One file of a piece: on the server since an earlier try, or to send.
    private enum PostFile: Sendable {
        case there(SentFile)
        case toSend(Parcel)
    }

    /// One piece, on the server.
    struct Sent: Sendable {
        let attachment: MediaAttachment
        let exported: ExportedVideo?
        /// What is drawn for it, before any fetch.
        let face: UIImage?
    }

    /// All of them, in the post's order.
    struct Delivery: Sendable {
        let pieces: [Sent]
        /// Whether any file was not sent this time, the server having it.
        let isPartlyFromBefore: Bool
    }

    /// The share of `make` in the media's progress, when there is a clip to
    /// export: about what an export takes of a publish on a fair network. The
    /// rest follows the bytes.
    private static let exportShare = 0.25

    /// The media's progress, by the shares of it made and sent.
    static func share(made: Double, sent: Double, hasVideo: Bool) -> Double {
        let making = hasVideo ? exportShare : 0
        return making * made + (1 - making) * sent
    }

    /// `media` on the server, in its order. `progress`: the share done, 0 to 1,
    /// never less than before.
    ///
    /// `memory`: what an earlier try did (#3158). A file it says is there, and
    /// that the server still has, is not sent; a clip it holds is not exported.
    func send(
        _ media: [ComposeMedia], ownerID: AccountID, memory: (any PostFileMemory)? = nil,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Delivery {
        let hasVideo = media.contains { if case .video = $0 { true } else { false } }
        let there = try await filesThere(media.flatMap(\.uploadKeys), memory)
        let pieces = try await make(media, there: there, memory) {
            progress(Self.share(made: $0, sent: 0, hasVideo: hasVideo))
        }
        // Said once more: no upload is begun for a post taken back meanwhile.
        try Task.checkCancellation()
        let sent = try await upload(pieces, ownerID: ownerID, memory) {
            progress(Self.share(made: 1, sent: $0, hasVideo: hasVideo))
        }
        return Delivery(pieces: sent, isPartlyFromBefore: !there.isEmpty)
    }

    // MARK: - What is there already

    /// The files under `keys` the server has, by their key: asked before
    /// anything is made, for one it lost to be made and sent like the others.
    private func filesThere(_ keys: [String], _ memory: (any PostFileMemory)?) async throws -> [String: SentFile] {
        guard let memory else { return [:] }
        let there = try await withThrowingTaskGroup(of: (String, SentFile?).self) { group in
            for key in keys {
                guard let file = await memory.sentFile(for: key) else { continue }
                group.addTask { (key, try await stillThere(file)) }
            }
            var there: [String: SentFile] = [:]
            for try await (key, file) in group {
                there[key] = file
                if file == nil { await memory.forgetSentFile(for: key) }
            }
            return there
        }
        if !there.isEmpty { PublishTrace.note("\(there.count) files there already") }
        return there
    }

    /// `file` where it is delivered from now; nil when the server lost it.
    private func stillThere(_ file: SentFile) async throws -> SentFile? {
        do {
            switch try await uploader.presence(of: file.assetID) {
            case .here(let url):
                var file = file
                file.url = url ?? file.url
                return file
            case .gone:
                PublishTrace.note("asset \(file.assetID) is gone, sent again")
                return nil
            }
        } catch let error as MediaAssetUploader.UploadError {
            throw ComposeError.media("A photo or video couldn't be uploaded.", failure: error.networkFailure)
        }
    }

    // MARK: - Making

    private func make(
        _ media: [ComposeMedia], there: [String: SentFile], _ memory: (any PostFileMemory)?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [Piece] {
        var pieces: [Piece] = []
        for (index, item) in media.enumerated() {
            try Task.checkCancellation()
            switch item {
            case .image(let picked):
                pieces.append(try photo(picked, there: there))
            case .video(let picked):
                pieces.append(try await clip(picked, there: there, memory) { share in
                    progress((Double(index) + share) / Double(media.count))
                })
            }
            progress(Double(index + 1) / Double(media.count))
        }
        await memory?.keepSizes(Dictionary(
            pieces.flatMap(\.files).compactMap { file in
                if case .toSend(let parcel) = file { (parcel.key, parcel.byteSize) } else { nil }
            },
            uniquingKeysWith: { first, _ in first }
        ))
        return pieces
    }

    private func photo(_ picked: PickedImage, there: [String: SentFile]) throws -> Piece {
        let file: PostFile
        if let sent = there[picked.uploadKey] {
            file = .there(sent)
        } else {
            file = .toSend(Parcel("photo", try encoder.encode(picked.image), key: picked.uploadKey))
        }
        return Piece(files: [file], exported: nil, face: picked.image)
    }

    /// A clip and its still. The film is made only when something of it is
    /// still to be sent, or its author keeps a copy; one an earlier try made is
    /// used as it is.
    private func clip(
        _ picked: PickedVideo, there: [String: SentFile], _ memory: (any PostFileMemory)?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> Piece {
        let sentClip = there[picked.uploadKey], sentStill = there[picked.posterUploadKey]
        var film = await memory?.film(for: picked.uploadKey)
        if film != nil {
            PublishTrace.note("video made ready already")
        } else if sentClip == nil || sentStill == nil || picked.isKeptByItsAuthor {
            let exported = try await export(picked, progress: progress)
            film = await memory?.keep(exported, for: picked.uploadKey) ?? exported
        }
        let shown = try await still(of: film, sent: sentStill, key: picked.posterUploadKey)
        let clip: PostFile
        if let sentClip {
            clip = .there(sentClip)
        } else if let film {
            clip = .toSend(Parcel(film, key: picked.uploadKey))
        } else {
            // Never: a clip to send has just been made.
            throw ComposeError.media("One of the videos couldn't be prepared.")
        }
        return Piece(files: [shown.file, clip], exported: film, face: shown.picture)
    }

    private func export(
        _ picked: PickedVideo, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> ExportedVideo {
        let exported: ExportedVideo
        do {
            exported = try await videoExporter.export(picked.plan, progress: progress)
        } catch {
            PublishTrace.note("video not exported, \((error as NSError).domain) \((error as NSError).code)")
            if let advice = (error as? VideoExportError)?.advice { throw ComposeError.videoRefused(advice) }
            // The card says these words to the author (#3107); the cause is ours.
            logger.error("video export failed: \(String(describing: error))")
            throw ComposeError.media("One of the videos couldn't be prepared.")
        }
        // The server refuses a picture with no size (PST-3004).
        guard exported.pixelWidth > 0, exported.pixelHeight > 0 else {
            throw ComposeError.media("Couldn't read the size of one of the videos.")
        }
        PublishTrace.note("video exported, \(exported.byteSize) bytes")
        return exported
    }

    /// A still frame for `thumbnail_url`, uploaded as its own image asset.
    ///
    /// ⚠️ **WITHOUT THIS, `thumbnail_url` IS THE .mp4 — AND THAT IS NOT "NO
    /// PICTURE", IT IS A BLACK FEED.** Every surface resolves a thumbnail
    /// through `ImagePipeline.image(for:)`, whose FETCH of a video URL
    /// *succeeds* — 200 OK, real bytes — and whose decode then fails. So the
    /// scheme-routing fetcher's placeholder-colour rescue never fires (it
    /// catches fetch failures, and the decode is downstream), nothing
    /// negative-caches, and every re-bind downloads the whole clip again through
    /// the image path. Measured consequences: a black snap-feed media area, dark
    /// PostGrid tiles, an empty cover slot in the media toolbar, a blank
    /// map→feed hero flight, and — because both For You and the profile gallery
    /// gate autoplay on `hasCover` — a clip that is **never admitted as an
    /// autoplay candidate**.
    ///
    /// ⚠️ **AND MOCK MODE CANNOT SHOW ANY OF IT.** `MockSocialServices` never
    /// points a `thumbnail_url` at a video; it serves `mock://frame0/…`. The
    /// defect is invisible in the simulator and appears only against a fleet
    /// that really stores what it is given.
    ///
    /// ⚠️ **SO EVERY VIDEO CARRIES ONE (#3134).** The server refuses a video
    /// without a still (PST-3001), and the clip's own address in its place only
    /// passes for one. A clip whose frame can't be drawn takes a plain dark
    /// picture of its size: a picture, and the author's video is not lost over
    /// it. An upload that fails fails the publish, like the clip's own: the
    /// post waits with its reason and its Retry (`PostOutbox`, #3107).
    private func still(
        of film: ExportedVideo?, sent: SentFile?, key: String
    ) async throws -> (file: PostFile, picture: UIImage?) {
        var drawn: UIImage?
        if let film {
            drawn = await posterFrame(film)
            if drawn == nil { logger.warning("no poster frame for the picked video; a plain picture stands in") }
            PublishTrace.note(drawn == nil ? "still not drawn, a plain one stands in" : "still drawn")
        }
        if let sent { return (.there(sent), drawn) }
        let picture = drawn ?? Self.plainStill(width: film?.pixelWidth ?? 1, height: film?.pixelHeight ?? 1)
        return (.toSend(Parcel("still", try encoder.encode(picture), key: key)), picture)
    }

    private static func plainStill(width: Int, height: Int) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        (format.scale, format.opaque) = (1, true)
        let size = CGSize(width: width, height: height)
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor(white: 0.1, alpha: 1).setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    // MARK: - Sending

    /// One file on its way.
    private struct Parcel: Sendable {
        let name: String
        let mimeType: String
        let pixelWidth: Int
        let pixelHeight: Int
        let byteSize: UInt64
        let sha256: String
        let key: String
        let payload: MediaAssetUploader.Payload

        init(_ name: String, _ image: EncodedImage, key: String) {
            (self.name, self.key, payload) = (name, key, .data(image.data))
            (mimeType, pixelWidth, pixelHeight) = (image.mimeType, image.pixelWidth, image.pixelHeight)
            (byteSize, sha256) = (image.byteSize, image.sha256Hex)
        }

        init(_ film: ExportedVideo, key: String) {
            (name, self.key, payload) = ("video", key, .file(film.fileURL))
            (mimeType, pixelWidth, pixelHeight) = (film.mimeType, film.pixelWidth, film.pixelHeight)
            (byteSize, sha256) = (film.byteSize, film.sha256Hex)
        }

        init(recording file: URL, _ data: Data, key: String) {
            (name, self.key, payload) = ("recording", key, .file(file))
            (mimeType, pixelWidth, pixelHeight) = ("audio/mp4", 0, 0)
            byteSize = UInt64(data.count)
            sha256 = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        }
    }

    /// Everything at once, and the answers put back in the carousel's order:
    /// `post.v1` has no per-attachment index, the array's order IS the
    /// carousel's.
    private func upload(
        _ pieces: [Piece], ownerID: AccountID, _ memory: (any PostFileMemory)?,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [Sent] {
        let files = pieces.flatMap(\.files)
        let sizes = files.map { file in
            switch file {
            case .there(let sent): sent.byteSize
            case .toSend(let parcel): parcel.byteSize
            }
        }
        let tally = UploadTally(sizes: sizes, onChange: progress)
        for (index, file) in files.enumerated() { if case .there = file { tally.isIn(index) } }
        var answers = try await withThrowingTaskGroup(of: (Int, SentFile).self) { group in
            for (index, file) in files.enumerated() {
                group.addTask {
                    switch file {
                    case .there(let sent): return (index, sent)
                    case .toSend(let parcel):
                        let sent = try await upload(parcel, ownerID: ownerID) { tally.sent($0, of: index) }
                        await memory?.keep(sent, for: parcel.key)
                        tally.isIn(index)
                        return (index, sent)
                    }
                }
            }
            var sent: [Int: SentFile] = [:]
            for try await (index, file) in group { sent[index] = file }
            return files.indices.compactMap { sent[$0] }[...]
        }
        return try pieces.map { piece in
            let own = answers.prefix(piece.files.count)
            answers = answers.dropFirst(piece.files.count)
            // Never: the group answers for every file, or throws.
            guard let shown = own.first, let file = own.last, own.count == piece.files.count else {
                throw ComposeError.media("A photo or video couldn't be uploaded.")
            }
            return Sent(
                attachment: MediaAttachment(
                    url: file.url, thumbnailURL: shown.url, mimeType: file.mimeType,
                    pixelWidth: file.pixelWidth, pixelHeight: file.pixelHeight, assetID: file.assetID
                ),
                exported: piece.exported, face: piece.face
            )
        }
    }

    private func upload(
        _ parcel: Parcel, ownerID: AccountID, progress: @escaping MediaUploadProgress
    ) async throws -> SentFile {
        let asset = try await upload(
            parcel.payload, ownerID: ownerID, mimeType: parcel.mimeType, sizeBytes: parcel.byteSize,
            sha256: parcel.sha256, idempotencyKey: parcel.key, progress: progress
        )
        PublishTrace.note("\(parcel.name) sent, asset \(asset.assetID)")
        return SentFile(
            assetID: asset.assetID, url: asset.url, mimeType: parcel.mimeType, pixelWidth: parcel.pixelWidth,
            pixelHeight: parcel.pixelHeight, byteSize: parcel.byteSize
        )
    }

    /// A voice post's recording, on the server; `isFromBefore`: since an earlier
    /// try, and not sent this time.
    func send(
        recording file: URL, key: String, ownerID: AccountID, memory: (any PostFileMemory)?
    ) async throws -> (file: SentFile, isFromBefore: Bool) {
        if let sent = try await filesThere([key], memory)[key] { return (sent, true) }
        guard let data = try? Data(contentsOf: file) else {
            throw ComposeError.media("the recording couldn't be read", failure: nil)
        }
        let sent = try await upload(Parcel(recording: file, data, key: key), ownerID: ownerID) { _ in }
        await memory?.keep(sent, for: key)
        return (sent, false)
    }

    /// The shared media.v1 upload dance (`MediaAssetUploader`, shared with the
    /// Messages thread since #681). Returns the asset: its id goes on the
    /// post (#990), its URL is what the entry shows.
    private func upload(
        _ payload: MediaAssetUploader.Payload, ownerID: AccountID, mimeType: String, sizeBytes: UInt64, sha256: String,
        idempotencyKey: String, progress: @escaping MediaUploadProgress
    ) async throws -> MediaAssetUploader.Asset {
        do {
            return try await uploader.upload(
                payload, ownerID: ownerID.rawValue, mimeType: mimeType, sizeBytes: sizeBytes, sha256: sha256,
                idempotencyKey: idempotencyKey, progress: progress
            )
        } catch let error as MediaAssetUploader.UploadError {
            logger.error("media upload failed: \(error.message)")
            throw ComposeError.media("A photo or video couldn't be uploaded.", failure: error.networkFailure)
        }
    }
}

private extension ComposeMedia {
    /// The keys its files go up under.
    var uploadKeys: [String] {
        switch self {
        case .image(let picked): [picked.uploadKey]
        case .video(let picked): [picked.uploadKey, picked.posterUploadKey]
        }
    }
}

/// How much of a post's files has gone, by weight: a video counts for more
/// than the photo beside it.
///
/// ⚠️ NEVER LESS THAN BEFORE. An upload the system starts over is counted from
/// zero again: its share holds until the bytes have caught up.
final class UploadTally: Sendable {
    private struct State {
        var sent: [Double]
        var told = 0.0
    }

    private let sizes: [Double]
    private let state: Mutex<State>
    private let onChange: @Sendable (Double) -> Void

    init(sizes: [UInt64], onChange: @escaping @Sendable (Double) -> Void) {
        // An empty file still counts for something.
        self.sizes = sizes.map { max(Double($0), 1) }
        state = Mutex(State(sent: Array(repeating: 0, count: sizes.count)))
        self.onChange = onChange
    }

    func sent(_ bytes: Int64, of index: Int) { count(Double(bytes), index) }

    /// Whatever its transport said on the way.
    func isIn(_ index: Int) { count(sizes[index], index) }

    private func count(_ bytes: Double, _ index: Int) {
        let news = state.withLock { state -> Double? in
            state.sent[index] = max(state.sent[index], min(bytes, sizes[index]))
            let share = state.sent.reduce(0, +) / sizes.reduce(0, +)
            // A piece of a body is a few kilobytes: not one word for each.
            guard share - state.told >= 0.005 || (share >= 1 && state.told < 1) else { return nil }
            state.told = share
            return share
        }
        if let news { onChange(news) }
    }
}
