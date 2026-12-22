import ThreadKit
import UIKit

/// What the feed's paging asks of its panel (#2523): the cut of the streams
/// to their room.
///
/// A view controller: the page's VoiceOver actions sit on its view.
@MainActor
protocol PostDetailFeedPagingHost: UIViewController {
    func cutStreamsToRoom()
}

extension PostDetailViewController {
    /// The vertical feed around a text page (#2844): its page drive, which a
    /// drag starting at the stream's end hands the finger to; whether a
    /// downward drag goes back (the feed's router, so the first post keeps
    /// its close); and a turn of its own, for VoiceOver.
    struct FeedPage {
        /// The feed's hand-moved page change: each phase of the drag, its
        /// vertical translation and velocity (up, negative, is the next post).
        var drive: (CommentsInputBar.PageSwipePhase, _ translation: CGFloat, _ velocity: CGFloat) -> Void
        /// Whether a downward drag beginning now goes to the previous post.
        var pagesBack: () -> Bool
        /// The feed's page change that way, from where the page stands; false
        /// when there is nowhere to go.
        var turn: (TextPageTurn) -> Bool
        /// The feed's home indicator: the page's floor while it is laid out
        /// off any window, staged ahead of its mount (#2855).
        var homeIndicator: () -> CGFloat
        /// What the page opens outside its own tree wears — the composer over
        /// the keys, its sheets: dark in a dark reader (#2879), otherwise its
        /// own (`.unspecified`).
        var presentedStyle: UIUserInterfaceStyle = .unspecified
    }
}

/// The feed's paging from a text page's panel, out of
/// `PostDetailViewController` (#2523): the drive a drag starting at the
/// stream's end hands the finger to (`TextPageDragRule`, #2844) and the
/// page's VoiceOver actions.
@MainActor
final class PostDetailFeedPaging {
    private unowned let host: any PostDetailFeedPagingHost

    init(host: any PostDetailFeedPagingHost) {
        self.host = host
    }

    /// The feed around the page; nil outside a vertical feed (the comments
    /// sheet, a pushed post), where nothing pages.
    private(set) var page: PostDetailViewController.FeedPage?

    /// The page joins its feed: its streams read in its room (#2298) and
    /// load from the toolbar (#2844), a drag starting at their end pages the
    /// feed, and VoiceOver offers "Next post" and "Previous post".
    func join(_ page: PostDetailViewController.FeedPage) {
        self.page = page
        host.cutStreamsToRoom()
        host.loadViewIfNeeded()
        host.view.accessibilityCustomActions = [
            UIAccessibilityCustomAction(name: "Next post") { [weak self] _ in self?.goToPost(.next) ?? false },
            UIAccessibilityCustomAction(name: "Previous post") { [weak self] _ in self?.goToPost(.previous) ?? false },
        ]
    }

    /// The page's VoiceOver action: the feed's own page change. False
    /// (VoiceOver says so) when there is nowhere to go.
    @discardableResult
    func goToPost(_ turn: TextPageTurn) -> Bool {
        page?.turn(turn) ?? false
    }
}

extension PostDetailViewController: PostDetailFeedPagingHost {
    /// The feed around the page; nil outside a vertical feed.
    var feedPage: FeedPage? { feedPaging.page }

    /// ⚠️ A TEXT PAGE IN ITS FEED HAS NO COMPOSER BAR (#2844): the screen's
    /// toolbar stands in its place, its field opening the quick composer and
    /// its read item loading the comments (`textPage`, #3090). The streams' bottom clears the toolbar
    /// (`PostDetailEngagedLayout.engagedFooterClearance`).
    func joinFeed(_ page: FeedPage) {
        let clearance = engagedFooterClearance
        feedPaging.join(page)
        composeBar.isHidden = true
        // Its soft edge on the page's own pocket, worn on the composer already or not.
        if bottomEdge.isWorn { engagedLayout.installPagePocket() }
        engagedLayout.updateBottomEdge()
        guard let engaged = engagedStreamInsets else { return }
        setEngagedInsets(top: engaged.top, bottomInset: engaged.bottom - clearance)
    }

    /// The stream moved, loaded or counted: a text page's toolbar reads it
    /// again (#2844).
    func syncTextPageToolbar() {
        guard feedPage != nil, isViewLoaded else { return }
        textPage.syncToolbar()
    }

    /// Whether a downward drag on the page is the screen's, not the list's:
    /// the list at its top, or held still (`TextPageScrollLock`) — the first
    /// post's close takes it.
    var yieldsDownwardDrag: Bool { textPage.holdsList || streamIsAtTop }

    /// Whether an upward drag on the page is the screen's: the list at its
    /// end, or held still — a page opened on its own closes on a swipe up,
    /// the end of its one-post feed (#628), locked or not.
    var yieldsUpwardDrag: Bool { textPage.holdsList || streamIsAtBottom }
}
