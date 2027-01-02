import CoreNavigation
import Testing
import UIKit
@testable import Transitions

/// A full-screen page pulled down from its top (#3279): who takes the drag,
/// what closes, what asks, and that the rest is UIKit's.
///
/// ⚠️ NOTHING IS PRESENTED: a window with no scene never ends a presentation
/// (80 s of waiting, then nothing). The motion itself is filmed in the app.
@MainActor
struct PagePullDismissalTests {
    final class Page: UIViewController, PagePullClosing {
        var pagePull: PagePull = .closes
        let list = UIScrollView()
        func askBeforeClosing() {}

        override func viewDidLoad() {
            super.viewDidLoad()
            list.contentInsetAdjustmentBehavior = .never
            list.frame = CGRect(x: 0, y: 200, width: 402, height: 400)
            list.contentSize = CGSize(width: 402, height: 2_000)
            view.addSubview(list)
        }
    }

    @MainActor
    private struct Rig {
        let page = Page()
        let stack: UINavigationController
        let pull: PagePullDismissal

        init() {
            stack = UINavigationController(rootViewController: page)
            pull = PagePullDismissal.install(on: stack)
            pull.isStill = { true }
            stack.view.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
            stack.view.layoutIfNeeded()
        }

        func end(_ answer: PagePull, _ travel: CGFloat, velocity: CGFloat = 0) -> PagePullDismissal.End {
            page.pagePull = answer
            pull.begin()
            return PagePullDismissal.end(
                of: answer, share: pull.progress(at: travel), travel: travel, velocity: velocity
            )
        }
    }

    // MARK: - Who takes the drag

    @Test func thePageTakesItAboveTheListAndOnAListAtItsTop() {
        let rig = Rig()
        #expect(rig.pull.mayBegin(at: CGPoint(x: 200, y: 150)))
        #expect(rig.pull.mayBegin(at: CGPoint(x: 200, y: 400)))
        rig.page.list.contentOffset.y = 300
        #expect(!rig.pull.mayBegin(at: CGPoint(x: 200, y: 400)), "the list scrolls first")
        #expect(rig.pull.mayBegin(at: CGPoint(x: 200, y: 150)))
    }

    @Test func notWhileCreatingNorOverAPushedStep() {
        let rig = Rig()
        rig.page.pagePull = .stays
        #expect(!rig.pull.mayBegin(at: CGPoint(x: 200, y: 150)))
        rig.page.pagePull = .closes
        rig.stack.setViewControllers([rig.page, UIViewController()], animated: false)
        #expect(!rig.pull.mayBegin(at: CGPoint(x: 200, y: 150)), "the chevron's")
    }

    /// The camera says nothing: its stack never moves.
    @Test func aPageThatSaysNothingKeepsItsDrags() {
        let stack = UINavigationController(rootViewController: UIViewController())
        let pull = PagePullDismissal.install(on: stack)
        #expect(!pull.mayBegin(at: CGPoint(x: 200, y: 150)))
    }

    /// The list stretching and the page moving are one or the other.
    @Test func theScrollWaitsForThePagesAnswer() {
        let stack = UINavigationController(rootViewController: Page())
        let pull = PagePullDismissal.install(on: stack)
        let list = UIScrollView()
        #expect(pull.gestureRecognizer(UIPanGestureRecognizer(), shouldBeRequiredToFailBy: list.panGestureRecognizer))
        #expect(!pull.gestureRecognizer(UIPanGestureRecognizer(), shouldBeRequiredToFailBy: UITapGestureRecognizer()))
    }

    /// Only a stack that is up, with nothing over it.
    @Test func notBeforeItIsUp() {
        let stack = UINavigationController(rootViewController: Page())
        #expect(!PagePullDismissal.install(on: stack).mayBegin(at: CGPoint(x: 200, y: 150)))
    }

    // MARK: - The release

    @Test func pastAThirdOrOnAFlickItCloses() {
        let rig = Rig()
        #expect(rig.end(.closes, 300) == .closes)
        #expect(rig.end(.closes, 60, velocity: 1_200) == .closes)
        #expect(rig.end(.closes, 120) == .comesBack)
        #expect(rig.end(.stays, 800, velocity: 3_000) == .comesBack)
    }

    /// However far, however fast: it comes back, then asks. Not for a finger
    /// that slipped, nor one that came back up.
    @Test func withSomethingToLoseItAsks() {
        let rig = Rig()
        #expect(rig.end(.asks, 700, velocity: 3_000) == .asks)
        #expect(rig.end(.asks, 61) == .asks)
        #expect(rig.end(.asks, 20, velocity: 1_200) == .asks)
        #expect(rig.end(.asks, 59, velocity: 300) == .comesBack)
        #expect(rig.end(.asks, 0) == .comesBack)
    }

    @Test func itResistsWhenItAsks() {
        let rig = Rig()
        rig.page.pagePull = .closes
        rig.pull.begin()
        #expect(abs(rig.pull.progress(at: 437) - 0.5) < 0.01, "as far as the finger")
        rig.page.pagePull = .asks
        rig.pull.begin()
        #expect(rig.pull.progress(at: 700) < PagePullDismissal.resistedTravel / 874)
    }

    // MARK: - The rest is UIKit's

    @Test func itsOpeningAndItsCrossKeepUIKitsMotion() {
        let stack = UINavigationController(rootViewController: Page())
        let pull = PagePullDismissal.install(on: stack)
        #expect(stack.transitioningDelegate === pull)
        #expect(pull.animationController(forDismissed: stack) == nil)
    }
}
