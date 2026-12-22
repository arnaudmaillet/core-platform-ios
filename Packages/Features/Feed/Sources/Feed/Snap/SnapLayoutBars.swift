import CoreModels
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
    /// The post's comments sheet; `composing`: the keyboard up in its
    /// composer once the sheet is on screen.
    func presentComments(for id: PostID, composing: Bool)
    var canAnimateBarItems: Bool { get }
}

/// #2651's bars, for a MEDIA page under the default layout. It writes no
/// bar: the composers ask it, and stay the bars' only writers.
///
/// ```
///   TOP     [‹] alone
///   BOTTOM  [ Add a comment… ][💬→ 27], the page's toolbar on every kind of
///           page (`SnapPageToolbar`, #3090); ♥ ☆ ↗ are the author line's,
///           ◉ the column's, alone
///   text page: the classic top bar
/// ```
///
/// ⚠️ THE COMMENT ROW IS THE STACK'S TOOLBAR AGAIN (#3090, the owner
/// 2026-12-22), after #2651 had drawn it in the page: a bar that stays put
/// while the pages scroll under it, one component for a text page and a media
/// page, and no hide and show between the two (#2667, #2855).
@MainActor
final class SnapLayoutBars {
    private unowned let host: any SnapLayoutBarsHost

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

    /// After the toolbar's post actions: the top bar (no balance over a media
    /// page).
    func settleBars() {
        guard host.layout.hasPageFooter else { return }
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

    /// The toolbar's field (#3056, #3090): the quick composer over the post,
    /// out of `field` (#2783, the owner 2026-12-07); its "View comments" opens
    /// the sheet at rest.
    func openComments(for id: PostID, from field: UIView? = nil) {
        #if DEBUG
        debugCommentOpenings.append(id)
        #endif
        quickComment.open(for: id, from: field)
    }

    /// The toolbar's read item (#3056, #3090): the comments sheet at rest,
    /// the top comment's path (`SnapCommentsCoordinator.presentComments`).
    func openCommentsSheet(for id: PostID) {
        #if DEBUG
        debugSheetOpenings.append(id)
        #endif
        host.presentComments(for: id, composing: false)
    }

    #if DEBUG
    /// Whether each run of the top bar was animated, in order. Tests.
    private(set) var debugNavigationRuns: [Bool] = []

    /// Every opening of the quick composer from the bar, in order. Tests.
    private(set) var debugCommentOpenings: [PostID] = []

    /// Every opening of the comments sheet from the bar, in order. Tests.
    private(set) var debugSheetOpenings: [PostID] = []
    #endif
}
