import CoreModels
import PostGrid

/// A caption edited by its author (#3109), on a shelf drawing its own copy of
/// the post.
extension PostShelfSection: PostCaptionEditShowing {
    public func captionsWereEdited(_ edits: [PostID: String]) {
        // `render` does nothing for cards that already say so.
        render(model.posts.map { post in
            var copy = post
            if let text = edits[post.id] { copy.caption = text }
            return copy
        })
    }
}
