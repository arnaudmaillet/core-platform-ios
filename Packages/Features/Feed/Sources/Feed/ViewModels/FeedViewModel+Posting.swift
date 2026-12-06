import CoreModels
import Foundation
import ThreadKit

/// The page's own comments (#2651, #2759, #2760): the emote strip's
/// reactions and the quick composer's comments, posted as the viewer. Once
/// posted each joins the post's comments here too (`didPost`), and the
/// surface on show plays it next.
extension FeedViewModel {
    /// The footer's emote strip (#2651): the emote posted as a comment of its own.
    public func react(_ text: String, to id: PostID) {
        Task { try? await postComment(text, to: id) }
    }

    /// A top-level comment of `text` on `id`, as the viewer. One key per
    /// comment: a quick comment has no retry of its own — a failure keeps
    /// the words in the composer, and sending again is a new comment.
    public func postComment(_ text: String, to id: PostID) async throws {
        guard let commentsProvider else { throw CommentsError.transport(message: "no comments source") }
        let entry = try await commentsProvider.addComment(text, to: id, parentID: nil, commentID: UUID().uuidString)
        didPost(entry, to: id)
    }

    /// Whether the page's comments take a voice (#2309): the source uploads
    /// a take.
    public var acceptsVoiceComments: Bool { commentsProvider?.uploadsCommentVoices ?? false }

    /// A voice comment on `id`: the take uploaded, then the comment carrying
    /// it, with the words typed so far as its body — under one key (#795).
    public func postVoiceComment(_ take: CommentVoiceTake, text: String, to id: PostID) async throws {
        guard let commentsProvider else { throw CommentsError.transport(message: "no comments source") }
        let key = UUID().uuidString
        let voice = try await commentsProvider.uploadCommentVoice(take, commentID: key)
        let entry = try await commentsProvider.addComment(
            text, attachment: .voice(voice), to: id, parentID: nil, commentID: key
        )
        didPost(entry, to: id)
    }
}
