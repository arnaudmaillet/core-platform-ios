import Connect
import CoreContracts
import Foundation

/// What `UpdatePost` wrote on a post: ALL of it, the media included, as post.v1
/// does. A client that sends the caption alone sees its media go here too.
struct PostEdit {
    var caption: String
    var attachments: [Post_V1_MediaAttachmentInput]
    var updatedAtMS: Int64
}

/// `post.v1.UpdatePost` (#3109), with the rules read in the service's source
/// (2026-12-22): the author alone, at most 2,200 Unicode scalars, every
/// mentioned person's "Who Can Mention" again, and the attachments REPLACED by
/// the request's — an empty list refused for a carousel (PST-2001) and erasing a
/// single video.
///
/// ⚠️ ONE PLACE KINDER THAN THE FLEET: a carousel of ONE picture is accepted.
/// The app publishes a single photo as a carousel, and the mock serves it so.
extension MockPostAuthoringService {
    static let captionLimit = 2_200

    func updatePost(_ request: Post_V1_UpdatePostRequest) -> Result<Post_V1_CommandResponse, ConnectError> {
        guard let post = storedPost(request.postID) ?? authoredPost(request.postID) else {
            return .failure(ConnectError(code: .notFound, message: "PST-1001: post \(request.postID) not found"))
        }
        guard post.profileID == request.profileID else {
            return .failure(ConnectError(code: .permissionDenied, message: "PST-1005: not the author"))
        }
        guard request.caption.unicodeScalars.count <= Self.captionLimit else {
            return .failure(ConnectError(code: .invalidArgument, message: "PST-9001: caption too long"))
        }
        let refused = Self.mentionedHandles(in: request.caption).first { !mayMention(request.profileID, $0) }
        if let refused {
            return .failure(ConnectError(
                code: .permissionDenied, message: "PST-1009: @\(refused) doesn't allow mentions from you"
            ))
        }
        if post.kind == .carousel, request.attachments.isEmpty {
            return .failure(ConnectError(code: .failedPrecondition, message: "PST-2001: a carousel needs its items"))
        }
        store.setEdit(
            PostEdit(
                caption: request.caption, attachments: request.attachments,
                updatedAtMS: Int64(Date().timeIntervalSince1970 * 1_000)
            ),
            for: request.postID
        )
        var response = Post_V1_CommandResponse()
        response.success = true
        return .success(response)
    }

    /// A post of this session, for a service on its own (a test's).
    private func authoredPost(_ id: String) -> Post_V1_PostView? {
        guard let record = store.record(for: id) else { return nil }
        var view = Post_V1_PostView()
        view.postID = record.postID
        view.profileID = record.profileID
        view.kind = record.media == nil ? .textOnly : .carousel
        return view
    }
}

extension MockSocialServices {
    /// `postID` as it stands, whoever may read it: what a write checks.
    public func storedPost(_ postID: String) -> Post_V1_PostView? {
        var request = Post_V1_GetPostRequest()
        request.postID = postID
        guard case .success(let view) = windowlessPost(request) else { return nil }
        return asServed(view)
    }

    /// `view` as it stands now: under moderation's restriction, and as its
    /// author last left it (`UpdatePost`: the caption and the attachments the
    /// edit sent, nothing else).
    ///
    /// ⚠️ THE RESTRICTION GOES TO EVERY READER, as post.v1 sends it: hiding it
    /// from anyone but the author is the app's job (#3112).
    func asServed(_ view: Post_V1_PostView) -> Post_V1_PostView {
        var view = view
        view.moderation = postStore?.moderation(of: view.postID) ?? .none
        guard let edit = postStore?.edit(for: view.postID) else { return view }
        view.caption = edit.caption
        view.attachments = edit.attachments.map { input in
            var attachment = Post_V1_MediaAttachmentView()
            attachment.cdnURL = input.cdnURL
            attachment.mimeType = input.mimeType
            attachment.width = input.width
            attachment.height = input.height
            attachment.thumbnailURL = input.thumbnailURL
            attachment.durationSeconds = input.durationSeconds
            attachment.assetID = input.assetID
            return attachment
        }
        view.updatedAtMs = edit.updatedAtMS
        return view
    }
}
