import CoreModels
import CoreNavigation
import PostSurfaces

/// A caption edited by its author (#3109), on the vertical feed: every model
/// built is read through the edit, and an edit made while the feed is up
/// redraws its page (`SnapFeedViewController.render` reconfigures a model whose
/// content changed).
extension FeedViewModel {
    /// "Edit post", on the viewer's own post: the app's edit sheet, over the
    /// reader.
    func editPost(_ id: PostID) { router?.route(to: .editPost(id)) }

    /// `model` with the caption its author gave it here, when they did: the
    /// repository's copy still says the old words.
    func withCaptionEdit(_ model: FeedItemDisplayModel) -> FeedItemDisplayModel {
        guard let edit = entities.post(model.id)?.captionEdit, edit.holds else { return model }
        return model.replacingCaption(edit.text)
    }

    /// The pages of `ids` as the store says them now: the new words, or the
    /// old ones back when the server refused.
    func applyCaptionEdits(to ids: Set<PostID>) {
        var changed = false
        for (index, model) in items.enumerated() where ids.contains(model.id) {
            guard let edit = entities.post(model.id)?.captionEdit else { continue }
            let edited = model.replacingCaption(edit.text)
            guard edited != model else { continue }
            items[index] = edited
            changed = true
        }
        if changed { emit() }
    }
}
