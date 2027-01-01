import CoreModels
import EntityStore
import ThreadKit

/// A caption edited by its author (#3109), on the post's page: what the page
/// loads is read through the edit (`show`), and an edit made while it is up
/// redraws it.
extension PostDetailViewModel {
    /// The post in the store, its counts live (#3253); nil while unknown.
    var livePost: PostEntity? { postID.flatMap { entities.post($0) } }

    func showEditedCaption() {
        guard case .content(let model) = phase,
              let edit = entities.post(model.postID)?.captionEdit,
              edit.text != model.entry.post.caption else { return }
        phase = .content(PostDetailDisplayModel(entry: model.entry.replacingCaption(edit.text), now: now()))
    }
}
