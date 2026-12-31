import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import MapsInterface
import UIKit

/// Owns the Home tab: the map surface vended by the Maps feature behind the
/// `MapsFeatureBuilding` seam, on its own navigation stack (Step B pushes/
/// presents the vertical snap feed here).
///
/// **The TAB is "Home"; the FEATURE is still Maps.** The tab was called
/// "Maps" until 2026-09-26, which named the instrument rather than the job,
/// then "Explore" until #2617 (the owner 2026-11-29): the first tab is the
/// app's home, and it still opens the map. Only the shell's words changed each
/// time — the `Maps` package, `MapsViewController`, `MapsFeatureBuilding` and
/// every `-maps-*` DEBUG launch argument keep their names, because inside the
/// feature it IS a map.
@MainActor
final class HomeTabCoordinator: TabCoordinator {
    var childCoordinators: [Coordinator] = []
    let navigationController: UINavigationController = ArbitratedNavigationController()

    private let container: AppContainer
    private let notificationsButtonItem: UIBarButtonItem
    /// The "+" (a member's) or Sign in (a guest's), at the screen's edge
    /// (#2489). Built by the shell, which opens what it offers.
    private let createItem: CreateBarItem
    /// The trailing group, handed to the bar only when its list changes (R3).
    private let trailingItems = BarItemStore()
    /// The leading group: the bell, then the map's location button while
    /// location is not allowed (#3162, #3241).
    private let leadingItems = BarItemStore()

    /// The owner's house crossed by a road (#2617, `core.home`), in place of
    /// their folded map (#2413) — the tab glyphs are the owner's own (#1191);
    /// its selected face is set by the shell
    /// (`MainTabCoordinator.refreshTabGlyphs`, #1197).
    private(set) lazy var tab: UITab = {
        let tab = UITab(
            title: "Home",
            image: TabGlyph.home.image(selected: false, badged: false),
            identifier: AppTab.home.rawValue
        ) { [navigationController] _ in navigationController }
        return tab
    }()

    /// Search, at the very edge of the trailing group, the "+" beside it.
    ///
    /// Constructed by the coordinator so the tap is owned by navigation and
    /// the Maps package stays navigation-agnostic.
    private lazy var searchButtonItem: UIBarButtonItem = BarItems.icon(
        id: BarItems.SharedID.search, image: AppSymbol.search.image(), label: "Search"
    ) { [weak self] in
        self?.container.router.route(to: .search)
    }

    // NO BALANCE ON THE MAP (#2336, the owner 2026-11-12): the likes balance
    // shows where likes are spent or earned, and nothing is spent on the map —
    // a tap opens the post, which wears the balance itself. So this
    // coordinator builds no `WalletBadgeInstaller`; a screen pushed onto this
    // stack (a post, a profile, the search results) brings its own badge, and
    // the shared identifier lets UIKit take it in and out of the bar cleanly.

    /// The screen wearing the bar items, for the reinstall.
    private weak var mapViewController: UIViewController?

    /// Signed in or out: the map's people (dock, Friends / Following rows)
    /// belong to the viewer, and this stack is not rebuilt for that.
    func viewerDidChange() {
        (mapViewController as? any MapViewerRefreshing)?.viewerDidChange()
        installBarItems()
    }

    init(container: AppContainer, notificationsButtonItem: UIBarButtonItem, createItem: CreateBarItem) {
        self.container = container
        self.notificationsButtonItem = notificationsButtonItem
        self.createItem = createItem
    }

