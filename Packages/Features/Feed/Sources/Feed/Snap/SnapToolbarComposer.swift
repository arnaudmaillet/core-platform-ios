import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import LaunchArguments
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// What the full-screen feed's toolbar asks of its screen (#2387): the page
/// in front, the viewer's saved pile, and whether a bar change may animate now.
///
/// A view controller: the bar stands in its navigation controller's view.
@MainActor
protocol SnapToolbarComposerHost: UIViewController {
    /// The page the screen shows or is about to, and whether it is a media
    /// post when it is not known yet.
    var arrivalModel: FeedItemDisplayModel? { get }
    var arrivalHasMedia: Bool { get }
    var unavailablePostIDs: Set<PostID> { get }
    var bookmarks: PostBookmarkStore { get }
    /// On screen, and no transition or flight owns the bar's items.
    var canAnimateBarItems: Bool { get }
    /// The page's toolbar items (#2844, #3090).
    var pageToolbar: SnapPageToolbar { get }
    func snapCell(for id: PostID) -> SnapFeedCell?
}

/// The full-screen feed's bottom toolbar (#2387): the page's items
/// (`SnapPageToolbar`, the same on a text page and on a media one, #3090),
/// and the bar's presence across pushes and pops. The bar is up on every page:
/// nothing hides it from one to the next.
///
/// ⚠️ THE ONLY WRITER OF THE BAR'S ITEMS (`SnapReaderBar`, the screen's own,
/// #3160; the stack's toolbar stays hidden): the page in front has its
/// run handed over when its list of items changes (`refreshPage`,
/// `refreshRun`). Every other change is made IN PLACE, on the item that stays
/// (bar contract, #2331).
///
/// ⚠️ SYNCHRONOUS WITH ITS SCREEN: every entry point runs in the caller's
/// turn, where the screen called it before — the settle (`updateBarChrome`),
/// the picture's change of owner (`updateViewportPlayback`), the appearance
/// and disappearance callbacks.
@MainActor
final class SnapToolbarComposer {
    private unowned let host: any SnapToolbarComposerHost

    init(host: any SnapToolbarComposerHost) {
        self.host = host
    }

    /// The navigation controller the bar stands in, kept across the screen's own
    /// pop: `navigationController` is already nil at `viewDidDisappear`.
    private weak var toolbarHost: UINavigationController?
    /// Whether the bar has items to show: once the view has loaded
    /// (`configureToolbarItems`), and never under `-no-toolbar`.
    private(set) var hasItems = false
    /// The post whose star is drawn (`drawnBookmarkSymbol`) — the page the bars
    /// last settled on. Nil before the first.
    private(set) var bookmarkGlyphPostID: PostID?
    /// Its star as last drawn.
    private(set) var drawnBookmarkSymbol = AppSymbol.save.rawValue

    // MARK: - The items

    /// The bar's first items, as the view loads.
    func configureToolbarItems() {
        hasItems = true
        #if DEBUG
        // `-no-toolbar`: the upper bound on what trimming the footer can buy.
        // Measured (push work, 3 runs): the floating bar's machinery costs ~45
        // ms cold and ~14 ms warm whatever is in it, against ~2 ms for one
        // platter fewer — the lever is architectural, not the item count.
        if LaunchArgument.noToolbar.isPassed() { hasItems = false }
        #endif
        readerBar.setItems(footerToolbarItems(), animated: false)
    }

    /// The screen's own bar (#3160).
    let readerBar = SnapReaderBar(frame: CGRect(x: 0, y: 0, width: 400, height: SnapReaderBar.itemSide))

    /// Optimistic local toggle (no backend seam yet — see the set's comment);
    /// the star flips immediately, scoped to the acted-on post. `then`: once saved or unsaved, for a
    /// second glyph drawing the same fact (a text page's card, #2704).
    func toggleBookmark(for id: PostID, then done: (() -> Void)? = nil) {
        guard !host.unavailablePostIDs.contains(id) else { return }
        let bookmarks = host.bookmarks
        // The fill says it; the hand feels it, saving only (#803, #1881).
        MemberGates.toggle(.save, from: host, isOn: { bookmarks.isSaved(id.rawValue) }, flip: {
            Feedback.toggled(on: bookmarks.toggle(id.rawValue))
        }, then: { [weak self] in
            self?.refreshBookmarkGlyph(for: id)
            done?()
        })
    }

