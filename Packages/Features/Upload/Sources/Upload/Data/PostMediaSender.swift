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
    let now: @Sendable () -> Date
    private let logger = Logger(subsystem: "cn.wynn.core-platform-ios", category: "compose")

    init(
        encoder: MediaEncoder, videoExporter: VideoExporter,
        posterFrame: @escaping @Sendable (ExportedVideo) async -> UIImage?, uploader: MediaAssetUploader,
        now: @escaping @Sendable () -> Date
    ) {
        self.encoder = encoder
        self.videoExporter = videoExporter
        self.posterFrame = posterFrame
        self.uploader = uploader
        self.now = now
    }

    /// One piece of the post, ready to go.
    enum Piece: Sendable {
        case image(PickedImage, EncodedImage)
        case video(PickedVideo, ExportedVideo, Still)
    }

    /// A clip's still: drawn, and encoded unless the server has it already.
    struct Still: Sendable {
        let picture: UIImage
        let encoded: EncodedImage?
    }

    /// One piece, on the server.
    struct Sent: Sendable {
        let attachment: MediaAttachment
        let exported: ExportedVideo?
        /// What is drawn for it, before any fetch.
        let face: UIImage
    }

    /// The share of `make` in the media's progress, when there is a clip to
    /// export: about what an export takes of a publish on a fair network. The
    /// rest follows the bytes.
    private static let exportShare = 0.25

    /// `media` on the server, in its order. `progress`: the share done, 0 to 1,
    /// never less than before.
    func send(
        _ media: [ComposeMedia], ownerID: AccountID, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [Sent] {
        let making = media.contains { if case .video = $0 { true } else { false } } ? Self.exportShare : 0
        let pieces = try await make(media) { progress(making * $0) }
        // Said once more: no upload is begun for a post taken back meanwhile.
        try Task.checkCancellation()
        return try await upload(pieces, ownerID: ownerID) { progress(making + (1 - making) * $0) }
    }

    // MARK: - Making

    private func make(_ media: [ComposeMedia], progress: @escaping @Sendable (Double) -> Void) async throws -> [Piece] {
        var pieces: [Piece] = []
        for (index, item) in media.enumerated() {
            try Task.checkCancellation()
            switch item {
            case .image(let picked):
                pieces.append(.image(picked, try encoder.encode(picked.image)))
            case .video(let picked):
                let exported = try await export(picked) { share in
                    progress((Double(index) + share) / Double(media.count))
                }
                pieces.append(.video(picked, exported, try await still(of: exported, for: picked)))
            }
            progress(Double(index + 1) / Double(media.count))
        }
        return pieces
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
    private func still(of exported: ExportedVideo, for picked: PickedVideo) async throws -> Still {
        let drawn = await posterFrame(exported)
        if drawn == nil { logger.warning("no poster frame for the picked video; a plain picture stands in") }
        PublishTrace.note(drawn == nil ? "still not drawn, a plain one stands in" : "still drawn")
        let picture = drawn ?? Self.plainStill(width: exported.pixelWidth, height: exported.pixelHeight)
        return Still(picture: picture, encoded: kept(picked) == nil ? try encoder.encode(picture) : nil)
    }

    /// The still an earlier try, or an earlier process, sent for this clip.
    private func kept(_ picked: PickedVideo) -> SentStill? {
        picked.sentStill.flatMap { $0.isGood(at: now()) ? $0 : nil }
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
        let byteSize: UInt64
        let sha256: String
        let key: String
        let payload: MediaAssetUploader.Payload
        var onSent: (@Sendable (MediaAssetUploader.Asset) async -> Void)?
    }

    /// Everything at once, and the answers put back in the carousel's order:
    /// `post.v1` has no per-attachment index, the array's order IS the
    /// carousel's.
    private func upload(
        _ pieces: [Piece], ownerID: AccountID, progress: @escaping @Sendable (Double) -> Void
    ) async throws -> [Sent] {
        let byPiece = pieces.map(parcels)
        let all = byPiece.flatMap(\.self)
        let tally = UploadTally(sizes: all.map(\.byteSize), onChange: progress)
        let assets = try await withThrowingTaskGroup(of: (Int, MediaAssetUploader.Asset).self) { group in
            for (index, parcel) in all.enumerated() {
                group.addTask {
                    let asset = try await upload(parcel, ownerID: ownerID) { tally.sent($0, of: index) }
                    tally.isIn(index)
                    await parcel.onSent?(asset)
                    return (index, asset)
                }
            }
            var assets: [Int: MediaAssetUploader.Asset] = [:]
            for try await (index, asset) in group { assets[index] = asset }
            return assets
        }
        var next = 0
        return try zip(pieces, byPiece).map { piece, parcels in
            defer { next += parcels.count }
            return try sent(piece, as: (next..<next + parcels.count).compactMap { assets[$0] })
        }
    }

    /// A clip's still leaves ahead of it: small, and what a page shows first.
    private func parcels(_ piece: Piece) -> [Parcel] {
        switch piece {
        case .image(let picked, let encoded):
            return [Parcel(
                name: "photo", mimeType: encoded.mimeType, byteSize: encoded.byteSize, sha256: encoded.sha256Hex,
                key: picked.uploadKey, payload: .data(encoded.data)
            )]
        case .video(let picked, let exported, let still):
            let clip = Parcel(
                name: "video", mimeType: exported.mimeType, byteSize: exported.byteSize, sha256: exported.sha256Hex,
                key: picked.uploadKey, payload: .file(exported.fileURL)
            )
            guard let encoded = still.encoded else { return [clip] }
            return [
                Parcel(
                    name: "still", mimeType: encoded.mimeType, byteSize: encoded.byteSize, sha256: encoded.sha256Hex,
                    key: picked.posterUploadKey, payload: .data(encoded.data),
                    onSent: { [now] asset in
                        await picked.onStillSent?(SentStill(assetID: asset.assetID, url: asset.url, sentAt: now()))
                    }
                ),
                clip
            ]
        }
    }

    private func sent(_ piece: Piece, as assets: [MediaAssetUploader.Asset]) throws -> Sent {
        // Never: the group answers for every parcel, or throws.
        guard let asset = assets.last else { throw ComposeError.media("A photo or video couldn't be uploaded.") }
        switch piece {
        case .image(let picked, let encoded):
            return Sent(
                attachment: MediaAttachment(
                    url: asset.url, thumbnailURL: asset.url, mimeType: encoded.mimeType,
                    pixelWidth: encoded.pixelWidth, pixelHeight: encoded.pixelHeight, assetID: asset.assetID
                ),
                exported: nil, face: picked.image
            )
        case .video(let picked, let exported, let still):
            let stillURL = still.encoded == nil ? kept(picked)?.url ?? picked.sentStill?.url : assets.first?.url
            return Sent(
                attachment: MediaAttachment(
                    url: asset.url, thumbnailURL: stillURL, mimeType: exported.mimeType,
                    pixelWidth: exported.pixelWidth, pixelHeight: exported.pixelHeight, assetID: asset.assetID
                ),
                exported: exported, face: still.picture
            )
        }
    }

    private func upload(
        _ parcel: Parcel, ownerID: AccountID, progress: @escaping MediaUploadProgress
    ) async throws -> MediaAssetUploader.Asset {
        let asset = try await upload(
            parcel.payload, ownerID: ownerID, mimeType: parcel.mimeType, sizeBytes: parcel.byteSize,
            sha256: parcel.sha256, idempotencyKey: parcel.key, progress: progress
        )
        PublishTrace.note("\(parcel.name) sent, asset \(asset.assetID)")
        return asset
    }

    /// The shared media.v1 upload dance (`MediaAssetUploader`, shared with the
    /// Messages thread since #681). Returns the asset: its id goes on the
    /// post (#990), its URL is what the entry shows.
    func upload(
        _ payload: MediaAssetUploader.Payload, ownerID: AccountID, mimeType: String, sizeBytes: UInt64, sha256: String,
        idempotencyKey: String, progress: @escaping MediaUploadProgress = { _ in }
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

/// A clip's still, on the server already (#3107): kept with the post's keys,
/// so a post taken up again sends it no second time.
public struct SentStill: Codable, Equatable, Sendable {
    let assetID: String
    let url: URL
    let sentAt: Date

    /// For as long as the server remembers a post's own key: past a day, a
    /// still that belongs to no post may be gone.
    static let lifetime: TimeInterval = 24 * 3_600

    func isGood(at date: Date) -> Bool { (0..<Self.lifetime).contains(date.timeIntervalSince(sentAt)) }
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
