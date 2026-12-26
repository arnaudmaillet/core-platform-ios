import CoreModels
import CoreStorage
import UIKit

/// The shape a post grid page takes.
public enum PostGridPageStyle: Sendable {
    /// Bricks, edge to edge — a media gallery.
    case grid
    /// The timeline's cards.
    case list
    /// For You's mixed list: cards, paired cards and mosaic chunks.
    case discover
    /// One post per row, full width: a square crop of its media beside two
    /// lines — the title and when the viewer viewed it, the author and the
    /// likes (the profile's History, the owner 2026-11-07, #2170). Titled
    /// groups work as on Discover: one collection-view section per group.
    case rows
}

/// What a page shows in place of its posts: a host's own words (a private
/// profile, a tab with nothing in it) or a failure.
public struct PostGridPageStatus: Equatable, Sendable {
    public let symbolName: String?
    public let title: String
    public let subtitle: String?
    /// A button under the words; pressing it does `action`.
    public let actionTitle: String?
    public let action: PostGridStatusAction

    public init(
        symbolName: String?, title: String, subtitle: String? = nil, actionTitle: String? = nil,
        action: PostGridStatusAction = .retry
    ) {
        self.symbolName = symbolName
        self.title = title
        self.subtitle = subtitle
        self.actionTitle = actionTitle
        self.action = action
    }
}

/// What a status's button does.
public enum PostGridStatusAction: Equatable, Sendable {
    /// Try Again: the page goes back to loading and calls its `onRefresh`.
    case retry
    /// The host's own way out of a page with nothing in it (#3115).
    case press(@MainActor @Sendable () -> Void)
    /// The same, as a menu: its rows are asked for each time it opens.
    case menu(@MainActor @Sendable () -> [UIMenuElement])

    /// By kind: two buttons with the same words that do the same kind of
    /// thing are one button to the page.
    public static func == (lhs: Self, rhs: Self) -> Bool {
        switch (lhs, rhs) {
        case (.retry, .retry), (.press, .press), (.menu, .menu): true
        default: false
        }
    }
}

/// What a page is asked to draw.
public enum PostGridPageState: Equatable, Sendable {
    /// Skeletons on a page with nothing yet; the posts it has otherwise.
    case loading
    case content([GalleryPost])
    /// The posts in titled groups, in order — Discover and Rows (the
    /// profile's History by day, #1344, #2170); any other style draws them
    /// as one untitled list. Each group's title stands over its first
    /// stretch; once it has scrolled under the bar, the page names it
    /// (`onPinnedSectionChanged`) for the host to show in its own bar.
    case sections([PostGridPageSection])
    case status(PostGridPageStatus)
}

/// One titled group of a `.sections` page.
public struct PostGridPageSection: Equatable, Sendable {
    public let title: String
    public let posts: [GalleryPost]
    /// When the viewer viewed each of `posts` — what a Rows page writes at
    /// the end of a row's first line (History, #2170). Carried with the
    /// posts, keyed by post, so a date stays on its row whatever is removed
    /// or reordered around it. Empty: no dates.
    public let viewedAt: [PostID: Date]

    public init(title: String, posts: [GalleryPost], viewedAt: [PostID: Date] = [:]) {
        self.title = title
        self.posts = posts
        self.viewedAt = viewedAt
    }
}

/// A Rows page's action on a row, offered to VoiceOver as the row's custom
/// action — History's "Remove from History", which the long press's menu
/// also leads with (#2170). No swipe: the owner kept it in the menu alone
/// (2026-11-07).
public struct PostGridRowAction {
    public let title: String
    public let perform: @MainActor (GalleryPost) -> Void

    public init(title: String, perform: @escaping @MainActor (GalleryPost) -> Void) {
        self.title = title
        self.perform = perform
    }
}

/// The group a `.sections` page has scrolled into: its title has gone under
/// the bar. What a host names in its bar — the Messages inbox's rule (#1301).
public struct PostGridPinnedSection: Equatable, Sendable {
    /// Its place among the page's groups (a list's sections) — what
    /// `scrollToSection` takes.
    public let index: Int
    public let title: String
    /// Shown after the title, "New · 3"; zero for none (a list's new run,
    /// #1378).
    public let count: Int

