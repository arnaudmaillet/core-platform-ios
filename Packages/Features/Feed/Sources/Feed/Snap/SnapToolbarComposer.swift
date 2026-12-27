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
/// A view controller: the toolbar is its navigation controller's, and its
/// items are the screen's `toolbarItems`.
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
/// ⚠️ THE ONLY WRITER OF THE SCREEN'S `toolbarItems`: the page in front has its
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

    /// The navigation controller whose toolbar this feed is showing — held
    /// weakly across its own pop, when `navigationController` is already nil
    /// but the toolbar bookkeeping must still be settled (`viewDidDisappear`).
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
        host.toolbarItems = footerToolbarItems()
    }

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

    /// The toolbar's push/pop choreography — UIKit's, through UIKit's API.
    ///
    /// ⚠️ NATIVE CHROME IS UIKIT'S (see `TabBarRevealPolicy`). This used to
    /// show the bar unanimated and then fade its `alpha` 0 → 1 on the
    /// transition coordinator, and the grab faded it 1 → 0 with the finger.
    /// Both are gone: `setToolbarHidden(_:animated:)` is the whole of it, and
    /// with a transition in flight UIKit animates the change alongside it, the
    /// way it animates a navigation bar's items.
    ///
    /// ⚠️ THE GEOMETRY QUESTION the unanimated show used to answer: the bottom
    /// safe area has to be final before a zoom present's `layoutIfNeeded`
    /// bakes the flight replica's insets. UIKit's animated form commits the
    /// toolbar's frame (and the safe area it implies) as a model value inside
    /// its own animation block, so it is final before the transition lays
    /// anything out — `-dock-trace` prints the safe area either side of the
    /// call to prove it on a device.
    func presentToolbar() {
        guard let nav = host.navigationController else { return }
        toolbarHost = nav

        // The stack's toolbar is shown by this screen alone, so configuring
        // the shared instance here cannot fight another owner. Transparent
        // for the same reason the navigation bar is: full-bleed media, no
        // scroll-edge darkening, items carry their own legibility.
        let appearance = UIToolbarAppearance()
        appearance.configureWithTransparentBackground()
        nav.toolbar.standardAppearance = appearance
        nav.toolbar.compactAppearance = appearance
        nav.toolbar.scrollEdgeAppearance = appearance
        // The label's ink, white over a media page: the bar's look follows the
        // page through its style alone (`SnapChromeThemeLender`), once.
        nav.toolbar.tintColor = .label

        // The page the screen arrives on, whatever it left on (a kept screen
        // opens on another post).
        handOver(animated: false)
        // Hidden only with nothing to show (`-no-toolbar`): every page has its
        // items (#3090).
        let hidden = (host.toolbarItems ?? []).isEmpty
        holdToolbarZone()
        guard nav.isToolbarHidden != hidden else { return }
        #if DEBUG
        let safeBefore = host.view.safeAreaInsets.bottom
        #endif
        nav.setToolbarHidden(hidden, animated: host.transitionCoordinator != nil)
        #if DEBUG
        if LaunchArgument.dockTrace.isPassed() {
            host.view.layoutIfNeeded()
            print("[dock] feed toolbar hidden=\(hidden) animated=\(host.transitionCoordinator != nil)"
                + " safeB \(safeBefore) -> \(host.view.safeAreaInsets.bottom)"
                + " alpha=\(nav.toolbar.alpha)")
        }
        #endif
    }

    /// Keeps the bar's zone in the page's bottom safe area (`SnapToolbarZone`)
    /// while the bar is up but UIKit has not given the zone yet: the bar's
    /// inset lands a layout pass after the bar (86 → 34 → 86 pt, measured),
    /// and a screen leaving over this one may have hidden it. The page's own
    /// inset is what UIKit's leaves out. Called from every safe-area change,
    /// so a bar shown or hidden by another screen is matched in the same
    /// layout pass.
    func holdToolbarZone() {
        guard let window = host.view.window else { return }
        let own = host.additionalSafeAreaInsets.bottom
        let provided = host.view.safeAreaInsets.bottom - own
        let indicator = window.safeAreaInsets.bottom
        let barUp = host.navigationController.map { !$0.isToolbarHidden } == true
            && !(host.toolbarItems ?? []).isEmpty
        if barUp, host.navigationController?.topViewController === host, host.transitionCoordinator == nil {
            SnapToolbarZone.learn(provided: provided, indicator: indicator)
        }
        let extra = SnapToolbarZone.extraInset(
            reserving: hasItems,
            provided: provided, indicator: indicator, zone: SnapToolbarZone.height
        )
        #if DEBUG
        if LaunchArgument.dockTrace.isPassed() {
            print("[zone] hidden=\(host.navigationController?.isToolbarHidden ?? true)"
                + " items=\(host.toolbarItems?.count ?? 0) safeB=\(host.view.safeAreaInsets.bottom)"
                + " provided=\(provided) extra \(own) -> \(extra) zone=\(SnapToolbarZone.height)")
        }
        #endif
        guard abs(extra - own) > 0.5 else { return }
        host.additionalSafeAreaInsets.bottom = extra
    }

    /// The exit leg: UIKit hides the toolbar, alongside whatever transition is
    /// carrying the feed away (the percent-driven slide scrubs it with the
    /// finger; the zoom pop runs it on the transition clock; the free-floating
    /// grab runs it over the post-release remainder, exactly like the
    /// navigation bar's own item cross-fade on that leg). A cancelled close
    /// re-appears this screen, and `presentToolbar` puts it back the same way.
    func concealToolbar() {
        guard let nav = host.navigationController, !nav.isToolbarHidden else { return }
        // Hand the bar over intact when the incoming screen is a toolbar
        // owner too (the profile's filter tray): it adopts the shared
        // instance and reconfigures it in its own viewWillAppear — hiding it
        // here would fight that presentation, the flash this rule replaces.
        if successorUsesToolbar(on: nav) { return }
        // Instant paths (tab switch) have no transition to ride.
        nav.setToolbarHidden(true, animated: host.transitionCoordinator != nil)
    }

    /// Deterministic backstop for the toolbar's hide, in the one callback
    /// that fires only for *completed* disappearances. If the hide above was
    /// undone or never ran, settle it here so the screen underneath can never
    /// inherit a visible empty toolbar. Unanimated: nothing of this screen is
    /// on display any more.
    func settleToolbarAfterDisappearance() {
        handedModel = nil
        guard let nav = toolbarHost, !nav.isToolbarHidden,
              nav.topViewController !== host else { return }
        // Same handover rule as concealToolbar: a successor that shows its
        // own toolbar owns the bar now — settling it hidden would strand
        // that screen's chrome.
        if successorUsesToolbar(on: nav) { return }
        nav.setToolbarHidden(true, animated: false)
    }

    /// Whether the navigation stack's current top — the screen this feed is
    /// disappearing underneath or popping back to — presents toolbar items of
    /// its own. `topViewController` is already the successor by the time the
    /// disappearance callbacks run.
    private func successorUsesToolbar(on nav: UINavigationController) -> Bool {
        guard let top = nav.topViewController, top !== host else { return false }
        return top.toolbarItems?.isEmpty == false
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
        guard !(host.toolbarItems ?? []).elementsEqual(items, by: ===) else { return }
        host.setToolbarItems(items, animated: animated && host.canAnimateBarItems)
    }

    /// The page's items, none while the bar has nothing to show.
    func footerToolbarItems() -> [UIBarButtonItem] {
        hasItems ? host.pageToolbar.items(for: pageInFront) : []
    }
}
