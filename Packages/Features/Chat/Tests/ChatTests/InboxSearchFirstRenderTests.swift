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
        let tabs: InboxTabsHost
        let screen: MessagesInboxViewController
        let navigation: UINavigationController
        let list: UITableView

        func fieldHeight() -> CGFloat {
            guard let field = screen.navigationItem.searchController?.searchBar else { return 0 }
            return field.convert(field.bounds, to: window).height
        }

        /// The field's magnifier, as it is drawn or not.
        var showsMagnifier: Bool {
            guard let magnifier = screen.navigationItem.searchController?.searchBar.searchTextField.leftView
            else { return false }
            return !magnifier.isHidden && magnifier.alpha > 0.99
        }

        func layOut() async {
            _ = await settle(looks: 20) { false }
            window.layoutIfNeeded()
        }

        /// The other tab, then back to the inbox's.
        func visitTheOtherTab() async {
            tabs.visit(1)
            await layOut()
            tabs.visit(0)
            window.layoutIfNeeded()
            await layOut()
        }

        /// The other tab, then the finger's own swipe back towards the
        /// inbox, through the shell's transition; `underTheFinger` runs
        /// halfway.
        func swipeInFromTheOtherTab(lands: Bool, underTheFinger: () -> Void) async throws {
            tabs.visit(1)
            await layOut()
            var finished = false
            let transition = TabSwitchTransition(
                host: tabs.view, tabBar: tabs.tabBar, current: tabs.selectedRoot.view, neighbour: navigation,
                reducesMotion: { true }, commit: { tabs.selectedIndex = 0 }, finish: { finished = true }
            )
            try #require(transition.beginEndPull(.leading), "the swipe did not start")
            transition.updateEndPull(.leading, distance: tabs.view.bounds.width * 0.7)
            await layOut()
            #expect(screen.view.window != nil, "the inbox is not on the swipe's stage")
            underTheFinger()
            if !lands { transition.updateEndPull(.leading, distance: 20) }
            transition.endEndPull(.leading, velocity: 0)
            #expect(await settle(looks: 400) { finished })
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
        let tabs = InboxTabsHost([navigation, UINavigationController(rootViewController: UIViewController())])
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

    /// ⚠️ BACK FROM A CONVERSATION, THE FIELD KEEPS ITS RESTING LOOK (#3204, the
    /// owner's device, 2026-12-28). UIKit draws a field that collapses on scroll
    /// in grey and one that never does in glass: held open for the return, it
    /// came back in glass and turned grey once landed. A pop leaves the bar in
    /// the window, so the field stays open with no hold, another tab visited
    /// in between or not.
    @Test(arguments: [false, true])
    func aPopNeverHoldsTheFieldOpen(afterATabVisit: Bool) async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(await settle(looks: 200) { hosted.screen.navigationItem.hidesSearchBarWhenScrolling })
        let offset = hosted.list.contentOffset.y
        hosted.navigation.pushViewController(UIViewController(), animated: true)
        #expect(await settle(looks: 400) { hosted.screen.viewIfLoaded?.window == nil }, "the page never covered the inbox")
        if afterATabVisit { await hosted.visitTheOtherTab() }

        // Every write, however short: the hold can last a single turn.
        var holds = 0
        let watch = hosted.screen.navigationItem.observe(\.hidesSearchBarWhenScrolling, options: [.new]) { _, change in
            MainActor.assumeIsolated { if change.newValue == false { holds += 1 } }
        }
        defer { watch.invalidate() }
        hosted.navigation.popViewController(animated: true)
        #expect(await settle(looks: 400) { hosted.navigation.transitionCoordinator == nil && hosted.screen.view.window != nil })
        #expect(holds == 0, "the field was held open on the way back, in glass")
        await hosted.layOut()
        #expect(hosted.fieldHeight() >= 36, "the field came back collapsed: \(hosted.fieldHeight())")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the return moved the list")
    }

    /// A pop with no animation has no transition to be told by, so it is held
    /// as a tab's return is, and let go in the same turn of the main queue
    /// that lays the bar out: open, unmoved, collapsing on scroll again.
    @Test func aPopWithNoAnimationLetsTheFieldGoAtOnce() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(await settle(looks: 200) { hosted.screen.navigationItem.hidesSearchBarWhenScrolling })
        let offset = hosted.list.contentOffset.y
        hosted.navigation.pushViewController(UIViewController(), animated: false)
        #expect(await settle(looks: 400) { hosted.screen.viewIfLoaded?.window == nil }, "the page never covered the inbox")

        hosted.navigation.popViewController(animated: false)
        hosted.window.layoutIfNeeded()
        // The turn the release waits for, and no more.
        await withCheckedContinuation { turn in DispatchQueue.main.async { turn.resume() } }
        #expect(hosted.screen.navigationItem.hidesSearchBarWhenScrolling, "still held, in glass, a turn later")
        await hosted.layOut()
        #expect(hosted.fieldHeight() >= 36, "the field came back collapsed: \(hosted.fieldHeight())")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the return moved the list")
    }

    /// ⚠️ THE FINGER'S SWIPE BETWEEN TABS IS NOT A POP (#3204). It lends the
    /// inbox's stack to its stage, already in the window, before the inbox
    /// hears it appears: the bar is laid out again all the same, so an open
    /// field needs its hold, on a swipe that lands and on one given up.
    @Test(arguments: [true, false])
    func aSwipeFromTheNextTabBringsTheFieldBackOpen(lands: Bool) async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(await settle(looks: 200) { hosted.screen.navigationItem.hidesSearchBarWhenScrolling })
        let offset = hosted.list.contentOffset.y

        try await hosted.swipeInFromTheOtherTab(lands: lands) {
            #expect(hosted.fieldHeight() >= 36, "the field is collapsed under the finger: \(hosted.fieldHeight())")
            #expect(hosted.screen.navigationItem.hidesSearchBarWhenScrolling, "held under the finger, in glass")
            #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the swipe moved the list")
        }
        #expect(hosted.tabs.selectedIndex == (lands ? 0 : 1))
        if !lands {
            hosted.tabs.visit(0)
            await hosted.layOut()
        }

        #expect(hosted.fieldHeight() >= 36, "the field came back collapsed: \(hosted.fieldHeight())")
        #expect(abs(hosted.list.contentOffset.y - offset) <= 0.5, "the return moved the list")
        #expect(await settle(looks: 200) { hosted.screen.navigationItem.hidesSearchBarWhenScrolling },
                "the field stays held open, in glass")
    }

    // MARK: - The magnifier on a push (#3220)

    /// It leaves in the turn the push starts, and is back before the pop is
    /// drawn, whichever way the inbox returns.
    @Test(arguments: [true, false])
    func theMagnifierLeavesWithThePushAndIsBackForThePop(animatedPop: Bool) async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        #expect(hosted.showsMagnifier, "at rest")
        hosted.navigation.pushViewController(UIViewController(), animated: true)
        #expect(await settle(looks: 100) { !hosted.showsMagnifier }, "the magnifier stays behind the text")
        #expect(await settle(looks: 400) { hosted.screen.viewIfLoaded?.window == nil }, "the inbox was never covered")

        hosted.navigation.popViewController(animated: animatedPop)
        hosted.window.layoutIfNeeded()
        #expect(hosted.showsMagnifier, "the pop starts with no magnifier")
        #expect(await settle(looks: 400) {
            hosted.navigation.transitionCoordinator == nil && hosted.screen.view.window != nil
        })
        await hosted.layOut()
        #expect(hosted.showsMagnifier, "it went once the pop had landed")
    }

    /// A swipe back given up, then one that lands: the magnifier is there
    /// under the finger both times.
    @Test func aSwipeBackGivenUpKeepsTheMagnifierForTheNextReturn() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        let finger = BackSwipe()
        hosted.navigation.delegate = finger
        hosted.navigation.pushViewController(UIViewController(), animated: true)
        #expect(await settle(looks: 400) { hosted.navigation.transitionCoordinator == nil && !hosted.showsMagnifier })

        for lands in [false, true] {
            finger.drives = UIPercentDrivenInteractiveTransition()
            hosted.navigation.popViewController(animated: true)
            finger.drives?.update(0.4)
            await hosted.layOut()
            #expect(hosted.showsMagnifier, "no magnifier under the finger (lands: \(lands))")
            if lands { finger.drives?.finish() } else { finger.drives?.cancel() }
            #expect(await settle(looks: 400) { hosted.navigation.transitionCoordinator == nil })
            #expect((hosted.navigation.topViewController === hosted.screen) == lands)
        }
        await hosted.layOut()
        #expect(hosted.showsMagnifier)
    }

    /// Another tab, and the search itself, are no push.
    @Test func aTabSwitchAndTheSearchKeepTheMagnifier() async throws {
        let hosted = await host()
        defer { hosted.window.isHidden = true }
        hosted.tabs.visit(1)
        #expect(hosted.showsMagnifier, "hidden on the way to another tab")
        await hosted.layOut()
        #expect(hosted.showsMagnifier)
        hosted.tabs.visit(0)
        await hosted.layOut()
        hosted.screen.navigationItem.searchController?.isActive = true
        await hosted.layOut()
        #expect(hosted.showsMagnifier, "hidden by the search")
        hosted.screen.navigationItem.searchController?.isActive = false
        await hosted.layOut()
        #expect(hosted.showsMagnifier)
    }

    /// A swipe back as the finger drives it: a slide, held where it is told.
    private final class BackSwipe: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
        var drives: UIPercentDrivenInteractiveTransition?

        func navigationController(
            _ navigationController: UINavigationController,
            animationControllerFor operation: UINavigationController.Operation,
            from fromVC: UIViewController, to toVC: UIViewController
        ) -> (any UIViewControllerAnimatedTransitioning)? {
            operation == .pop ? self : nil
        }

        func navigationController(
            _ navigationController: UINavigationController,
            interactionControllerFor animationController: any UIViewControllerAnimatedTransitioning
        ) -> (any UIViewControllerInteractiveTransitioning)? { drives }

        func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0.2 }

        func animateTransition(using context: any UIViewControllerContextTransitioning) {
            guard let from = context.view(forKey: .from), let to = context.view(forKey: .to) else { return }
            context.containerView.insertSubview(to, belowSubview: from)
            UIView.animate(withDuration: 0.2, delay: 0, options: .curveLinear) {
                from.frame.origin.x = context.containerView.bounds.width
            } completion: { _ in
                context.completeTransition(!context.transitionWasCancelled)
            }
        }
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
