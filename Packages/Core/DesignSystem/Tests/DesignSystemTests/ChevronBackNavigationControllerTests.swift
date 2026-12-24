import Testing
import UIKit
@testable import DesignSystem

/// Back buttons are the chevron alone (#727): never the previous title, never
/// "Back".
@MainActor
struct ChevronBackNavigationControllerTests {
    @Test func everyScreenTheStackHoldsLendsAChevronOnlyBackButton() {
        let root = UIViewController()
        let stack = ChevronBackNavigationController(rootViewController: root)
        #expect(root.navigationItem.backButtonDisplayMode == .minimal)

        let pushed = UIViewController()
        pushed.navigationItem.backButtonTitle = "Back"
        stack.pushViewController(pushed, animated: false)
        #expect(pushed.navigationItem.backButtonDisplayMode == .minimal, "a pushed screen would label the next one's back button")

        let replaced = [UIViewController(), UIViewController()]
        stack.setViewControllers(replaced, animated: false)
        #expect(replaced.allSatisfy { $0.navigationItem.backButtonDisplayMode == .minimal })

        let assigned = [UIViewController(), UIViewController()]
        stack.viewControllers = assigned
        #expect(assigned.allSatisfy { $0.navigationItem.backButtonDisplayMode == .minimal })
    }

    @Test func anEmptyStackMarksWhatItIsGiven() {
        let stack = ChevronBackNavigationController()
        let first = UIViewController()
        stack.viewControllers = [first]
        let second = UIViewController()
        stack.pushViewController(second, animated: false)
        #expect(first.navigationItem.backButtonDisplayMode == .minimal)
        #expect(second.navigationItem.backButtonDisplayMode == .minimal)
    }

    /// The ink a screen lends is the stack's own answer (#3129): UIKit does
    /// not ask the screen on top while the bar shows.
    @Test func aLentStatusBarInkIsTheStacksOwnAnswer() {
        let stack = ChevronBackNavigationController(rootViewController: UIViewController())
        let own = stack.preferredStatusBarStyle
        stack.lentStatusBarStyle = .lightContent
        #expect(stack.preferredStatusBarStyle == .lightContent)
        #expect(stack.childForStatusBarStyle == nil)
        stack.lentStatusBarStyle = nil
        #expect(stack.preferredStatusBarStyle == own)
    }

    /// UIKit picks the ink, from the look lent (#3154): the answer is a
    /// controller of that look with no ink of its own, and an ink said
    /// outright still comes first.
    @Test(arguments: [UIUserInterfaceStyle.dark, .light])
    func aStartingLookAnswersForTheStatusBar(look: UIUserInterfaceStyle) throws {
        let stack = ChevronBackNavigationController(rootViewController: UIViewController())
        stack.overrideUserInterfaceStyle = look == .dark ? .light : .dark
        stack.lentStatusBarStyle = .lightContent
        stack.statusBarStartingLook = look
        #expect(stack.childForStatusBarStyle == nil, "the ink said outright gave way")

        stack.lentStatusBarStyle = nil
        let answerer = try #require(stack.childForStatusBarStyle)
        #expect(answerer.traitCollection.userInterfaceStyle == look)
        #expect(answerer.preferredStatusBarStyle == .default, "it says an ink of its own")

        stack.statusBarStartingLook = nil
        #expect(stack.childForStatusBarStyle !== answerer)
        #expect(answerer.view.superview == nil, "its view was left in the stack")
    }

    /// ⚠️ THE STATUS BAR'S INK AND NOTHING ELSE (#3154): not a screen of the
    /// stack, not asked for anything else, never met by a finger or by
    /// VoiceOver.
    @Test func aStartingLookAnswersForNothingElse() throws {
        let root = UIViewController()
        let stack = ChevronBackNavigationController(rootViewController: root)
        let hidden = stack.childForStatusBarHidden
        let home = stack.childForHomeIndicatorAutoHidden
        let edges = stack.childForScreenEdgesDeferringSystemGestures
        let pointer = stack.childViewControllerForPointerLock
        let orientations = stack.supportedInterfaceOrientations
        stack.statusBarStartingLook = .dark
        let answerer = try #require(stack.childForStatusBarStyle)

        #expect(stack.childForStatusBarHidden === hidden)
        #expect(stack.childForHomeIndicatorAutoHidden === home)
        #expect(stack.childForScreenEdgesDeferringSystemGestures === edges)
        #expect(stack.childViewControllerForPointerLock === pointer)
        #expect(stack.supportedInterfaceOrientations == orientations)
        #expect(stack.viewControllers == [root])
        #expect(stack.children == [root])
        #expect(answerer.parent == nil)

        #expect(answerer.view.isHidden)
        #expect(answerer.view.frame == .zero)
        #expect(!answerer.view.isUserInteractionEnabled)
        #expect(answerer.view.accessibilityElementsHidden)
        #expect(!answerer.view.isAccessibilityElement)
    }
}
