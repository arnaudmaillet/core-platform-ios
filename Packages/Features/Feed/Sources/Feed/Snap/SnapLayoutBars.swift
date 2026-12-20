import CoreModels
import EmoteKit
import PostSurfaces
import UIKit

/// What #2651's bars ask of their screen: the layout, the page they wear,
/// the composers that write the bars, and the comments' two doors.
@MainActor
protocol SnapLayoutBarsHost: SnapQuickCommentHost {
    var layout: SnapPageLayout { get }
    /// The page the screen shows or is about to.
    var arrivalModel: FeedItemDisplayModel? { get }
    /// The navigation bar's runs as the bars stand, handed over again
    /// (`SnapNavigationBarComposer`, their only writer).
    func refreshLayoutNavigationRuns(animated: Bool)
    /// The toolbar as the bars stand, handed over again
    /// (`SnapToolbarComposer`, its only writer).
    func refreshLayoutToolbar(animated: Bool)
    /// The post's comments sheet; `composing`: the keyboard up in its
    /// composer once the sheet is on screen.
    func presentComments(for id: PostID, composing: Bool)
    /// Posts `text` to the post as a reaction (the emote strip, #2651).
    func react(_ text: String, to id: PostID)
    var canAnimateBarItems: Bool { get }
}

/// #2651's bars, for a MEDIA page under the default layout. It writes no
/// bar: the composers ask it, and stay the bars' only writers.
///
/// ```
///   TOP     [‹] alone
///   BOTTOM  no bar: `[↗ ☆ 💬 ♥] │ emotes` is the PAGE's
///           (`SnapPageFooter`, #2779), ◉ the column's, alone
///   text page: the classic bars
/// ```
///
/// ⚠️ THE FOOTER LEFT THE TOOLBAR (the owner's eighth device check). Hosted
/// as bar items, the footer's views were placed by the bar —
/// at x 0, then 25, 27 and 33 pt in through a map present, scaled with the
/// card — and either jumped at the landing or showed ~0.5 s after it. Drawn
/// by the page, like the caption and the strip, they fly inside the card
/// from the first frame and nothing is handed over.
///
/// ⚠️ NO ITEMS, AND NO BAR (#2667). The stack's toolbar is hidden over a
/// media page (`SnapToolbarComposer.presentToolbar`). A hidden bar takes its
/// height out of the page's safe area (measured on the iOS 27.2 simulator:
/// 86 → 34 pt, the caption and the strip dropped, the footer sat on the home
/// indicator), so the page holds the zone itself (`SnapToolbarZone`). #2651
/// kept the bar up with one invisible item instead: a bar no one left, so a
/// profile popped off the post kept its items over it to the pop's end.
@MainActor
final class SnapLayoutBars {
    private unowned let host: any SnapLayoutBarsHost
    /// #3044: a media page's actions beside Follow, the strip the emotes
    /// alone (`SnapPageLayout.actionsBesideFollowFromFlags`). Set before the
    /// pages are configured (tests).
    var actionsBesideFollow = SnapPageLayout.actionsBesideFollowFromFlags()

    init(host: any SnapLayoutBarsHost) {
        self.host = host
    }

    /// The settled page; before the first settle, the page the screen opens on.
    private var settledModel: FeedItemDisplayModel?
    private var pageModel: FeedItemDisplayModel? { settledModel ?? host.arrivalModel }

    /// The bars wear #2651's layout: the default one, over a media page — or
    /// a page not known yet, which is one (`arrivalHasMedia`): the bars are
    /// the layout's from the first frame, never swapped in mid-transition.
    var wearsLayout: Bool {
        host.layout.hasPageFooter && (pageModel.map { $0.mediaURL != nil } ?? true)
    }

    /// Over a media page, the footer is #2651's: no items.
    var ownsToolbar: Bool { wearsLayout }

    /// The toolbar over a media page under the default layout: no items, so
    /// no bar (#2667); nil otherwise. Over `model` when given: the page the
    /// viewport hands the bar to, before it settles (#2855, the owner's
    /// device check: the settled TEXT page answered nil, and the classic
    /// bar showed over the media page arriving).
    func toolbarItems(over model: FeedItemDisplayModel? = nil) -> [UIBarButtonItem]? {
        ownsToolbar(over: model) ? [] : nil
    }

    /// Whether the layout's footer owns the bar over `model` — the page the
    /// bar is handed to — or, with none, over the settled page (`ownsToolbar`).
    func ownsToolbar(over model: FeedItemDisplayModel?) -> Bool {
        guard let model else { return ownsToolbar }
        return host.layout.hasPageFooter && model.mediaURL != nil
    }

    /// The settled page (`SnapSettledPageChrome.updateBarChrome`).
    func settle(on model: FeedItemDisplayModel) {
        guard host.layout.hasPageFooter else { return }
        settledModel = model
    }

