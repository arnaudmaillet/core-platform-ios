import CoreNavigation
import DesignSystem
import PostGrid
import UIKit

/// A comment's ♥, tapped (#637, #3084, #3095): the member gate, the view
/// model's like, and what the viewer is told when it cannot land.
extension CommentStream {
    func likeTapped(_ commentID: String) {
        MemberGates.toggle(.comment, from: host, isOn: { [weak self] in self?.host.viewModel.isCommentLiked(commentID) ?? false }, flip: { [weak self] in
            guard let self else { return }
            let viewModel = host.viewModel
            // No like reaches the server (#3095, backend#1013): said, as a
            // post's ♥ says it, rather than a heart that fills and empties.
            guard viewModel.savesCommentLikes else {
                Haptics.play(.error)
                return LikesUnavailable.say(from: host)
            }
            viewModel.onCommentLikeFailed = { [weak host = host] in
                guard let host else { return }
                Feedback.failure("Couldn't like this comment", from: host)
            }
            // Turned on at the optimistic flip (#1885).
            if viewModel.likeComment(commentID: commentID) { Haptics.play(.toggleOn) }
        })
    }
}
