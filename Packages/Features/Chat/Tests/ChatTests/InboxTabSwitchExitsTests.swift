import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Chat

/// Swiping between the main tabs (#2821): Messages' root is left past either
/// end of its pager — the shell says which tab stands there.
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

    @Test func messagesLeavesByBothEndsOfItsPager() {
        let inbox = MessagesInboxViewController(surfaces: [Surface(.all), Surface(.requests), Surface(.suggestions)])
        inbox.loadViewIfNeeded()
        #expect(inbox.tabSwitchExits == [.leading, .trailing])
        #expect((inbox as Any) is any TabSwitchParticipant)
    }
}
