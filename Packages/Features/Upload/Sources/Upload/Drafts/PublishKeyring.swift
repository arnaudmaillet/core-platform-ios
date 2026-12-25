import Foundation
import MediaPlayback

/// The idempotency keys of one post in the making (#795): one for each
/// picture's upload, one for the post. A retry of the same post hands the same
/// keys back, so what the server already has is answered, not made twice. And,
/// under each, what the post already did for that picture (#3158): what the
/// server has of it, and the video made ready.
///
/// ⚠️ THEY BELONG TO THE POST, NOT TO A SCREEN (#3106). Written beside the
/// stored copy (`MediaDraftWork.writePublishKeys`), they outlive the app: a
/// publish whose answer was lost with the process is retried, from the draft,
/// under the keys it went out with.
@MainActor
final class PublishKeyring {
    private struct Upload: Codable, Equatable {
        /// The picture's edits when the key was made.
        ///
        /// ⚠️ A CHANGED PICTURE IS ANOTHER UPLOAD: under the old key it would
        /// be answered with the picture as it was.
        var edits: String
        var key: String
        /// The library's picture when its author last pressed Post.
        ///
        /// ⚠️ NOT PART OF THE KEY. Changed in Photos since, it is sent again;
        /// but the post's own key holds this one, and a post whose answer was
        /// lost must stay the same post.
        var version: String?
        /// Whether its file carried the post's song (`Item.holdsSound`). Not
        /// part of the key either.
        var holdsSound: Bool?
        /// Its files, by their own upload key: a photo's one, a clip's two.
        var sizes: [String: UInt64]?
        var sent: [String: SentFile]?
        /// The clip made ready, its file kept beside the post
        /// (`MediaDraftFolder.prepared`).
        var film: ExportedVideo.Facts?

        var isMade: Bool { sizes?.isEmpty == false }
        mutating func startAgain() { (sizes, sent, film) = (nil, nil, nil) }
    }

    private struct Stored: Codable {
        var uploads: [String: Upload]
        var post: PublishIntentKey.Held?
    }

    /// One picture, clip or recording of the post, as it is now.
    struct Item {
        let id: String
        var edits = MediaEdits.untouched
        /// A clip alone in its post carries the song in its file, one among
        /// others does not (#3113): the same edits, another film.
        var holdsSound = false
        /// See `MediaLibraryReading.version(of:)`.
        var version: String?
    }

    private var uploads: [String: Upload] = [:]
    private var post = PublishIntentKey()
    /// Called when a key was made or dropped: they are worth writing again.
    var onChange: (() -> Void)?

    init() {}

    /// The key for the upload of item `id` as `edits` leaves it.
    func uploadKey(for id: String, edits: MediaEdits) -> String {
        let signature = Self.signature(of: edits)
        if let upload = uploads[id], upload.edits == signature { return upload.key }
        let upload = Upload(edits: signature, key: UUID().uuidString)
        uploads[id] = upload
        onChange?()
        return upload.key
    }

    private static func signature(of edits: MediaEdits) -> String {
        // A song by its name, not its path: the path changes when the draft is
        // stored, and again with the app's container.
        var portable = edits
        if let song = edits.soundtrack {
            portable.soundtrack?.fileURL = URL(fileURLWithPath: "/" + song.fileURL.lastPathComponent)
            // What the post names it by is the post's, not the file's (#3113).
            portable.soundtrack?.link = nil
        }
        return portable.signature
    }

    /// The post is made of `items` and nothing else: what was done for others,
    /// or for these before they were changed, is not its own any more.
    func hold(_ items: [Item]) {
        let kept = Set(items.map(\.id))
        uploads = uploads.filter { kept.contains($0.key) }
        for item in items {
            _ = uploadKey(for: item.id, edits: item.edits)
            if uploads[item.id]?.holdsSound ?? false != item.holdsSound { uploads[item.id]?.startAgain() }
            uploads[item.id]?.holdsSound = item.holdsSound
            guard let version = item.version, uploads[item.id]?.version != version else { continue }
            uploads[item.id]?.startAgain()
            uploads[item.id]?.version = version
        }
        onChange?()
    }

    /// The key for a post holding `content`.
    func postKey(for content: String) -> String {
        let key = post.key(for: content)
        onChange?()
        return key
    }

    /// The post is up: the same pictures again are another post.
    func settle() {
        post.settle()
        uploads = [:]
        onChange?()
    }

    // MARK: - What is done already

    func sentFile(for key: String) -> SentFile? { uploads.values.lazy.compactMap { $0.sent?[key] }.first }

    func keep(_ file: SentFile, for key: String) {
        change(key) { $0.sent = ($0.sent ?? [:]).merging([key: file]) { $1 } }
    }

    func forgetSentFile(for key: String) { change(key) { $0.sent?[key] = nil } }

    /// The server took a file back without saying which.
    func forgetSentFiles() {
        for id in uploads.keys { uploads[id]?.sent = nil }
        onChange?()
    }

    func keepSizes(_ sizes: [String: UInt64]) {
        for (key, size) in sizes {
            change(key) { $0.sizes = ($0.sizes ?? [:]).merging([key: size]) { $1 } }
        }
    }

    func film(for key: String) -> ExportedVideo.Facts? { uploads.values.first { $0.key == key }?.film }
    func keep(_ film: ExportedVideo.Facts?, for key: String) { change(key) { $0.film = film } }
    /// The upload keys of the clips made ready.
    var filmKeys: [String] { uploads.values.filter { $0.film != nil }.map(\.key) }

    /// The item whose file goes under `key`: a clip's still has one of its own,
    /// made from the clip's (`PickedVideo.posterUploadKey`).
    private func change(_ key: String, _ body: (inout Upload) -> Void) {
        guard var (id, upload) = uploads.first(where: { key.hasPrefix($0.value.key) }) else { return }
        body(&upload)
        uploads[id] = upload
        onChange?()
    }

    /// How much of the post's media is done, 0 to 1, by what has really
    /// arrived. A file not made yet weighs as much as the others do.
    var mediaShare: Double {
        let made = uploads.values.filter(\.isMade)
        guard !made.isEmpty else { return 0 }
        let bytes = made.reduce(0.0) { $0 + Double($1.sizes?.values.reduce(0, +) ?? 0) }
        let arrived = made.reduce(0.0) { total, upload in
            let there = upload.sizes?.filter { upload.sent?[$0.key] != nil } ?? [:]
            return total + Double(there.values.reduce(0, +))
        }
        let madeShare = Double(made.count) / Double(uploads.count)
        return PostMediaSender.share(
            made: madeShare, sent: bytes > 0 ? arrived / bytes * madeShare : 0,
            hasVideo: made.contains { ($0.sizes?.count ?? 0) > 1 }
        )
    }

    // MARK: - Beside the stored post

    var data: Data? {
        guard !uploads.isEmpty || post.held != nil else { return nil }
        return try? JSONEncoder().encode(Stored(uploads: uploads, post: post.held))
    }

    func restore(_ data: Data) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        uploads = stored.uploads
        post = PublishIntentKey(held: stored.post)
    }
}
