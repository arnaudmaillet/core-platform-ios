import CoreNavigation
import DebugDashboard
import Testing
import UIKit
@testable import DebugTools

/// The swipe overlay (#2843): the screen it speaks for, and its words.
@Suite(.serialized)
struct SwipeOverlayTests {
    private final class Declaring: UIViewController, SwipeDeclaring {
        func swipeTable(at origin: CGPoint) -> SwipeTable {
            SwipeTable([.downward: .action(.refresh), .leftward: .block(reason: "select mode")])
        }
    }

    private func window(_ root: UIViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = root
        window.isHidden = false
        window.layoutIfNeeded()
        return window
    }

    private func cell(_ slot: SwipeSlot, _ text: SwipeOverlayText) -> String? {
        SwipeOverlayText.order.firstIndex(of: slot).map { text.cells[$0] }
    }

    @Test func itSpeaksForTheTopOfTheSelectedTab() {
        let stack = UINavigationController(rootViewController: UIViewController())
        let tabs = UITabBarController()
        tabs.viewControllers = [stack]
        let window = window(tabs)
        defer { window.isHidden = true }
        let root = SwipeOverlayText(screen: .shown(from: tabs), last: nil)
        #expect(root.title.hasSuffix("tabRoot · no table yet"))
        #expect(cell(.fromLeadingEdge, root) == "|→ –")

        stack.pushViewController(Declaring(), animated: false)
        let pushed = SwipeOverlayText(screen: .shown(from: tabs), last: nil)
        #expect(pushed.title == "Declaring · pushed")
        #expect(cell(.fromLeadingEdge, pushed) == "|→ back (rule)", "F1: the table is not read there")
        #expect(cell(.downward, pushed) == "↓ refresh")
        #expect(cell(.leftward, pushed) == "← ✕ select mode")
        #expect(cell(.rightward, pushed) == "→ –")
        #expect(pushed.last == "last drag: none yet")
    }

    /// The grid shows every slot, once.
    @Test func theGridHasEverySlot() {
        #expect(SwipeOverlayText.order.count == SwipeSlot.allCases.count)
        #expect(Set(SwipeOverlayText.order) == Set(SwipeSlot.allCases))
    }

    /// Nothing is kept until the overlay is on, the last drag's winner while
    /// it is, and nothing again once it is off.
    @Test func theLastDragIsKeptOnlyWhileItIsOn() {
        SwipeOverlay.registerTool()
        let tool = DebugTools.tool("swipe-overlay")
        #expect(tool?.isOn() == false, "off by default")
        let pushed = SwipeContext(place: .pushed, back: .available(.native))
        func drag() -> Bool { NativePopGate.edgePopBegins(screen: SwipeTable(), context: pushed) }
        #expect(drag())
        #expect(SwipeTrace.lastDrag == nil)

        tool?.set(true)
        #expect(tool?.isOn() == true)
        #expect(drag())
        let text = SwipeOverlayText(screen: .shown(from: UIViewController()), last: SwipeTrace.lastDrag)
        #expect(text.last == "last |→ back · fixedRule · edge pop")
        // The full-surface pop, asked about the same drag, does not rename it.
        #expect(NativePopGate.contentPopBegins(screen: SwipeTable(), context: pushed) { true })
        #expect(SwipeTrace.lastDrag?.slot == .fromLeadingEdge)

        tool?.set(false)
        #expect(tool?.isOn() == false && SwipeTrace.lastDrag == nil)
    }
}
