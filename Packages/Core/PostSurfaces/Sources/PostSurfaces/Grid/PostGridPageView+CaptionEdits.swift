import CoreModels
import PostGrid

/// A caption edited by its author (#3109), on a page drawing its own copy of
/// the post: every delivery is read through the edit, and an edit made while
/// the page is up redraws it.
extension PostGridPageView: PostCaptionEditShowing {
    func withCaptionEdit(_ post: GalleryPost) -> GalleryPost {
        staking?.withCaptionEdit(post) ?? post
    }

    func withCaptionEdits(_ group: PostGridPageSection) -> PostGridPageSection {
        PostGridPageSection(title: group.title, posts: group.posts.map(withCaptionEdit), viewedAt: group.viewedAt)
    }

    public func captionsWereEdited(_ edits: [PostID: String]) {
        // Told on every change of an edited post, its likes included.
        guard posts.contains(where: { post in edits[post.id].map { $0 != post.caption } ?? false }) else { return }
        // A host's page is shown again as it was handed over: its own copies
        // carry the old words, which are the right ones when the server
        // refused, and `withCaptionEdit` puts the new ones on otherwise.
        if let hostedState { return show(hostedState) }
        apply(rawPosts.map { post in
            var copy = post
            if let text = edits[post.id] { copy.caption = text }
            return copy
        }, skeleton: false)
    }
}
