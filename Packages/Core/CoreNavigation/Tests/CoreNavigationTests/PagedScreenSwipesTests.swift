import DesignSystem
import Testing
import Transitions
import UIKit
@testable import CoreNavigation

/// A pushed screen's side of the contract (#2843): what its table and its
/// claims do to UIKit's full-surface pop, the pages of a screen with tabs, and
/// the stack's back policy a sheet adopts.
@MainActor
struct PagedScreenSwipesTests {
    private final class Declaring: UIViewController, SwipeDeclaring, SwipeContentClaiming {
        var table = SwipeTable()
        /// The one slot its content keeps, past `x`.
        var claimed: (slot: SwipeSlot, fromX: CGFloat)?
        func swipeTable(at origin: CGPoint) -> SwipeTable { table }
        func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
            guard let claimed else { return false }
            return slot == claimed.slot && point.x > claimed.fromX
        }
    }

    private static let pushed = SwipeContext(place: .pushed, back: .available(.native))

    private func pops(_ screen: UIViewController, from x: CGFloat = 200) -> Bool {
        NativePopGate.contentPopBegins(on: screen, at: CGPoint(x: x, y: 300), context: Self.pushed)
    }

    @Test func aScreenThatSaysNothingGoesBack() {
        #expect(pops(UIViewController()))
        #expect(pops(Declaring()), "an empty table passes through")
    }

    @Test func aLaterTabPagesAndTheFirstGoesBack() {
        let screen = Declaring()
        let titles = ["Posts", "Media", "Tagged"]
        screen.table[.rightward] = .previousTab(before: 0, titles: titles)
        #expect(pops(screen))
        for index in 1..<3 {
            screen.table[.rightward] = .previousTab(before: index, titles: titles)
            #expect(!pops(screen), "tab \(index)")
            #expect(NativePopGate.edgePopBegins(screen: screen.table, context: Self.pushed), "F1: the edge is back")
            #expect(screen.table.violations(at: .pushed).isEmpty)
        }
        #expect(SwipeAnswer.previousTab(before: 2, titles: titles)
            == .action(SwipeAction(.page(.previous), equivalent: .control("Media"))), "its button is the way without it")
        #expect(SwipeAnswer.previousTab(before: 4, titles: titles) != .passThrough, "titles still on their way: it pages")
    }

    /// Only a claim on → holds the pop: a leftward one is the content's own.
    @Test func onlyARightwardClaimHoldsThePop() {
        let screen = Declaring()
        screen.claimed = (.rightward, 28)
        #expect(!pops(screen, from: 29))
        #expect(pops(screen, from: 28), "the strip it gives up")
        screen.claimed = (.leftward, 0)
        #expect(pops(screen))
    }

    // MARK: - The stack's recognisers

    private func stack(_ screens: [UIViewController]) -> UINavigationController {
        let stack = UINavigationController()
        stack.setViewControllers(screens, animated: false)
        stack.loadViewIfNeeded()
        return stack
    }

    /// Each pan of the stack goes back to what it was, not to `true`, and a
    /// screen under another touches none.
    @Test func aStripsTouchPausesTheStacksPans() throws {
        let under = UIViewController(), top = UIViewController()
        let stack = stack([under, top])
        let pans = (stack.view.gestureRecognizers ?? []).filter { $0 is UIPanGestureRecognizer }
        try #require(!pans.isEmpty)
        pans[0].isEnabled = false
        let before = pans.map(\.isEnabled)

        let covered = StackSwipePause()
        covered.begin(for: under)
        #expect(pans.map(\.isEnabled) == before, "a covered screen reached for the stack's pans")

        let pause = StackSwipePause()
        pause.set(isTouching: true, on: top)
        #expect(pans.allSatisfy { !$0.isEnabled })
        pause.begin(for: top)
        pause.set(isTouching: false, on: top)
        #expect(pans.map(\.isEnabled) == before)
        pause.end()
        #expect(pans.map(\.isEnabled) == before, "an end with nothing paused")
    }

    /// A sheet's stack: both pops ask the enabler, and adopting twice changes
    /// nothing.
    @Test func aSheetsStackAdoptsTheBackPolicy() throws {
        let stack = stack([UIViewController()])
        stack.adoptBackPolicy(rootPlace: .presented)
        let edge = try #require(stack.interactivePopGestureRecognizer)
        let policy = try #require(edge.delegate as? NativePopGestureEnabler)
        #expect(!policy.gestureRecognizerShouldBegin(edge), "nothing behind the root")
        stack.adoptBackPolicy(rootPlace: .presented)
        #expect(edge.delegate === policy)
        let pushed = Declaring()
        stack.pushViewController(pushed, animated: false)
        #expect(policy.gestureRecognizerShouldBegin(edge), "back, on a pushed screen")
        #expect(stack.interactiveContentPopGestureRecognizer?.delegate is ContentPopDelegateProxy)
    }
}
