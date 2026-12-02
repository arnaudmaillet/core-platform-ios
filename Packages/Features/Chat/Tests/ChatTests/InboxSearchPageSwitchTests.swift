import CoreNavigation
import DesignSystem
import Foundation
import Testing
import TestSupport
import UIKit
@testable import Chat

/// **One field for every page (#2604, the owner's device check,
/// 2026-12-02).** A page switch keeps the field as it was, open or
/// collapsed, and never changes the bar's height: only the pages slide. The
/// incoming page sits under the bar as it is, without a later adjustment,
/// and its next scroll drives the field.
///
/// UIKit decides per page instead: handed a scrolled list under an open
/// field, it collapses the field in the next layout pass. At the end of a
/// swipe, that was a jump on the owner's device. `handOverTrackedList`
/// holds the field open across the hand-over.
@MainActor @Suite(.serialized)
struct InboxSearchPageSwitchTests {
    private final class Table: UIViewController, InboxSurface, UITableViewDataSource {
        let category: MessagesCategory
        let chrome = InboxSurfaceChrome()
        var onChromeChange: ((InboxSurfaceChrome) -> Void)?
        let table = UITableView(frame: .zero, style: .plain)
        var listScrollView: UIScrollView? { table }
        func surfaceDidBecomeActive() {}

        init(_ category: MessagesCategory) {
            self.category = category
            super.init(nibName: nil, bundle: nil)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func viewDidLoad() {
            super.viewDidLoad()
            table.register(UITableViewCell.self, forCellReuseIdentifier: "row")
            table.dataSource = self
            table.rowHeight = 72
            table.pin(to: view)
        }

        func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 40 }

