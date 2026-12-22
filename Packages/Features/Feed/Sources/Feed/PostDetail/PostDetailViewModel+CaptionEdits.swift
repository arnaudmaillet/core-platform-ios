import CoreModels
import EntityStore
import ThreadKit

/// A caption edited by its author (#3109), on the post's page: what the page
/// loads is read through the edit (`show`), and an edit made while it is up
/// redraws it.
extension PostDetailViewModel {
    func showEditedCaption() {
        guard case .content(let model) = phase,
              let edit = entities.post(model.postID)?.captionEdit,
              edit.text != model.entry.post.caption else { return }
        phase = .content(PostDetailDisplayModel(entry: model.entry.replacingCaption(edit.text), now: now()))
    }
}
