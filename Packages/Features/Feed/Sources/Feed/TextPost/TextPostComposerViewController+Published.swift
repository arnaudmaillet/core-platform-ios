import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

// The published post's card (#3174): the page is that post's now, so its
// card's controls work here as on any page listing its comments. ♥ held opens
// nothing: the reaction rail is the full-screen reader's.
extension TextPostComposerViewController {
    /// Wires the card to this page, as the post is published.
    func bindPublishedCard() {
        guard let post = publishedEntry?.post.id else { return }
        panel.captionCard = TextPageCaptionCard { [weak self] card in self?.bind(card, to: post) }
    }

    private func bind(_ card: PostGridListRowCell, to id: PostID) {
        if let stakes = panel.stakes?.session {
            card.stakeTapAmount = WalletStore.Policy.defaultStakeAmount
            card.onStake = { [weak self, weak card] amount in
                guard let self else { return }
                stakes.stake(.likes(amount), on: id, from: card ?? view)
            }
            stakes.bind(card, to: id)
        }
        card.isBookmarked = bookmarks.isSaved(id.rawValue)
        card.onBookmarkTapped = { [weak self] in self?.toggleBookmark() }
        card.onShareTapped = { [weak self] in self?.sharePublishedPost() }
        card.onCommentsTapped = { [weak self] in self?.panel.composeBar.focusComposer() }
        card.authorMenuActions = { [weak self] in self?.publishedMenuRows() ?? [] }
        // Your own post: the viewer → "@handle", no Follow (#3041).
        card.setAuthorContextLine(AuthorContextLine(relation: .viewer), animated: false)
        card.onAuthorTapped = { [weak self] in self?.openPublishedAuthor() }
    }

    /// The card's star, beside the bar's: one saved fact.
    func drawPublishedCardSave() {
        guard let id = publishedEntry?.post.id else { return }
        let saved = bookmarks.isSaved(id.rawValue)
        for stream in panel.streams { stream.captionCardOnScreen?.isBookmarked = saved }
    }

    func makeSaveIcon(on item: UIBarButtonItem) -> AnimatedBarIcon {
        AnimatedBarIcon(
            .star, on: item, onInk: SaveStar.tint,
            traits: { [weak self] in self?.navigationController?.toolbar.traitCollection ?? .current },
            rest: { [weak self, weak item] in
                guard let self, let id = publishedEntry?.post.id else { return }
                item?.image = SnapFooterToolbar.saveImage(saved: bookmarks.isSaved(id.rawValue))
            }
        )
    }

    private func sharePublishedPost() {
        guard let post = publishedEntry?.post else { return }
        let entities = panel.viewModel.entities
        PostMenuRows.presentShareSheet(of: post.id, caption: post.caption, from: view) {
            entities.addShares(1, to: post.id)
        }
    }

    private func openPublishedAuthor() {
        guard let author = publishedEntry?.author else { return }
        router?.route(to: .profile(
            author.id, stub: ProfileIdentityStub(handle: author.handle, displayName: author.displayName)
        ))
    }
}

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
            share: { [weak self] in self?.sharePublishedPost() },
            edit: { [weak self] in self?.router?.route(to: .editPost(post.id)) },
            viewProfile: { [weak self] in self?.openPublishedAuthor() }
        ).rows(from: view)
    }
}