    public init(index: Int, title: String, count: Int = 0) {
        self.index = index
        self.title = title
        self.count = count
    }
}

/// Everything a host needs to build one row's "..." menu.
public struct PostGridAuthorMenuContext {
    public let post: GalleryPost
    public let authorID: ProfileID
    /// The control that was pressed, for a popover-shaped follow-up sheet.
    public let anchor: UIView

    public init(post: GalleryPost, authorID: ProfileID, anchor: UIView) {
        self.post = post
        self.authorID = authorID
        self.anchor = anchor
    }
}

/// ⚠️ ONE GRID FOR EVERY MEDIA TILE (epic #1269, #1273): For You's own page,
/// vended to a feature that cannot import Feed — the profile — so its tiles
/// are For You's, with For You's behaviour: autoplay, a take-off playing, the
/// playhead continued on a close, the tile's own clip after paging on, the
/// words faded in on a close, post info by size.
///
/// A page hosted under a floating header (`setHostedInsets`) scrolls under
/// it, reports its offset (`onVerticalScroll`) and leaves pull-to-refresh to
/// the host (`handPullToHost`), which reads the pull from that offset with
/// the app's one rule (`PullRefreshRule`, #2235).
@MainActor
public protocol PostGridPage: UIView {
    // MARK: Content

    func show(_ state: PostGridPageState)
    /// No further page is coming, or one is — read by the next `show`.
    func setCorpusComplete(_ complete: Bool)
    /// Whether tiles large enough wear their words (`PostTileInfo`).
    var showsTileInfo: Bool { get set }
    /// What a card's heart stakes, and how it is drawn once the viewer has.
    var staking: PostCardStaking? { get set }
    /// The menus' "Turn on / off notifications" for a post's new comments
    /// (#2715); nil: no row.
    var commentFollows: PostCommentFollowStore? { get set }
    /// Whether the rows' author bands offer the author's Follow (#2419), as
    /// on every flat list by default. A HOST THAT CARRIES ITS OWN FOLLOW
    /// turns it off for every row it lists: a profile, whose header's Follow
    /// is the one (#2248, #2302; the owner, 2026-11-28). Set before the page
    /// shows posts; a page that draws no bands offers none.
    var offersAuthorFollow: Bool { get set }

    /// Puts `view` above the posts, at `height`; nil removes it (#3107). It
    /// scrolls with them. Only `.discover` has the room; the others ignore it.
    func setLead(_ view: UIView?, height: CGFloat)

    // MARK: Events

    /// A post was tapped, with the stream that opens after it; `comments` is
    /// a press on its comment chip.
    var onPostTapped: ((_ post: GalleryPost, _ stream: [GalleryPost], _ comments: Bool) -> Void)? { get set }
    var onNearEnd: (() -> Void)? { get set }
    var onViewAllTapped: (() -> Void)? { get set }
    /// A row's author tapped — a person beside content, whose tap pushes
    /// their profile (#2145, #2594).
    var onAuthorTapped: ((GalleryPost) -> Void)? { get set }
    /// A Rows page's row action for VoiceOver (#2170); nil for none.
    var rowAccessibilityAction: PostGridRowAction? { get set }
    /// A Rows or a List page in its select mode (the profile's History, the
    /// owner 2026-11-08; its Saved, 2026-11-28): each row wears a selection
    /// circle and a tap selects it instead of opening the post. A Rows
    /// page's row slides for its circle; a List page's card stays put under
    /// one at its top-trailing corner, and rests whole — media, author,
    /// menu and actions — so a tap anywhere on it selects. Other styles
    /// ignore it.
    var isSelectingRows: Bool { get }
    func setSelectingRows(_ selecting: Bool)
    /// The rows selected now, in the page's order.
    var selectedRowPostIDs: [PostID] { get }
    /// The selection changed — a tap, or rows that left.
    var onRowSelectionChanged: (([PostID]) -> Void)? { get set }
    /// What a row's "..." offers — nothing hides the control.
    var postMenuActions: ((PostGridAuthorMenuContext) -> [PostCardMenuAction])? { get set }
    /// Pull-to-refresh, and a status's action.
    var onRefresh: (() -> Void)? { get set }
    /// Re-asks every visible row for its "..." menu — a relation changed.
    func refreshAuthorMenus()

    // MARK: Hosted under a floating header

