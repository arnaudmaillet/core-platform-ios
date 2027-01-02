import CoreModels

/// The words the comments sheets of a feed left unsent, by post and by the
/// profile that wrote them, for as long as that feed stands: a sheet's panel
/// goes with it (#2843).
@MainActor
final class SnapUnsentComments {
    private struct Key: Hashable {
        let post: PostID
        let viewer: ProfileID
    }

    /// Oldest first: a comment that failed, and what was typed while it was on
    /// its way, are two, and neither takes the other's place.
    private var waiting: [Key: [UnsentComment]] = [:]

    /// A sheet has closed over `panel`. Its words are kept — and those of a
    /// send still on its way, should it fail: they come back once, in the
    /// panel open on that post by then, if its field is free, or in the next one.
    func keep(
        from panel: PostDetailViewController, for id: PostID, open: @escaping @MainActor () -> PostDetailViewController?
    ) {
        if let words = panel.unsentComment { waiting[Key(post: id, viewer: words.viewer), default: []].append(words) }
        let model = panel.viewModel
        guard model.isComposing, let viewer = model.shownIdentity?.profileID else { return }
        model.onCommentFailed = { [weak self, weak model] text, _ in
            guard let self, let model else { return }
            model.onCommentFailed = nil
            let words = UnsentComment(text: text, replyTarget: nil, viewer: viewer, failedSend: model.unsent)
            // Before what was typed since, as in an open panel.
            waiting[Key(post: id, viewer: viewer), default: []].insert(words, at: 0)
            if let panel = open() { putBack(in: panel, for: id) }
        }
    }

    /// The panel takes its profile's words on its post, once; over a field in
    /// use, they wait for the next one.
    func putBack(in panel: PostDetailViewController, for id: PostID) {
        panel.loadViewIfNeeded()
        guard let viewer = panel.viewModel.shownIdentity?.profileID else { return }
        let key = Key(post: id, viewer: viewer)
        guard let words = waiting[key], panel.putBack(words) else { return }
        waiting[key] = nil
    }
}

extension SnapCommentsCoordinator {
    /// The panel of the sheet now open on `id`, its field at rest: with the
    /// keys up, the words being typed are in the bar over them.
    func openSheetPanel(of id: PostID) -> PostDetailViewController? {
        guard let commentsSheet, commentsSheet.postID == id, !commentsSheet.content.isKeyboardUp else { return nil }
        return commentsSheet.content.panel as? PostDetailViewController
    }
}
