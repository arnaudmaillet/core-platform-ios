import CoreModels
import CoreNavigation
import CoreNetworking
import DesignSystem
import Foundation
import Testing
import TestSupport
import UIKit
@testable import Chat

/// **The stacked search field is open on the inbox's first render (#2604,
/// the owner 2026-11-29)**, under the bar with its placeholder, and the list
/// starts right under it. It still collapses as the list scrolls: only the
/// first render changed.
///
/// UIKit starts the field collapsed when it already tracks the list at the
/// bar's first layout. A stack laid out before it is on screen is the case
/// that shows it (`preloaded`), so the tests run both ways.
@MainActor
struct InboxSearchFirstRenderTests {
    /// A page with a list long enough to scroll, inset by the standard safe
    /// area like the real pages.
    private final class ListSurface: UIViewController, InboxSurface, UITableViewDataSource {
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

    /// The window's root. It leaves the inbox's appearance to the test, so
    /// the first render on screen comes between `viewWillAppear` and
    /// `viewDidAppear`, as in the app (a window shown with the stack as its
    /// root runs both before it lays out).
    private final class Shell: UIViewController {
        override var shouldAutomaticallyForwardAppearanceMethods: Bool { false }
    }

    /// The inbox as a tab root in its navigation stack, on screen at an
    /// iPhone 17 Pro Max's size.
    private struct Hosted {
        let window: UIWindow
        let screen: MessagesInboxViewController
        let navigation: UINavigationController
        let list: UITableView

        func searchField() throws -> CGRect {
            let field = try #require(screen.navigationItem.searchController?.searchBar)
            return field.convert(field.bounds, to: window)
        }

        func bar() -> CGRect {
            navigation.navigationBar.convert(navigation.navigationBar.bounds, to: window)
        }

        func firstRow() throws -> CGRect {
            let cell = try #require(list.cellForRow(at: IndexPath(row: 0, section: 0)), "no first row on show")
            return cell.convert(cell.bounds, to: window)
        }

        /// `viewWillAppear`, then the layout that renders.
        func beginAppearing() {
            navigation.beginAppearanceTransition(true, animated: false)
            window.layoutIfNeeded()
        }

        /// `viewDidAppear`.
        func finishAppearing() {
            navigation.endAppearanceTransition()
            window.layoutIfNeeded()
        }

        /// Away and back: a pushed conversation popped, another tab left.
        func disappearAndReturn() {
            navigation.beginAppearanceTransition(false, animated: false)
            navigation.endAppearanceTransition()
            beginAppearing()
            finishAppearing()
        }

        func hide() { window.isHidden = true }
    }

    /// On screen and rendered, between `viewWillAppear` and `viewDidAppear`.
    /// `preloaded`: the stack was
    /// laid out at the window's size BEFORE it went on screen, as a tab's
    /// can be, so its first layout came before any window.
    private func host(preloaded: Bool) -> Hosted {
        let repository = FirstRenderChatProvider()
        let viewModel = InboxSearchViewModel(
            catalog: InboxCatalog(repository: repository), viewer: repository,
            people: FirstRenderPeopleDirectory(), debounce: .zero
        )
        let surfaces = [ListSurface(.all), ListSurface(.requests), ListSurface(.suggestions)]
        let screen = MessagesInboxViewController(
            surfaces: surfaces, searchResults: InboxSearchResultsViewController(viewModel: viewModel)
        )
        let navigation = UINavigationController(rootViewController: screen)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        if preloaded {
            navigation.view.frame = window.bounds
            navigation.view.layoutIfNeeded()
        }
        let shell = Shell()
        window.rootViewController = shell
        window.isHidden = false
        shell.addChild(navigation)
        navigation.view.frame = shell.view.bounds
        shell.view.addSubview(navigation.view)
        navigation.didMove(toParent: shell)
        let hosted = Hosted(window: window, screen: screen, navigation: navigation, list: surfaces[0].table)
        hosted.beginAppearing()
        return hosted
    }

    /// Open at the first render: a full-height field below the bar's own
    /// row of items, inside the bar, with its placeholder, and the first row
    /// right under it, not under a field collapsed into the bar.
    @Test(arguments: [false, true])
    func theFieldIsOpenUnderTheBarAtTheFirstRender(preloaded: Bool) throws {
        let hosted = host(preloaded: preloaded)
        defer { hosted.hide() }

        let field = try hosted.searchField()
        let bar = hosted.bar()
        #expect(field.height >= 36, "the field rests collapsed: \(field)")
        #expect(field.minY >= bar.minY + 44 - 0.5, "the field is not under the bar's items: field \(field), bar \(bar)")
        #expect(field.maxY <= bar.maxY + 0.5, "the bar does not hold the field: field \(field), bar \(bar)")
        let row = try hosted.firstRow()
        #expect(abs(row.minY - bar.maxY) <= 0.5, "the list does not start under the field: row \(row), bar \(bar)")
        #expect(hosted.screen.searchPlaceholderShown == MessagesInboxViewController.searchPlaceholder)
    }

