import CoreModels
import CoreStorage
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// A text post's page (#2704, the owner 2026-12-04), the screen's side: the
/// post drawn as its list card, wired to the page's own actions — the same
/// stake, save, share and follow a media page's column and bars use, so a
/// like on the card is the page's like. The page's bars carry no balance and
/// no toolbar, and its composer rests as the bottom bar.
extension SnapFeedViewController {
    /// The card `id`'s comments panel draws in place of its caption row, nil
    /// on a media page.
    func textCaptionCard(for id: PostID) -> TextPageCaptionCard? {
        guard isTextPage(id) else { return nil }
        return TextPageCaptionCard { [weak self] card in
            self?.bindCaptionCard(card, to: id)
        }
    }

    /// Dresses `content`, `id`'s comments panel, for its page: on a text page
    /// its caption row is the post's card and its composer stands as the
    /// bottom bar, in the toolbar's zone; a media page's panel keeps its
    /// caption row. Before the panel's first layout, so a page built ahead
    /// wears its card from its first frame.
    func applyTextPageCard(to content: UIViewController?, for id: PostID) {
        guard let detail = content as? PostDetailViewController else { return }
        detail.captionCard = textCaptionCard(for: id)
        guard detail.captionCard != nil else { return }
        detail.setComposerLift(SnapToolbarZone.composerRestingLift - SnapActionColumn.inputRestingGap)
    }

    /// The card's controls, the page's actions on `id`.
    private func bindCaptionCard(_ card: PostGridListRowCell, to id: PostID) {
        // ♥: the page's stake (`performBoost`), its menu and its readout —
        // the viewer's stake on the heart, the count rolling.
        card.stakeTapAmount = WalletStore.Policy.defaultStakeAmount
        card.onStake = { [weak self, weak card] amount in
            self?.performBoost(on: id, spend: .likes(amount), from: card)
        }
        card.stakeMenu = { [weak self, weak card] in
            guard let self, let card else { return nil }
            return stakes?.menu(for: id, from: card)
        }
        stakes?.bind(card, to: id)
        if let model = modelsByID[id], let count = viewModel.visibleLikeCount(for: model) { card.showLikeCount(count) }
        // ☆ and ↗: the page's save and the post's share sheet.
        card.isBookmarked = bookmarks.isSaved(id.rawValue)
        card.onBookmarkTapped = { [weak self, weak card] in
            self?.toolbarComposer.toggleBookmark(for: id) { [weak self, weak card] in
                guard let self else { return }
                card?.isBookmarked = bookmarks.isSaved(id.rawValue)
            }
        }
        card.onShareTapped = { [weak self] in self?.presentShareSheet(for: id) }
        // 💬: the composer, focused — the comments are this page.
        card.onCommentsTapped = { [weak self] in
            (self?.commentsContentVC as? PostDetailViewController)?.composeBar.focusComposer()
        }
        card.authorMenuActions = { [weak self] in self?.captionCardMenuActions(for: id) ?? [] }
        bindCaptionCardAuthor(card, to: id)
        // The bell (#2715), now that the post is known: a page engaged
        // before its model arrived composed its bar without one (seen on the
        // simulator, `-open-post` on a text post).
        navigationBarComposer.applyTrailingNavItems(navigationBarComposer.engagedTrailingItems(), animated: true)
    }

    /// The author's Follow and face, as every author name on the page is
    /// bound (`AuthorMarkBinding`): the shared follow, Requested's
    /// withdrawal, the profile (#2145).
    private func bindCaptionCardAuthor(_ card: PostGridListRowCell, to id: PostID) {
        let model = modelsByID[id]
        guard let author = model?.authorID else { return }
        authorBar.authorMarkBinding.bind(card, to: author, offersFollow: true)
        card.onAuthorFollowTapped = { [weak self, weak card] in
            guard let self, let card else { return }
            followStore.follow(author, handle: model?.authorHandle, name: model?.authorName, from: card)
        }
        card.onAuthorCancelFollowRequest = { [weak self, weak card] in
            guard let self, let card else { return }
            followStore.cancelRequest(to: author, handle: model?.authorHandle, from: card)
        }
        card.onAuthorTapped = { [weak self] in
            guard let self else { return }
            viewModel.didTapAuthorPill(author, isViewer: followStore.relation(for: author) == .viewer)
        }
    }

    /// The engaged text page's bell (#2715), dressed for its post: nil over
    /// a media page, or with no bell.
    var commentBellItem: UIBarButtonItem? {
        guard let id = commentsEngagedID, isTextPage(id) else { return nil }
        return commentBell.barItem(for: id, authorID: modelsByID[id]?.authorID)
    }

    /// The card's "...": the post's share, its bell's row (#2715) and its
    /// words, then its author.
    private func captionCardMenuActions(for id: PostID) -> [PostCardMenuAction] {
        var actions: [PostCardMenuAction] = [.share { [weak self] in self?.presentShareSheet(for: id) }]
        if let row = PostCommentNotifications.menuRow(
            postID: id.rawValue, authorID: modelsByID[id]?.authorID.rawValue, store: commentBell.store, from: view
        ) {
            actions.append(row)
        }
        if let caption = modelsByID[id]?.caption, !caption.isEmpty {
            actions.append(.copyText { UIPasteboard.general.string = caption })
        }
        if let author = modelsByID[id]?.authorID {
            actions.append(.viewProfile { [weak self] in
                guard let self else { return }
                viewModel.didTapAuthorPill(author, isViewer: followStore.relation(for: author) == .viewer)
            })
        }
        return actions
    }
}
