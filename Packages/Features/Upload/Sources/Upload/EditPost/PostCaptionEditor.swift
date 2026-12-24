import CoreContracts
import CoreModels
import CoreNetworking
import EntityStore
import Foundation

/// What the edit sheet shows of a post (#3109): its words, and enough of the
/// rest to recognise it by.
public struct EditedPostFace: Sendable, Equatable {
    /// What the words belong to. It decides what the sheet says cannot
    /// change, and whether the words may be emptied.
    public enum Content: Sendable, Equatable {
        /// Photos and videos: how many.
        case media(count: Int)
        case text
        /// A text post that speaks, or that shows a channel's card: its words
        /// may go, since the voice or the card stays.
        case voice
        case showcase
    }

    /// As the server keeps it, its mentions as links (`MentionText`); the
    /// app's own copy reads `@handle`.
    public let caption: String
    public let content: Content
    /// The first photo, or the first video's still.
    public let coverURL: URL?
    public let coverAspectRatio: Double

    public init(caption: String, content: Content, coverURL: URL? = nil, coverAspectRatio: Double = 1) {
        self.caption = caption
        self.content = content
        self.coverURL = coverURL
        self.coverAspectRatio = coverAspectRatio
    }

    /// Whether the post still says something without its words.
    public var allowsEmptyCaption: Bool { content != .text }
}

/// A post as the server holds it now, ready to be edited: what an edit sends
/// back with the new words.
public struct EditablePost: Sendable, Equatable {
    public let id: PostID
    public let authorID: ProfileID
    public let face: EditedPostFace
    /// The post's media, field for field as the server gave it.
    let attachments: [Post_V1_MediaAttachmentInput]
}

/// Changes a published post's caption (#3109).
public protocol PostCaptionEditing: Sendable {
    /// What the app already holds of the post, at once; nil when nothing.
    @MainActor func heldFace(of id: PostID) -> EditedPostFace?
    /// The post as the server holds it now.
    func post(_ id: PostID) async throws -> EditablePost
    /// Saves `caption`: shown on every screen at once, and put back if the
    /// server refuses it. Throws a `ComposeError`.
    func save(_ caption: String, of post: EditablePost) async throws
}

/// `post.v1.UpdatePost`, for the caption alone.
///
/// ⚠️ **AN UPDATE REPLACES THE MEDIA TOO, SO IT ALWAYS SENDS IT BACK.** The
/// request has no way to say "the caption only" (asked in
/// core-platform-backend#1015): post.v1 writes the caption AND the attachments
/// it is given. Read in its source, 2026-12-22: an empty list is REFUSED for a
/// carousel (PST-2001) and ERASES the video of a single-video post. So the post
/// is read first and every attachment goes back field for field, its asset
/// included (`asset_id`, the server's own link to the media).
///
/// ⚠️ **READ FROM THE SERVER, NEVER FROM THE APP'S COPY.** `MediaAttachment`
/// drops a clip's duration, and the author's just-published clip plays from a
/// file on this device: sent back, either would be written into the post.
public struct PostCaptionEditor: PostCaptionEditing {
    private let postClient: any Post_V1_PostServiceClientInterface
    private let entities: any PostEntityReading & PostCaptionWriting

    public init(
        postClient: any Post_V1_PostServiceClientInterface,
        entities: any PostEntityReading & PostCaptionWriting
    ) {
        self.postClient = postClient
        self.entities = entities
    }

    @MainActor
    public func heldFace(of id: PostID) -> EditedPostFace? {
        guard let post = entities.post(id)?.post else { return nil }
        let cover = post.attachments.first
        return EditedPostFace(
            caption: post.caption,
            content: Self.content(
                mediaCount: post.attachments.count, hasVoice: post.hasVoice, hasEmbed: post.embed != nil
            ),
            coverURL: cover.flatMap { $0.thumbnailURL ?? $0.url },
            coverAspectRatio: cover?.aspectRatio ?? 1
        )
    }

    public func post(_ id: PostID) async throws -> EditablePost {
        var request = Post_V1_GetPostRequest()
        request.postID = id.rawValue
        let response = await postClient.getPost(request: request, headers: [:])
        guard let view = response.message else {
            throw Self.failure(response.error?.message, response.error.flatMap { NetworkFailure.of($0) })
        }
        let cover = view.attachments.first
        let picture = cover.map { $0.thumbnailURL.isEmpty ? $0.cdnURL : $0.thumbnailURL }
        let hasShape = cover.map { $0.width > 0 && $0.height > 0 } ?? false
        return EditablePost(
            id: PostID(view.postID),
            authorID: ProfileID(view.profileID),
            face: EditedPostFace(
                caption: view.caption,
                content: Self.content(
                    mediaCount: view.attachments.count, hasVoice: PostVoiceWire.voice(in: view) != nil,
                    hasEmbed: PostEmbedWire.embed(in: view) != nil
                ),
                coverURL: picture.flatMap(URL.init(string:)),
                coverAspectRatio: cover.map { hasShape ? Double($0.width) / Double($0.height) : 1 } ?? 1
            ),
            attachments: view.attachments.map(Self.input)
        )
    }

    public func save(_ caption: String, of post: EditablePost) async throws {
        entities.editCaption(MentionText.shown(caption), of: post.id)
        var request = Post_V1_UpdatePostRequest()
        request.postID = post.id.rawValue
        request.profileID = post.authorID.rawValue
        request.caption = caption
        request.attachments = post.attachments
        let response = await postClient.updatePost(request: request, headers: [:])
        guard let error = response.error else { return }
        entities.revertCaption(to: MentionText.shown(post.face.caption), of: post.id)
        throw Self.failure(error.message, NetworkFailure.of(error))
    }

    static func content(mediaCount: Int, hasVoice: Bool, hasEmbed: Bool) -> EditedPostFace.Content {
        if mediaCount > 0 { return .media(count: mediaCount) }
        if hasEmbed { return .showcase }
        return hasVoice ? .voice : .text
    }

    /// The same attachment, on its way back.
    static func input(from view: Post_V1_MediaAttachmentView) -> Post_V1_MediaAttachmentInput {
        var input = Post_V1_MediaAttachmentInput()
        input.cdnURL = view.cdnURL
        input.mimeType = view.mimeType
        input.width = view.width
        input.height = view.height
        input.thumbnailURL = view.thumbnailURL
        input.durationSeconds = view.durationSeconds
        input.assetID = view.assetID
        return input
    }

    private static func failure(_ said: String?, _ failure: NetworkFailure?) -> ComposeError {
        let message = said ?? "no answer"
        // Someone the new words mention doesn't take mentions from the
        // author: checked on an edit as on a new post (#397).
        if message.contains("PST-1009") { return .mentionRefused }
        return .transport(message, failure: failure)
    }
}