    func start() {
        let mapViewController = container.mapsFeature.makeMapViewController()
        self.mapViewController = mapViewController
        // The Notifications (bell) entry point lives here — and only here: a
        // navigationItem belongs to this one view controller, so no other tab
        // can show it and nothing needs conditional hiding. It is injected by
        // the shell (it carries unread state) so the Maps package stays
        // Notifications-agnostic.
        //
        // The avatar that used to sit to its right is gone: Profile is a root
        // tab now, and two entry points to one destination is one too many.
        // ⚠️ THE BELL MOVED TO THE LEADING EDGE. The balance that stood
        // inboard of the search went (#2336), and the tab bar's "+" came to
        // the bar (#2489): the header reads `[bell] … (search) (+)` (#3139), the location
        // button beside the bell while it has something to ask (#3241).
        // ⚠️ THE TAB'S NAME IS NOT IN THE BAR: the map writes its place there
        // (#3240). "Maps" (the tab's name then; "Home" now)
        // was written here for a while (the controller is navigation-agnostic,
        // so the coordinator was the one place to write it); it went with For
        // You's on 2026-09-22 — the two roots' headers carry their controls and
        // nothing else, and the tab bar already says the word.
        // The chevron on every screen pushed from here stays bare — see the
        // same line on the other roots for the widths it protects.
        mapViewController.navigationItem.backButtonDisplayMode = .minimal
        // The title is the place's name (#3240), not where a long press on a
        // chevron goes back to.
        mapViewController.navigationItem.backButtonTitle = "Home"
        navigationController.viewControllers = [mapViewController]
        // The guest without location's way out leads the bar (#1907): it comes
        // and goes with the map's offer.
        (mapViewController as? any GuestLocationOffering)?.onGuestLocationOfferChange = { [weak self] _ in
            self?.applyBarItems()
        }
        (mapViewController as? any MapLocateItemProviding)?.onLocateItemChange = { [weak self] in
            self?.applyBarItems()
        }
        installBarItems()
        // No `-open-wallet` here any more: the map wears no badge (#2336); the
        // Profile tab's badge presents the sheet at launch (#2455).
    }

    /// The header for the viewer now: a member's `[bell] … (search) (+)`,
    /// a guest's `… (search) (Sign in)` (#1146, the owner 2026-10-14: no bell
    /// for a guest; #2489: the "+" and Sign in). No balance for either
    /// (#2336). Run at start and on every sign-up and sign-out, so the items
    /// come and go without a relaunch.
    private func installBarItems() {
        applyBarItems()
    }

    /// "Allow location" (#1907): the location glyph and the title in one
    /// bubble the bar draws (`BarItems.labeled`); a tap asks, or opens
    /// Settings once denied.
    private func allowLocationItem(for offering: (any GuestLocationOffering)?) -> UIBarButtonItem {
        let (item, label) = BarItems.labeled(
            id: Self.allowLocationItemID, title: "Allow location", image: AppSymbol.location.image(role: .primary)
        ) { [weak offering] in offering?.allowGuestLocation() }
        label.accessibilityHint = "Shows posts around you"
        return item
    }

    static let allowLocationItemID = "explore.allow-location"

    private func applyBarItems() {
        guard let map = mapViewController else { return }
        let isMember = container.memberGate.isMember
        // ⚠️ `[0]` IS THE SCREEN EDGE: the "+" (or a guest's Sign in) holds
        // the corner, search just inboard (#3139) — the same item, re-dressed
        // in place on a sign-in or a sign-out, so the list does not change
        // and the bar is not handed it again. No balance on the map (#2336).
        // No Shop door (#1494, the owner 2026-10-21): the Rewards sheet's
        // Shop tile and the stake menu open it.
        createItem.showSignIn(!isMember)
        trailingItems.apply(trailing: createItem.trailingGroup(search: searchButtonItem), to: map, animated: false)
        // ⚠️ `viewIfLoaded`: reading `view` would load the map here, and its
        // `viewDidLoad` re-enters this method with the real offer — which
        // this call, computed before, would then overwrite.
        leadingItems.apply(
            leading: leadingGroup(isMember: isMember, map: map), to: map.navigationItem,
            animated: map.viewIfLoaded?.window != nil
        )
        // Said on every screen, so true on every screen.
        let locates = (map as? any MapLocateItemProviding)?.locatesOnReselect == true
        tab.accessibilityHint = locates ? "On the map, goes to where you are" : nil
    }

    /// The bell at the edge, a member's alone, then the location button
    /// (#3162) until location is allowed (#3241), each in its own bubble. "Allow location" takes the arrow's
    /// place while the map offers it to a guest (#1907): never both.
    private func leadingGroup(isMember: Bool, map: UIViewController) -> [UIBarButtonItem] {
        let bell = isMember ? [notificationsButtonItem] : []
        if !isMember, let offering = map as? any GuestLocationOffering, offering.offersGuestLocation {
            return [leadingItems.item(Self.allowLocationItemID, make: { allowLocationItem(for: offering) })]
        }
        return bell + [(map as? any MapLocateItemProviding)?.locateBarItem].compactMap(\.self)
    }
}