    /// No jump at `viewDidAppear`: the first row and the field stand where
    /// the first render put them once the inbox has appeared and settled,
    /// and the field collapses on scroll from then on.
    @Test(arguments: [false, true])
    func nothingMovesWhenTheInboxAppears(preloaded: Bool) async throws {
        let hosted = host(preloaded: preloaded)
        defer { hosted.hide() }
        let rowBefore = try hosted.firstRow()
        let fieldBefore = try hosted.searchField()

        hosted.finishAppearing()
        // The appearance's own async turns (the selector's settle) included.
        _ = await settle(looks: 20) { false }
        hosted.window.layoutIfNeeded()

        #expect(hosted.screen.navigationItem.hidesSearchBarWhenScrolling, "the field never got to collapse")
        let rowAfter = try hosted.firstRow()
        let fieldAfter = try hosted.searchField()
        #expect(abs(rowAfter.minY - rowBefore.minY) <= 0.5, "the first row jumped: \(rowBefore) → \(rowAfter)")
        #expect(abs(fieldAfter.minY - fieldBefore.minY) <= 0.5, "the field moved: \(fieldBefore) → \(fieldAfter)")
        #expect(abs(fieldAfter.height - fieldBefore.height) <= 0.5,
                "the field changed height: \(fieldBefore) → \(fieldAfter)")
        #expect(fieldAfter.height >= 36, "the field is collapsed once the inbox has appeared: \(fieldAfter)")
    }

    /// It still collapses as the list scrolls (the owner's default), and a
    /// return (from a conversation, to the tab) leaves the list and the
    /// field where they were.
    @Test(arguments: [false, true])
    func theFieldStillCollapsesAsTheListScrolls(preloaded: Bool) async throws {
        let hosted = host(preloaded: preloaded)
        defer { hosted.hide() }
        hosted.finishAppearing()

        hosted.list.setContentOffset(CGPoint(x: 0, y: hosted.list.contentOffset.y + 400), animated: false)
        let collapsed = await settle(looks: 200) {
            hosted.window.layoutIfNeeded()
            return ((try? hosted.searchField().height) ?? 0) < 1
        }
        #expect(collapsed, "the field stayed open over a scrolled list")

        let offset = hosted.list.contentOffset.y
        hosted.disappearAndReturn()
        #expect(try hosted.searchField().height < 1, "a return opened the field over a scrolled list")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "a return moved the list")
    }
}

// MARK: - A tab switch

/// **Another tab and back leaves the field as it was (#2604, the owner's
/// device, 2026-12-01).** A tab switch takes the inbox's stack out of the
/// window and puts it back, and UIKit lays the bar out again: with the
/// collapse on, it starts the field collapsed over a list at its top, as at
/// the first render. An open field comes back open, a collapsed one (the
/// list scrolled) stays collapsed, and the list does not move.
@MainActor @Suite(.serialized)
struct InboxSearchTabReturnTests {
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

    @MainActor
    private struct Tabs {
        let window: UIWindow
        let tabs: UITabBarController
        let screen: MessagesInboxViewController
        let navigation: UINavigationController
        let list: UITableView

        func fieldHeight() -> CGFloat {
            guard let field = screen.navigationItem.searchController?.searchBar else { return 0 }
            return field.convert(field.bounds, to: window).height
        }

        func layOut() async {
            _ = await settle(looks: 20) { false }
            window.layoutIfNeeded()
        }

        /// The other tab, then back to the inbox's.
        func visitTheOtherTab() async {
            tabs.selectedIndex = 1
            _ = await settle(looks: 400) { screen.viewIfLoaded?.window == nil }
            await layOut()
            tabs.selectedIndex = 0
            window.layoutIfNeeded()
            await layOut()
        }
    }

    private func host() async -> Tabs {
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
        let hosted = Tabs(window: window, tabs: tabs, screen: screen, navigation: navigation, list: surfaces[0].table)
        await hosted.layOut()
        return hosted
    }

    @Test func anOpenFieldComesBackOpen() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(hosted.fieldHeight() >= 36, "the field is not open before the switch")
        let offset = hosted.list.contentOffset.y

        await hosted.visitTheOtherTab()

        #expect(hosted.fieldHeight() >= 36, "the field came back collapsed: \(hosted.fieldHeight())")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the switch moved the list")
        #expect(hosted.screen.navigationItem.hidesSearchBarWhenScrolling, "the field no longer collapses")

        hosted.list.setContentOffset(CGPoint(x: 0, y: hosted.list.contentOffset.y + 400), animated: false)
        let collapsed = await settle(looks: 200) {
            hosted.window.layoutIfNeeded()
            return hosted.fieldHeight() < 1
        }
        #expect(collapsed, "after the switch, the field stays open over a scrolled list")
    }

    @Test func aCollapsedFieldStaysCollapsed() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        hosted.list.setContentOffset(CGPoint(x: 0, y: hosted.list.contentOffset.y + 400), animated: false)
        let collapsed = await settle(looks: 200) {
            hosted.window.layoutIfNeeded()
            return hosted.fieldHeight() < 1
        }
        #expect(collapsed, "the field stayed open over a scrolled list")
        let offset = hosted.list.contentOffset.y

        await hosted.visitTheOtherTab()

        #expect(hosted.fieldHeight() < 1, "the switch opened the field over a scrolled list")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the switch moved the list")
    }
}

// MARK: - Stubs

// An empty inbox and directory, shared with `InboxSearchPageSwitchTests`.

actor FirstRenderChatProvider: ChatProviding {
    func viewerProfileID() async throws -> ProfileID { ProfileID("me") }
    func loadConversations() async throws -> [Conversation] { [] }
    func loadInbox(_ folder: InboxFolder, after pageToken: String?) async throws -> InboxPage {
        InboxPage(conversations: [], nextPageToken: nil)
    }
    func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] { [] }
    func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {}
    func send(
        _ body: String, to conversationID: ConversationID, replyingTo replyToID: String?
    ) async throws -> ChatMessage {
        ChatMessage(id: "m", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
    }
    func directConversation(with profileID: ProfileID) async throws -> ConversationID {
        ConversationID("created-\(profileID.rawValue)")
    }
}

actor FirstRenderPeopleDirectory: PeopleDirectoryProviding {
    func searchPeople(matching query: String, limit: Int32) async throws -> [DirectoryPerson] { [] }
}
