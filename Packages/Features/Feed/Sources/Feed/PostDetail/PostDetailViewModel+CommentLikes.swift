import Foundation
import ThreadKit

// MARK: - Comment likes

extension PostDetailViewModel {
    /// The viewer's tap on a comment's ♥ (#637), shown at once and taken back
    /// if it does not land. Re-emits so the row shows it; nothing re-ranks on
    /// a tap — Popular is the server's.
    ///
    /// - **With `-economy`**: every tap stakes a point, final; one in flight
    ///   per comment, the taps meanwhile dropped.
    /// - **One like per viewer** (#3084, `togglesCommentLikes`; free since
    ///   #3095, the economy paused): a tap gives
    ///   the like, a second takes it back; rapid taps settle on the last
    ///   tap's intent (`settleCommentLike`). Where no take-back reaches the
    ///   server (backend#1012), a liked comment's tap does nothing.
    ///
    /// Whether the like was turned on: the point added, its call on its way.
    @discardableResult
    public func likeComment(commentID: String) -> Bool {
        guard togglesCommentLikes else { return addCommentLike(commentID) }
        guard let commentLiking, commentLiking.savesCommentLikes, !isUnavailable else { return false }
        let before = commentLikes[commentID] ?? CommentLikes(count: 0, mine: 0)
        let gives = before.mine == 0
        guard gives || commentLiking.takesBackCommentLikes else { return false }
        commentLikes[commentID] = gives
            ? CommentLikes(count: before.count + 1, mine: 1)
            : CommentLikes(count: max(0, before.count - before.mine), mine: 0)
        emitComments()
        // A call on its way answers for this tap too, once it lands.
        if !commentLikesInFlight.contains(commentID) { settleCommentLike(commentID, held: before.mine) }
        return gives
    }

    /// Whether a comment's like can be saved at all (#3095): not on the
    /// fleet while the economy is paused (backend#1013).
    var savesCommentLikes: Bool { commentLiking?.savesCommentLikes ?? false }

    /// Whether the viewer has a point on the comment.
    public func isCommentLiked(_ commentID: String) -> Bool {
        (commentLikes[commentID]?.mine ?? 0) > 0
    }

    /// One more like, final: the rule before #3084.
    private func addCommentLike(_ commentID: String) -> Bool {
        guard let commentLiking, !commentLikesInFlight.contains(commentID), !isUnavailable else { return false }
        let before = commentLikes[commentID] ?? CommentLikes(count: 0, mine: 0)
        commentLikes[commentID] = CommentLikes(count: before.count + 1, mine: before.mine + 1)
        commentLikesInFlight.insert(commentID)
        emitComments()
        Task { [weak self] in
            let landed = (try? await commentLiking.likeComment(commentID)) != nil
            guard let self else { return }
            self.commentLikesInFlight.remove(commentID)
            guard !landed, let now = self.commentLikes[commentID] else { return }
            self.commentLikes[commentID] = CommentLikes(count: max(0, now.count - 1), mine: max(0, now.mine - 1))
            self.emitComments()
        }
        return true
    }

    /// Brings the server to what the row shows, one call at a time: the
    /// server holds `held` of the viewer's likes; the row says liked or not.
    /// A like or a take-back goes, and once it lands the row is read again —
    /// the viewer may have changed their mind meanwhile, and the next call
    /// goes. A call that fails puts the row back on what the server holds.
    private func settleCommentLike(_ commentID: String, held: Int64) {
        guard let commentLiking else { return }
        let wants = (commentLikes[commentID]?.mine ?? 0) > 0
        guard wants != (held > 0) else {
            commentLikesInFlight.remove(commentID)
            return
        }
        commentLikesInFlight.insert(commentID)
        Task { [weak self] in
            let landed: Bool
            if wants {
                landed = (try? await commentLiking.likeComment(commentID)) != nil
            } else {
                landed = (try? await commentLiking.takeBackCommentLike(commentID, likes: Int(held))) != nil
            }
            guard let self else { return }
            if landed { return self.settleCommentLike(commentID, held: wants ? 1 : 0) }
            self.commentLikesInFlight.remove(commentID)
            guard let shown = self.commentLikes[commentID], (shown.mine > 0) != (held > 0) else { return }
            self.commentLikes[commentID] = CommentLikes(count: max(0, shown.count - shown.mine + held), mine: held)
            self.emitComments()
            if wants { self.onCommentLikeFailed?() }
        }
    }
}
