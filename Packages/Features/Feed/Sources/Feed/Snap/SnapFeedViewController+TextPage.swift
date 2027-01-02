import CoreModels
import CoreStorage
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// The post over its comments (#2704, the owner 2026-12-04; #3174,
/// 2026-12-25), the screen's side: the post drawn as its list card, on a text
/// page and in a media post's comments sheet alike, wired to the page's own
/// actions — the same stake, save, share and follow a media page's column and
/// bars use, so a like on the card is the page's like. A text page's bars
/// carry no balance, and its toolbar reads on into its comments (#2844,
/// `SnapPageToolbar`): no composer bar.
extension SnapFeedViewController {
    /// What the card at the head of `id`'s comments does.
    func captionCard(for id: PostID) -> TextPageCaptionCard {
        TextPageCaptionCard(standsOnTextPage: isTextPage(id)) { [weak self] card in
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

    /// Wires the card of `content`, `id`'s comments panel, to this screen.
    /// Before the panel's first layout, so a page built ahead wears its card
    /// from its first frame.
    func applyCaptionCard(to content: UIViewController?, for id: PostID) {
        (content as? PostDetailViewController)?.captionCard = captionCard(for: id)
    }

    /// The open comments panel showing `id`: the comments sheet's (#3174),
    /// the engagement's, or the incoming page's preview.
    func commentsPanel(for id: PostID) -> PostDetailViewController? {
        [commentsSheet?.content.panel, commentsContentVC, commentsCoordinator.previewRestingVC].lazy
            .compactMap { $0 as? PostDetailViewController }
            .first { $0.postID == id }
    }

    /// Where a post's actions open from (#3174): the comments sheet while it
    /// is up — over it, and it is still there when they close — else this
    /// screen.
    var postActionsScreen: UIViewController {
        guard let sheet = commentsSheet?.sheet, sheet.viewIfLoaded?.window != nil, !sheet.isBeingDismissed else {
            return self
        }
        return sheet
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
        if let model = modelsByID[id], let count = viewModel.visibleLikeCount(for: model) {
            card.showLikeCount(count, besideLikes: stakes?.besideLikes(on: id) ?? 0)
            card.showOthersLikes(stakes?.othersLikes(on: id, likes: count) ?? count)
        }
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
        // 💬: the text page's quick composer, as its toolbar's field (#3090);
        // in the comments sheet, the sheet's own field (#3174).
        card.onCommentsTapped = { [weak self] in
            guard let self, let panel = commentsPanel(for: id) else { return }
            if isTextPage(id) { panel.textPage.openComposer() } else { panel.composeBar.focusComposer() }
        }
        card.animatesCommentsIcon(true)
        card.authorMenuActions = { [weak self] in self?.captionCardMenuActions(for: id) ?? [] }
        bindCaptionCardAuthor(card, to: id)
        card.showStanding(viewModel.standing(of: id), of: id)
        // The bell (#2715), now that the post is known: a page engaged
        // before its model arrived composed its bar without one (seen on the
        // simulator, `-open-post` on a text post). A media page has none.
        guard isTextPage(id) else { return }
        navigationBarComposer.applyTrailingNavItems(navigationBarComposer.engagedTrailingItems(), animated: true)
    }

    /// The author's Follow and face, as every author name on the page is
    /// bound (`AuthorMarkBinding`): the shared follow, Requested's
    /// withdrawal, the profile (#2145).
    private func bindCaptionCardAuthor(_ card: PostGridListRowCell, to id: PostID) {
        let model = modelsByID[id]
        guard let author = model?.authorID else { return }
        authorMarkBinding.bind(card, to: author, offersFollow: true)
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

    /// The card's "...": its rows (`TextPageMenu`), opening where it stands.
    private func captionCardMenuActions(for id: PostID) -> [PostCardMenuAction] {
        let author = modelsByID[id]?.authorID
        return TextPageMenu(
            postID: id, authorID: author, caption: modelsByID[id]?.caption ?? "",
            isOwn: author.map { followStore.relation(for: $0) == .viewer } ?? false,
            commentFollows: commentBell.store,
            share: { [weak self] in self?.presentShareSheet(for: id) },
            edit: { [weak self] in self?.viewModel.editPost(id) },
            viewProfile: { [weak self] in
                guard let self, let author else { return }
                viewModel.didTapAuthorPill(author, isViewer: followStore.relation(for: author) == .viewer)
            }
        ).rows(from: postActionsScreen.view)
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
    var toolbarIsChanging: Bool { toolbarComposer.isChanging }

    /// Another viewer is here: the author's pill and the field's words.
    func viewerDidChange() {
        authorMarkBinding.viewerDidChange()
        pageToolbar.viewerDidChange()
    }

}