    // MARK: - The gallery's "2/5" (#2784)

    /// The top bar's counter over a gallery: one item per post, its words
    /// updated in place as the pages cross (#2878).
    let pageCounter = SnapPageCounterItem()
    /// The settled page's strip, whose pages the counter follows.
    private weak var followedStrip: SnapChromeMediaStrip?
    private var galleryPosition: (page: Int, count: Int)?

    /// Whether the bar's items may move as they change: Reduce Motion gives
    /// the new value at once, the counter's new post included (#2878).
    /// Injected by tests.
    var reducesMotion: () -> Bool = { UIAccessibility.isReduceMotionEnabled }

    /// Follows the settled page's gallery (`SnapSettledPageChrome`), before
    /// the bars are run: the counter is in them only over a gallery.
    func followGallery(of strip: SnapChromeMediaStrip?) {
        if followedStrip !== strip { followedStrip?.onGalleryPage = nil }
        followedStrip = strip
        galleryPosition = strip?.galleryPosition
        if let galleryPosition {
            pageCounter.set(page: galleryPosition.page, of: galleryPosition.count, on: pageModel?.id)
        }
        strip?.onGalleryPage = { [weak self] page, count in
            guard let self else { return }
            let had = galleryPosition != nil
            galleryPosition = count >= 2 ? (page, count) : nil
            if count >= 2 { pageCounter.set(page: page, of: count, on: pageModel?.id) }
            // A page that turned into a gallery, or out of one: the bar runs
            // again; a page crossed only changes the words.
            if had != (galleryPosition != nil) { refreshNavigationRuns() }
        }
    }

    /// The counter's item over a gallery on a media page, nil otherwise.
    ///
    /// ⚠️ FROM THE POST FIRST, the strip after: on arrival the bars are run
    /// before the page's strip has its pages, and the counter only came in at
    /// the first page crossed (filmed, 2026-12-08). The post knows its pages
    /// from the start: "1/n" until the strip says where the viewer is.
    var galleryCounterItem: UIBarButtonItem? {
        guard wearsLayout else { return nil }
        let pages = pageModel?.mediaPages.count ?? 0
        guard let position = galleryPosition ?? (pages >= 2 ? (0, pages) : nil) else { return nil }
        pageCounter.set(page: position.page, of: position.count, on: pageModel?.id)
        return pageCounter.item
    }

    /// After the toolbar's post actions: the footer, then the top bar (no
    /// balance over a media page).
    func settleBars() {
        guard host.layout.hasPageFooter else { return }
        host.refreshLayoutToolbar(animated: host.canAnimateBarItems)
        refreshNavigationRuns()
    }

    /// The top bar's runs as they stand, with the bar's own transition: a
    /// counter coming, going or on a new post (a new item) moves with it;
    /// under Reduce Motion, nothing moves (#2878).
    private func refreshNavigationRuns() {
        let animated = host.canAnimateBarItems && !reducesMotion()
        #if DEBUG
        debugNavigationRuns.append(animated)
        #endif
        host.refreshLayoutNavigationRuns(animated: animated)
    }

    /// The quick comment over the post (#2760), in its tray (#2783).
    private(set) lazy var quickComment = SnapQuickComment(host: host)

    /// The bar's 💬 (`SnapPageFooter`, #2779): the quick composer over the
    /// post, in its dark tray on the keys (#2783, the owner 2026-12-07); its
    /// "View comments" opens the sheet at rest.
    func openComments(for id: PostID) {
        #if DEBUG
        debugCommentOpenings.append(id)
        #endif
        quickComment.open(for: id)
    }

    /// The comments item beside Follow (#3056): the comments sheet at rest,
    /// the top comment's path (`SnapCommentsCoordinator.presentComments`).
    func openCommentsSheet(for id: PostID) {
        #if DEBUG
        debugSheetOpenings.append(id)
        #endif
        host.presentComments(for: id, composing: false)
    }

    /// A tap in the emote strip: the emote posted to the post as a reaction
    /// (`FeedViewModel.react`).
    func react(with emote: Emote, to id: PostID) {
        #if DEBUG
        debugReactions.append(emote.id)
        #endif
        host.react(emote.insertionText, to: id)
    }

    #if DEBUG
    /// Whether each run of the top bar was animated, in order. Tests.
    private(set) var debugNavigationRuns: [Bool] = []

    /// Every emote reacted with, in order. Tests.
    private(set) var debugReactions: [String] = []

    /// Every opening of the quick composer from the bar, in order. Tests.
    private(set) var debugCommentOpenings: [PostID] = []

    /// Every opening of the comments sheet from the comment row, in order.
    /// Tests.
    private(set) var debugSheetOpenings: [PostID] = []
    #endif
}
