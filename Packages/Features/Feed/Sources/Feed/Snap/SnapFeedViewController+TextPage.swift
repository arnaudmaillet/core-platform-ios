import CoreModels
import CoreStorage
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// A text post's page (#2704, the owner 2026-12-04), the screen's side: the
/// post drawn as its list card, wired to the page's own actions — the same
/// stake, save, share and follow a media page's column and bars use, so a
/// like on the card is the page's like. The page's bars carry no balance,
/// and its toolbar reads on into its comments (#2844, `SnapPageToolbar`): no
/// composer bar.
extension SnapFeedViewController {
    /// The card `id`'s comments panel draws in place of its caption row, nil
    /// on a media page.
    func textCaptionCard(for id: PostID) -> TextPageCaptionCard? {
        guard isTextPage(id) else { return nil }
        return TextPageCaptionCard { [weak self] card in
            self?.bindCaptionCard(card, to: id)
        }
    }

    func standInToolbarState(for id: PostID) -> TextPageToolbarState? {
        commentsCoordinator.standInToolbarState(for: id)
    }

    /// The engaged bar for a settled page standing in (#2855): the sort, on
    /// Popular and bound to no panel yet, when the panel will offer it.
    func wearStandInChrome(sortAvailable: Bool) {
        commentTabs.bind(to: nil)
        commentTabs.tabBar.select(PostDetailViewController.popularPage)
        navigationBarComposer.setCommentTabsAvailable(sortAvailable)
        setEngagedChrome(true, hasMedia: false, animated: true)
    }

    /// Dresses `content`, `id`'s comments panel, for its page: on a text page
    /// its caption row is the post's card; a media page's panel keeps its
    /// caption row. Before the panel's first layout, so a page built ahead
    /// wears its card from its first frame.
    func applyTextPageCard(to content: UIViewController?, for id: PostID) {
        guard let detail = content as? PostDetailViewController else { return }
        detail.captionCard = textCaptionCard(for: id)
    }

    /// The text page `id`'s panel (#2844): the engagement's, or the preview's
    /// while the page scrolls in.
    func textPagePanel(for id: PostID) -> PostDetailViewController? {
        if commentsEngagedID == id { return commentsContentVC as? PostDetailViewController }
        guard commentsCoordinator.previewRestingID == id else { return nil }
        return commentsCoordinator.previewRestingVC as? PostDetailViewController
    }

    /// Page `id`'s panel mounted: the toolbar follows it — a change it tells,
    /// or its tab's, is dressed in place while the toolbar is that page's.
    /// Its arrival (locked again at its top, its post folded,
    /// `TextPageScrollLock`) was taken as it was built ahead, or as it
    /// mounted (#2855). Its soft bottom edge is the page's own, sliding with
    /// it (`PostDetailEngagedLayout.pagePocket`): the screen's toolbar names
    /// no list for an edge of its own.
    func followTextPageToolbar(of detail: PostDetailViewController?, for id: PostID) {
        detail?.textPage.onToolbarChange = { [weak self] _ in self?.pageToolbar.refresh(for: id) }
        detail?.onVisibleStreamChange = { [weak detail] _ in detail?.syncTextPageToolbar() }
        pageToolbar.refresh(for: id)
    }

    /// The card's controls, the page's actions on `id`.
    private func bindCaptionCard(_ card: PostGridListRowCell, to id: PostID) {
        // ♥: the page's stake (`performBoost`) and its readout — the
        // viewer's stake on the heart, the count rolling. Its long press
        // raises no stake menu since #3076: the reaction rail (#3077).
        card.stakeTapAmount = WalletStore.Policy.defaultStakeAmount
        card.onStake = { [weak self, weak card] amount in
            self?.performBoost(on: id, spend: .likes(amount), from: card)
        }
        stakes?.bind(card, to: id)
        if let model = modelsByID[id], let count = viewModel.visibleLikeCount(for: model) { card.showLikeCount(count) }
        // ♥ held (#3077): the reaction rail over the card's chip.
        card.onLikeHold = { [weak self, weak card] in
            guard let self, let card else { return }
            openReactionRail(for: id, from: card)
        }
        // ☆ and ↗: the page's save and the post's share sheet.
        card.isBookmarked = bookmarks.isSaved(id.rawValue)
        card.onBookmarkTapped = { [weak self, weak card] in
            self?.toolbarComposer.toggleBookmark(for: id) { [weak self, weak card] in
                guard let self else { return }
                card?.isBookmarked = bookmarks.isSaved(id.rawValue)
            }
        }
        card.onShareTapped = { [weak self] in self?.presentShareSheet(for: id) }
        // 💬: the quick composer, as the toolbar's field (#3090) — the comments are this page.
        card.onCommentsTapped = { [weak self] in self?.textPagePanel(for: id)?.textPage.openComposer() }
        card.authorMenuActions = { [weak self] in self?.captionCardMenuActions(for: id) ?? [] }
        bindCaptionCardAuthor(card, to: id)
        card.showStanding(viewModel.standing(of: id), of: id)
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
        // Its stand-in's too, so the panel's lock changes nothing (#2855).
        guard let id = commentsEngagedID ?? commentsCoordinator.standInChromeID, isTextPage(id) else { return nil }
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
            if followStore.relation(for: author) == .viewer {
                actions.append(.edit { [weak self] in self?.viewModel.editPost(id) })
            }
            actions.append(.viewProfile { [weak self] in
                guard let self else { return }
                viewModel.didTapAuthorPill(author, isViewer: followStore.relation(for: author) == .viewer)
            })
        }
        return actions
    }
}

/// The page's toolbar (#3090): a media page's doors, its bars' own
/// (`SnapLayoutBars`), and the run handed over again.
extension SnapFeedViewController: SnapPageToolbarHost {
    var takesVoiceComments: Bool { viewModel.acceptsVoiceComments }

    func composeComment(on id: PostID, from field: UIView) {
        layoutBars.openComments(for: id, from: field)
    }

    func holdVoiceComment(_ event: CommentsInputBar.VoiceHoldEvent, on id: PostID, field: UIView) {
        layoutBars.quickComment.holdVoice(event, for: id, on: field)
    }

    func openCommentsSheet(for id: PostID) { layoutBars.openCommentsSheet(for: id) }

    func pageToolbarRunChanged() { toolbarComposer.refreshRun() }

    func barGlassJoined() { chromeThemeLender.extendToNewGlass() }
}
