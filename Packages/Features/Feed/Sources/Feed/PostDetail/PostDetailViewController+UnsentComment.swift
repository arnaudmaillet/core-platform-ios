import CoreModels
import Foundation
import ThreadKit

/// What the comments' field held when its panel left: the words, whom they
/// answer, who was writing them. A recorded take is kept by its own composer
/// (`VoiceComposer.leave`).
struct UnsentComment {
    let text: String
    let replyTarget: (parentID: String, name: String)?
    /// The profile writing them: nobody else's field takes them back.
    let viewer: ProfileID
    /// The send that failed with these very words, if one did: sent again as
    /// they are, they go under the same id (`PostDetailViewModel.unsent`).
    let failedSend: (body: String, parentID: String?, commentID: String)?

    /// A failed send is this text's only while the text is still its own:
    /// edited, it is another comment.
    init(
        text: String, replyTarget: (parentID: String, name: String)?, viewer: ProfileID,
        failedSend: (body: String, parentID: String?, commentID: String)?
    ) {
        self.text = text
        self.replyTarget = replyTarget
        self.viewer = viewer
        let body = text.trimmingCharacters(in: .whitespacesAndNewlines)
        self.failedSend = failedSend.flatMap { $0.body == body ? $0 : nil }
    }
}

extension PostDetailViewController {
    /// The field's words, still to be sent; none over an empty field, or
    /// while the app does not know who writes them.
    var unsentComment: UnsentComment? {
        let text = composeBar.draftText
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let viewer = viewModel.shownIdentity?.profileID else { return nil }
        return UnsentComment(text: text, replyTarget: replyTarget, viewer: viewer, failedSend: viewModel.unsent)
    }

    /// The words back in the field, oldest first, still answering whom the
    /// last of them answered. The keys stay down: the comments were opened,
    /// not the field. False, and nothing changes, over a field in use.
    @discardableResult
    func putBack(_ comments: [UnsentComment]) -> Bool {
        loadViewIfNeeded()
        guard composeBar.draftText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        // A failed send whose comment is there after all did land.
        let missing = comments.filter { comment in
            guard let id = comment.failedSend?.commentID else { return true }
            return !viewModel.comments.contains { $0.id == id }
        }
        guard let last = missing.last else { return true }
        viewModel.unsent = missing.count == 1 ? last.failedSend : nil
        setReplyTarget(last.replyTarget)
        composeBar.draftText = missing.map(\.text).joined(separator: "\n")
        return true
    }

    /// The thread a send goes under: whom the field answers, or none once
    /// that comment is known to be gone — the words go as a plain comment
    /// rather than as a reply to nothing.
    func standingParentID(of target: (parentID: String, name: String)?) -> String? {
        guard let id = target?.parentID, !viewModel.knowsIsGone(id) else { return nil }
        return id
    }
}

extension PostDetailViewModel {
    /// Whether the comment has left the thread, as far as this page knows:
    /// every comment read, and it is not among them. While older ones are
    /// still to come it may be one of those.
    func knowsIsGone(_ commentID: String) -> Bool {
        appliedFirstPageGeneration > 0 && !hasOlderComments && !comments.contains { $0.id == commentID }
    }
}
