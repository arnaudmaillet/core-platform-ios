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
        #expect(MessagesInboxViewController.swipeTable(searching: false) == SwipeTable())
    }
}
