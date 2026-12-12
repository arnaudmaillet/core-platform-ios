import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Chat

/// Swiping between the main tabs (#2821) on the swipe contract (#2842):
/// Messages' root is left past either end of its pager — the shell says
/// which tab stands there — and not while searching.
@MainActor
struct InboxTabSwitchExitsTests {
    private final class Surface: UIViewController, InboxSurface {
        let category: MessagesCategory
        var chrome = InboxSurfaceChrome()
        var onChromeChange: ((InboxSurfaceChrome) -> Void)?
        func surfaceDidBecomeActive() {}
        init(_ category: MessagesCategory) {
            self.category = category
            super.init(nibName: nil, bundle: nil)
        }
        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
    }

    /// The ends the shell may take past a pager's end, with a tab on both
    /// sides: what `tabSwitchExits` listed before #2842.
    private static func exits(_ table: SwipeTable) -> Set<PagerEnd> {
        let context = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous, .next]))
        return Set([PagerEnd.leading, .trailing].filter { end in
            SwipeResolver.resolve(end.slot(fromEdge: false), content: .none, screen: table, context: context).winner
                == .action(.switchTab(end.tabStep))
        })
    }

    @Test func messagesLeavesByBothEndsOfItsPager() {
        let inbox = MessagesInboxViewController(surfaces: [Surface(.all), Surface(.requests), Surface(.suggestions)])
        inbox.loadViewIfNeeded()
        #expect(Self.exits(inbox.swipeTable(at: .zero)) == [.leading, .trailing], "as before #2842")
        #expect(TabSwitchRoots.participates(inbox))
        #expect(inbox.swipeTable(at: .zero).violations(at: .tabRoot).isEmpty)
    }

    @Test func searchingHoldsBothWays() {
        let searching = MessagesInboxViewController.swipeTable(searching: true)
        #expect(Self.exits(searching).isEmpty, "the results cover the pager")
        #expect(searching[.leftward] == .block(reason: "search covers the pager"))
        #expect(searching[.downward] == .passThrough, "no refresh under the results")
        #expect(MessagesInboxViewController.swipeTable(searching: false) == SwipeTable([.downward: .action(.refresh)]))
    }

    /// A page with its own list and pull to refresh, as the inbox's are.
    private final class RefreshingSurface: UIViewController, InboxSurface {
        let category: MessagesCategory
        var chrome = InboxSurfaceChrome()
        var onChromeChange: ((InboxSurfaceChrome) -> Void)?
        let control = AppRefreshControl()
        var refreshes = 0
        func surfaceDidBecomeActive() {}
        init(_ category: MessagesCategory) {
            self.category = category
            super.init(nibName: nil, bundle: nil)
        }
        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }
        override func viewDidLoad() {
            super.viewDidLoad()
            let list = UITableView(frame: view.bounds)
            control.onRefresh = { [weak self] in self?.refreshes += 1 }
            list.refreshControl = control
            view.addSubview(list)
        }
    }

    /// VoiceOver's "Refresh" (#2842, the owner's decision 8): the shown
    /// page's own pull, without the pull.
    @Test func voiceOversRefreshRefreshesTheShownPage() throws {
        let chats = RefreshingSurface(.all)
        let requests = RefreshingSurface(.requests)
        let inbox = MessagesInboxViewController(surfaces: [chats, requests])
        inbox.loadViewIfNeeded()
        chats.loadViewIfNeeded()
        let refresh = try #require(inbox.view.accessibilityCustomActions?.first { $0.name == "Refresh" })
        #expect(refresh.actionHandler?(refresh) == true)
        #expect(chats.refreshes == 1)
        #expect(requests.refreshes == 0, "only the page on show")
        // One at a time is the control's own (`RefreshOnRequestTests`): off a
        // window, UIKit never enters its refreshing state.
    }
}