    var onVerticalScroll: ((CGFloat) -> Void)? { get set }
    var verticalOffset: CGFloat { get }
    var scrollView: UIScrollView { get }
    func setVerticalOffset(_ offset: CGFloat, animated: Bool)
    func setHostedInsets(top: CGFloat, bottom: CGFloat)
    func setMinimumScrollTravel(_ travel: CGFloat)
    /// The chrome actually drawn over the page, for autoplay's visible band.
    func setChromeOcclusion(_ occlusion: UIEdgeInsets?)
    var snapDetents: [CGFloat] { get set }
    var catchDetents: [CGFloat] { get set }
    func handPullToHost()

    // MARK: Titled groups (`.sections`)

    /// Where the pin line — the bar's foot — stands below the page's offset.
    /// Nil (the default) is the scroll view's own top inset; a page hosted
    /// under a header that docks away (the profile's) says where the bar is.
    func setPinLineInset(_ inset: CGFloat?)
    /// The group whose title has gone under the bar, or nil — published only
    /// when it changes.
    var onPinnedSectionChanged: ((PostGridPinnedSection?) -> Void)? { get set }
    /// What `onPinnedSectionChanged` last said.
    var pinnedSection: PostGridPinnedSection? { get }
    /// Puts a group's first post on the pin line, under the bar — what tapping
    /// its title, or the bar's name for it, means.
    func scrollToSection(_ index: Int)

    // MARK: Playback, opening and closing

    /// Whether the page is the viewer's: it autoplays while it is. Activating
    /// it also ends a round trip's handoff the host's landing is done with —
    /// the profile's way back from a post it opened (#951).
    ///
    /// ⚠️ ITS OWN NAME, NOT `setAutoplayActive(_:)` (#1292). Named that, the
    /// witness won every one-argument call inside Feed too, and For You's
    /// `viewWillAppear` — run at a grab's BEGIN — ended the flight's handoff
    /// mid-air: the page lost its video and the tile its return clip.
    func setPageActive(_ active: Bool)
    /// Brings the post last opened clear of the chrome, once the page is out
    /// of sight.
    func applyPendingReveal()
    /// A tile's opening, described for the shared flight — every hook For
    /// You's tiles fly with. Opens the playback handoff. `pinsBeforeClose`:
    /// the page pins its inset before a close is measured — false for a host
    /// whose insets never move under a covered page (one under a floating
    /// header).
    func heroOrigin(
        opening tapped: GalleryPost, stream: [GalleryPost], in host: UIView,
        opensComments: Bool,
        willStageDismissal: @escaping () -> Void, pinsBeforeClose: Bool,
        continuation: SnapFeedContinuation?
    ) -> SnapFeedHeroOrigin
    /// Pins the page for the push about to cover it, then opens.
    func openHoldingStill(from host: UIViewController, _ open: () -> Void)
    /// The open was refused: the playback handoff `heroOrigin` began ends.
    func endPlaybackHandoff()
}

/// The Rows hooks (#2170) and the bands' Follow (#2419): a page that draws no
/// rows takes none of them.
public extension PostGridPage {
    func setLead(_ view: UIView?, height: CGFloat) {}

    var offersAuthorFollow: Bool {
        get { false }
        set {}
    }

    var commentFollows: PostCommentFollowStore? {
        get { nil }
        set {}
    }

    var rowAccessibilityAction: PostGridRowAction? {
        get { nil }
        set {}
    }

    var isSelectingRows: Bool { false }
    func setSelectingRows(_ selecting: Bool) {}
    var selectedRowPostIDs: [PostID] { [] }
    var onRowSelectionChanged: (([PostID]) -> Void)? {
        get { nil }
        set {}
    }
}

#if DEBUG
/// What a host's QA hooks and tests read of a vended page.
@MainActor
public protocol PostGridPageDebugging: PostGridPage {
    var debugShowsSkeleton: Bool { get }
    var debugReloadCount: Int { get }
    var debugRecountedItems: Int { get }
    var debugReconfiguredItems: Int { get }
    /// Taps item `index` through the page's own selection path.
    func debugSelectItem(at index: Int) -> Bool
    /// The tile `applyPendingReveal` last brought clear, in window space.
    func debugRevealedTileInWindow() -> CGRect?
}
#endif