    /// Points the star at `id`'s state — called on toggle, when
    /// the active page changes, and when the saved fact of the post it draws
    /// changes anywhere (`savedObservation`).
    func refreshBookmarkGlyph(for id: PostID) {
        bookmarkGlyphPostID = id
        let saved = host.bookmarks.isSaved(id.rawValue)
        drawnBookmarkSymbol = Self.bookmarkSymbol(saved: saved)
        host.snapCell(for: id)?.chrome.actionColumn.setSaved(saved)
    }

    /// The save glyph (#1128): the star, outline at rest; filled in the
    /// save gold once saved (`SaveStar`, the one contract, #1190).
    static func bookmarkSymbol(saved: Bool) -> String {
        SaveStar.symbol(saved: saved)
    }

    // MARK: - Toolbar visibility

    /// The bar over the screen, with the page's items: it comes with the
    /// transition bringing the screen in (`SnapReaderBar.show`). The stack's own
    /// bar has nothing to show here, and leaves if the last screen had it.
    func presentToolbar() {
        guard let nav = host.navigationController else { return }
        toolbarHost = nav
        // The page the screen arrives on, whatever it left on (a kept screen
        // opens on another post).
        handOver(animated: false)
        if hasItems {
            readerBar.stand(in: nav.view)
            BarTouchGuard.declareBar(readerBar)
            readerBar.show(true, with: host.transitionCoordinator)
        }
        holdToolbarZone()
        if !nav.isToolbarHidden { nav.setToolbarHidden(true, animated: host.transitionCoordinator != nil) }
    }

    /// Keeps the bar's zone in the page's bottom safe area (`SnapToolbarZone`):
    /// UIKit gives none for a bar of the screen's own, and a screen leaving over
    /// this one may still show the stack's. The page's own inset is what UIKit's
    /// leaves out. Called from every safe-area change.
    func holdToolbarZone() {
        guard let window = host.view.window else { return }
        let own = host.additionalSafeAreaInsets.bottom
        let indicator = window.safeAreaInsets.bottom
        let extra = SnapToolbarZone.extraInset(
            reserving: hasItems, provided: host.view.safeAreaInsets.bottom - own,
            indicator: indicator, zone: SnapToolbarZone.height(indicator: indicator)
        )
        if readerBar.superview != nil, let nav = toolbarHost { readerBar.stand(in: nav.view) }
        guard abs(extra - own) > 0.5 else { return }
        host.additionalSafeAreaInsets.bottom = extra
    }

    /// The exit leg: the bar goes with the transition carrying the feed away, at
    /// once without one (a tab switch); a close given up puts it back.
    func concealToolbar() {
        readerBar.show(false, with: host.transitionCoordinator)
    }

    /// The screen is gone, not only covered by another tab: its bar goes too.
    func settleToolbarAfterDisappearance() {
        handedModel = nil
        guard let nav = toolbarHost, nav.topViewController !== host else { return }
        readerBar.removeFromSuperview()
    }

    // MARK: - The page's own items (#2844, #3090)

    /// The page the bar was last handed to (`refreshPage`): ahead of the
    /// settled one through a page change.
    private var handedModel: FeedItemDisplayModel?

    /// The page the bar stands under: the one handed over, or the page the
    /// screen opens on — which may not be known yet.
    private var pageInFront: SnapPageToolbar.Page {
        guard let model = handedModel ?? host.arrivalModel else {
            return SnapPageToolbar.Page(id: nil, isText: !host.arrivalHasMedia)
        }
        return SnapPageToolbar.Page(id: model.id, isText: model.mediaURL == nil)
    }

    /// The text page in front, nil on a media page. Its card holds the like,
    /// the star and the share, and names the author (#2704).
    var textPageID: PostID? {
        let page = pageInFront
        return page.isText ? page.id : nil
    }

    /// Points the toolbar at `model`, the page in front: its items dressed in
    /// place, the run handed over only when its list changes, animated where
    /// the bar can be seen (R3).
    func refreshPage(for model: FeedItemDisplayModel, animated: Bool) {
        handedModel = model
        handOver(animated: animated)
        holdToolbarZone()
    }

    /// The page's run changed (#3020: the jump, or the read item, came or
    /// went): handed over, so UIKit morphs the bar — the staying items the
    /// same instances.
    func refreshRun() {
        handOver(animated: true)
    }

    private func handOver(animated: Bool) {
        let items = footerToolbarItems()
        guard !(readerBar.items ?? []).elementsEqual(items, by: ===) else { return }
        readerBar.setItems(items, animated: animated && host.canAnimateBarItems)
    }

    /// The page's items, none while the bar has nothing to show.
    func footerToolbarItems() -> [UIBarButtonItem] {
        hasItems ? host.pageToolbar.items(for: pageInFront) : []
    }
}