        func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
            let cell = tableView.dequeueReusableCell(withIdentifier: "row", for: indexPath)
            cell.textLabel?.text = "Row \(indexPath.row)"
            return cell
        }
    }

    /// The inbox as a tab's root, on screen at an iPhone 17 Pro Max's size.
    @MainActor
    private struct Hosted {
        let window: UIWindow
        let screen: MessagesInboxViewController
        let navigation: UINavigationController
        let lists: [UITableView]

        var chats: UITableView { lists[0] }
        var requests: UITableView { lists[1] }

        func fieldHeight() -> CGFloat {
            guard let field = screen.navigationItem.searchController?.searchBar else { return 0 }
            return field.convert(field.bounds, to: window).height
        }

        func barBottom() -> CGFloat {
            navigation.navigationBar.convert(navigation.navigationBar.bounds, to: window).maxY
        }

        func firstRowTop(of list: UITableView) -> CGFloat? {
            guard let cell = list.cellForRow(at: IndexPath(row: 0, section: 0)) else { return nil }
            return cell.convert(cell.bounds, to: window).minY
        }

        /// The topmost row on screen, and where it stands.
        func topVisibleRow(of list: UITableView) -> (IndexPath, CGFloat)? {
            guard let path = list.indexPathsForVisibleRows?.min(),
                  let cell = list.cellForRow(at: path) else { return nil }
            return (path, cell.convert(cell.bounds, to: window).minY)
        }

        func rowTop(_ path: IndexPath, of list: UITableView) -> CGFloat? {
            guard let cell = list.cellForRow(at: path) else { return nil }
            return cell.convert(cell.bounds, to: window).minY
        }

        /// How far the list is scrolled from its top.
        func scrolled(_ list: UITableView) -> CGFloat {
            list.contentOffset.y + list.adjustedContentInset.top
        }

        func layOut() async {
            _ = await settle(looks: 20) { false }
            window.layoutIfNeeded()
        }

        /// A page not in front scrolled down, as a swipe left it.
        func scrollAway(_ list: UITableView) {
            list.setContentOffset(CGPoint(x: 0, y: list.contentOffset.y + 400), animated: false)
            window.layoutIfNeeded()
        }

        /// A drag down the list, far enough to collapse the field.
        func scrollDown(_ list: UITableView) async -> Bool {
            list.setContentOffset(CGPoint(x: 0, y: list.contentOffset.y + 400), animated: false)
            return await settle(looks: 200) {
                window.layoutIfNeeded()
                return fieldHeight() < 1
            }
        }

        /// A tap on a segment of the selector, and the layout that draws
        /// the next frame, before any later turn could correct it.
        func tap(_ index: Int) {
            screen.debugSelector.debugSimulateTap(at: index)
            window.layoutIfNeeded()
        }
    }

    private func host() async -> Hosted {
        let repository = FirstRenderChatProvider()
        let viewModel = InboxSearchViewModel(
            catalog: InboxCatalog(repository: repository), viewer: repository,
            people: FirstRenderPeopleDirectory(), debounce: .zero
        )
        let surfaces = [Table(.all), Table(.requests), Table(.suggestions)]
        let screen = MessagesInboxViewController(
            surfaces: surfaces, searchResults: InboxSearchResultsViewController(viewModel: viewModel)
        )
        let navigation = UINavigationController(rootViewController: screen)
        let tabs = UITabBarController()
        tabs.viewControllers = [navigation, UINavigationController(rootViewController: UIViewController())]
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.rootViewController = tabs
        window.isHidden = false
        let hosted = Hosted(window: window, screen: screen, navigation: navigation, lists: surfaces.map(\.table))
        await hosted.layOut()
        return hosted
    }

    /// The bar and the incoming page's top row, in the frame the switch
    /// lays out and once it has settled: nothing moves in between.
    private func expectNothingMoves(
        after index: Int, in hosted: Hosted, open: Bool
    ) async throws {
        let barBefore = hosted.barBottom()
        hosted.tap(index)
        #expect(hosted.screen.debugActiveIndex == index)
        let list = hosted.lists[index]
        let (path, top) = try #require(hosted.topVisibleRow(of: list), "no row on the incoming page")
        let fieldOnSwitch = hosted.fieldHeight()
        #expect(open ? fieldOnSwitch >= 36 : fieldOnSwitch < 1, "the switch changed the field: \(fieldOnSwitch)")
        #expect(abs(hosted.barBottom() - barBefore) <= 0.5, "the switch changed the bar: \(hosted.barBottom())")

        await hosted.layOut()
        #expect(abs(hosted.fieldHeight() - fieldOnSwitch) <= 0.5, "the field changed after: \(hosted.fieldHeight())")
        #expect(abs(hosted.barBottom() - barBefore) <= 0.5, "the bar changed after the switch: \(hosted.barBottom())")
        let settled = try #require(hosted.rowTop(path, of: list), "the row left the screen")
        #expect(abs(settled - top) <= 0.5, "the incoming page moved after the switch: \(top) → \(settled)")
    }

    /// An open field, Requests at its top: open, Requests' first row right
    /// under it, and Requests' first scroll collapses it.
    @Test func anOpenFieldStaysOpenOverAPageAtItsTop() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(hosted.fieldHeight() >= 36, "the field is not open before the switch")

        try await expectNothingMoves(after: 1, in: hosted, open: true)

        let row = try #require(hosted.firstRowTop(of: hosted.requests), "no first row on Requests")
        #expect(abs(row - hosted.barBottom()) <= 0.5, "Requests does not start under the field: \(row)")
        #expect(abs(hosted.scrolled(hosted.requests)) <= 0.5, "Requests left its top")
        #expect(hosted.screen.navigationItem.hidesSearchBarWhenScrolling, "the field no longer collapses")
        #expect(await hosted.scrollDown(hosted.requests), "Requests' scroll does not collapse the field")
    }

    /// An open field, Requests scrolled (as a swipe left it): the field
    /// stays open, Requests keeps its place, and its next scroll collapses
    /// the field. This is the switch UIKit collapsed on its own.
    @Test func anOpenFieldStaysOpenOverAScrolledPage() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        hosted.tap(1)
        await hosted.layOut()
        hosted.tap(0)
        await hosted.layOut()
        hosted.scrollAway(hosted.requests)
        let requestsScrolled = hosted.scrolled(hosted.requests)
        #expect(hosted.fieldHeight() >= 36, "the field is not open before the switch")

        try await expectNothingMoves(after: 1, in: hosted, open: true)

        #expect(abs(hosted.scrolled(hosted.requests) - requestsScrolled) <= 0.5, "the switch moved Requests")
        #expect(await hosted.scrollDown(hosted.requests), "Requests' scroll does not collapse the field")
    }

    /// A collapsed field stays collapsed: onto a page at its top (its first
    /// row under the bar) and back onto the scrolled page (in its place).
    @Test func aCollapsedFieldStaysCollapsed() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(await hosted.scrollDown(hosted.chats), "the field stayed open over a scrolled list")
        let chatsScrolled = hosted.scrolled(hosted.chats)

        try await expectNothingMoves(after: 1, in: hosted, open: false)
        let row = try #require(hosted.firstRowTop(of: hosted.requests), "no first row on Requests")
        #expect(abs(row - hosted.barBottom()) <= 0.5, "Requests does not start under the bar: \(row)")

        try await expectNothingMoves(after: 0, in: hosted, open: false)
        #expect(abs(hosted.scrolled(hosted.chats) - chatsScrolled) <= 0.5, "the switches moved Chats")
    }

    /// An open field over a scrolled page, then another tab and back: it
    /// comes back open, Requests in its place, and Requests' next scroll
    /// still collapses it.
    @Test func anOpenFieldOverAScrolledPageComesBackOpen() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        hosted.tap(1)
        await hosted.layOut()
        hosted.tap(0)
        await hosted.layOut()
        hosted.scrollAway(hosted.requests)
        hosted.tap(1)
        await hosted.layOut()
        let requestsScrolled = hosted.scrolled(hosted.requests)
        let tabs = try #require(hosted.window.rootViewController as? UITabBarController)

        tabs.selectedIndex = 1
        _ = await settle(looks: 400) { hosted.screen.viewIfLoaded?.window == nil }
        await hosted.layOut()
        tabs.selectedIndex = 0
        hosted.window.layoutIfNeeded()
        await hosted.layOut()

        #expect(hosted.fieldHeight() >= 36, "the field came back collapsed: \(hosted.fieldHeight())")
        #expect(abs(hosted.scrolled(hosted.requests) - requestsScrolled) <= 0.5, "the return moved Requests")
        #expect(await hosted.scrollDown(hosted.requests), "Requests' scroll does not collapse the field")
    }

    /// A page change that travels (a swipe, a route) keeps an open field
    /// open over a scrolled page, all the way.
    @Test func aTravellingPageChangeKeepsTheField() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        hosted.tap(1)
        await hosted.layOut()
        hosted.tap(0)
        await hosted.layOut()
        hosted.scrollAway(hosted.requests)

        hosted.screen.setCategory(.requests, animated: true)
        var lowest = hosted.fieldHeight()
        _ = await settle(looks: 120) {
            hosted.window.layoutIfNeeded()
            lowest = min(lowest, hosted.fieldHeight())
            return false
        }
        #expect(hosted.screen.debugActiveIndex == 1)
        #expect(lowest >= 36, "the field collapsed during the page change: \(lowest)")
        #expect(await hosted.scrollDown(hosted.requests), "Requests' scroll does not collapse the field")
    }
}
