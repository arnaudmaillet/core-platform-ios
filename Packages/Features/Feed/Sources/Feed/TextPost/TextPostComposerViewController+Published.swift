import CoreModels
import CoreNavigation
import PostGrid
import PostSurfaces
import UIKit

// The published post's own "..." (#3108): the menu of every text post's page
// (`TextPageMenu`), the author's *Edit post* with it.
extension TextPostComposerViewController {
    /// Asked for when it opens, as a card's is: the words, and the bell's state,
    /// may have changed since the post was published.
    func makePublishedMenu() -> UIMenu {
        UIMenu(children: [UIDeferredMenuElement.uncached { [weak self] completion in
            completion(PostCardMenu.sections(for: self?.publishedMenuRows() ?? [], author: nil))
        }])
    }

    func publishedMenuRows() -> [PostCardMenuAction] {
        guard let post = publishedEntry?.post, let author = publishedEntry?.author else { return [] }
        return TextPageMenu(
            postID: post.id, authorID: author.id, caption: post.caption, isOwn: true, commentFollows: commentFollows,
            share: { [weak self] in
                guard let self else { return }
                PostMenuRows.presentShareSheet(of: post.id, caption: post.caption, from: view)
            },
            edit: { [weak self] in self?.router?.route(to: .editPost(post.id)) },
            viewProfile: { [weak self] in
                self?.router?.route(to: .profile(
                    author.id, stub: ProfileIdentityStub(handle: author.handle, displayName: author.displayName)
                ))
            }
        ).rows(from: view)
    }
}
