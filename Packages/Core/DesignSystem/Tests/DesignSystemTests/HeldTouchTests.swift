import Testing
import UIKit
@testable import DesignSystem

/// `takeHeldTouch(for:)` (#3215): one recogniser keeps the touch under way,
/// every other that may hold it lets go and is ready for the next.
@MainActor
struct HeldTouchTests {
    /// Counts the times it was turned off: UIKit then drops its touch.
    private final class Drag: UIPanGestureRecognizer {
        var letGo = 0
        override var isEnabled: Bool { didSet { if !isEnabled { letGo += 1 } } }
    }

    private func drag(on view: UIView) -> Drag {
        let drag = Drag()
        view.addGestureRecognizer(drag)
        return drag
    }

    @Test func everyViewThatHoldsTheTouchLetsItGoButTheHolder() {
        let window = UIWindow(), page = UIView(), scroller = UIView(), button = UIView(), beside = UIView()
        window.addSubview(page)
        page.addSubview(scroller)
        page.addSubview(beside)
        scroller.addSubview(button)
        let holder = drag(on: button), others = [button, scroller, page].map(drag(on:))
        let elsewhere = drag(on: beside), system = drag(on: window)
        button.takeHeldTouch(for: holder)
        #expect(others.map(\.letGo) == [1, 1, 1] && others.allSatisfy(\.isEnabled))
        #expect(holder.letGo == 0 && elsewhere.letGo == 0 && system.letGo == 0)
    }

    /// A screen that turned one off for itself finds it as it left it.
    @Test func oneThatWasOffStaysOff() {
        let page = UIView(), button = UIView()
        page.addSubview(button)
        let holder = drag(on: button), off = drag(on: page)
        off.isEnabled = false
        button.takeHeldTouch(for: holder)
        #expect(!off.isEnabled && off.letGo == 1)
    }

    /// The holder may sit on a view inside the one that asks.
    @Test func itStartsAtTheHoldersOwnView() {
        let page = UIView(), row = UIView(), button = UIView()
        page.addSubview(row)
        row.addSubview(button)
        let holder = drag(on: button), press = drag(on: button), pull = drag(on: page)
        row.takeHeldTouch(for: holder)
        #expect(press.letGo == 1 && pull.letGo == 1)
    }
}
