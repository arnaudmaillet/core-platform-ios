import CoreNavigation
import DesignSystem
import Testing
import UIKit
@testable import Settings

/// A guest's Settings joins the swipe between the tabs (#2842, the owner
/// 2026-12-11, design doc 0018 Q5): it declares its swipes, so the shell
/// counts it as a neighbour, and its table leaves both sides to the shell.
@MainActor
struct SettingsTabSwitchTests {
    private func settings() -> SettingsViewController {
        SettingsViewController(switching: nil, switcher: nil, makeDestination: { _ in nil }, onLogout: {}, onSignIn: {})
    }

    @Test func aGuestsSettingsTakesPartInTheTabSwipe() {
        let guest = settings()
        let stack = UINavigationController(rootViewController: guest)
        guest.loadViewIfNeeded()
        #expect(TabSwitchRoots.participates(guest), "the map's right edge reaches it")
        let table = guest.swipeTable(at: .zero)
        let context = SwipeContext(place: .tabRoot, tabSwitch: .available(neighbours: [.previous]))
        #expect(SwipeResolver.resolve(.rightward, content: .none, screen: table, context: context).winner
            == .action(.switchTab(.previous)), "→ anywhere goes back to the map")
        #expect(SwipeResolver.resolve(.leftward, content: .none, screen: table, context: context).winner
            == .rubberBand, "nothing after it: nothing moves (Q4)")
        _ = stack
    }

    /// Pushed by a member's gear, its leading side is the stack's back.
    @Test func aMembersPushedSettingsLeavesItsEdgeToBack() {
        let member = settings()
        let stack = UINavigationController(rootViewController: UIViewController())
        stack.pushViewController(member, animated: false)
        member.loadViewIfNeeded()
        let table = member.swipeTable(at: .zero)
        #expect(table.violations(at: .pushed).isEmpty)
        let pushed = SwipeContext(place: .pushed, back: .available(.native))
        #expect(SwipeResolver.resolve(.fromLeadingEdge, content: .none, screen: table, context: pushed).winner
            == .action(.back))
        #expect(SwipeResolver.resolve(.rightward, content: .none, screen: table, context: pushed).winner
            == .action(.back), "the full-surface pop, as before")
    }
}
