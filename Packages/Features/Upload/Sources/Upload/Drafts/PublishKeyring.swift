import CoreModels
import Foundation

/// The idempotency keys of one post in the making (#795): one for each
/// picture's upload, one for the post. A retry of the same post hands the same
/// keys back, so what the server already has is answered, not made twice.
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
    }

    private struct Stored: Codable {
        var uploads: [String: Upload]
        var post: PublishIntentKey.Held?
        var places: [String: PostPlace?]?
    }

    private var uploads: [String: Upload] = [:]
    private var post = PublishIntentKey()
    /// The places the post was given when its author picked none (#3100).
    ///
    /// ⚠️ KEPT WITH THE KEYS, BECAUSE THEY ARE PART OF WHAT THE POST'S KEY
    /// NAMES: read again after a relaunch, from wherever the phone then is, the
    /// same post would go out as another one.
    var places: [String: PostPlace?] = [:] {
        didSet { if places != oldValue { onChange?() } }
    }
    /// Called when a key was made or dropped: they are worth writing again.
    var onChange: (() -> Void)?

    init() {}

    /// The key for the upload of item `id` as `edits` leaves it.
    func uploadKey(for id: String, edits: MediaEdits) -> String {
        // A song by its name, not its path: the path changes when the draft is
        // stored, and again with the app's container.
        var portable = edits
        if let song = edits.soundtrack {
            portable.soundtrack?.fileURL = URL(fileURLWithPath: "/" + song.fileURL.lastPathComponent)
        }
        let signature = portable.signature
        if let upload = uploads[id], upload.edits == signature { return upload.key }
        let upload = Upload(edits: signature, key: UUID().uuidString)
        uploads[id] = upload
        onChange?()
        return upload.key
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
        places = [:]
        onChange?()
    }

    // MARK: - Beside the stored post

    var data: Data? {
        guard !uploads.isEmpty || post.held != nil else { return nil }
        return try? JSONEncoder().encode(Stored(uploads: uploads, post: post.held, places: places))
    }

    func restore(_ data: Data) {
        guard let stored = try? JSONDecoder().decode(Stored.self, from: data) else { return }
        uploads = stored.uploads
        post = PublishIntentKey(held: stored.post)
        places = stored.places ?? [:]
    }
}
