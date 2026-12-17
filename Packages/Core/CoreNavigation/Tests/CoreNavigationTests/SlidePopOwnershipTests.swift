@testable import CoreNavigation
@testable import Transitions
import Testing
import UIKit

/// The slide's pop belongs to the slide (#2988): since the text window and its
/// card-shaped close are gone, `InteractiveSlideDismissal` only ever serves a
/// screen pushed WITHOUT a hero — Reduce Motion's native push, a profile, a
/// timeline — and a screen that opened natively closes natively, whatever page
/// it is showing by then. Nothing here is forwarded to a flight.
@MainActor
struct SlidePopOwnershipTests {
    /// A pager's page, the kind settable per test.
    private final class StubFeed: UIViewController, ZoomTransitionDestination {
        var drawsWords = false

        var zoomPageDrawsWords: Bool { drawsWords }
        var isReadyForInteractiveDismissal: Bool { true }
        func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
        func zoomFlightChrome() -> UIView? { nil }
        func setZoomContentHidden(_ hidden: Bool) {}
        func zoomTransitionDidEnd() {}
        func setContentScrollEnabled(_ enabled: Bool) {}
    }

    /// The delegate this driver displaced: records what it was asked.
    private final class SavedDelegate: NSObject, UINavigationControllerDelegate {
        let animator = AnimatorStub()
        private(set) var animatorAsks = 0
        private(set) var didShows = 0

        func navigationController(
            _ navigationController: UINavigationController,
            animationControllerFor operation: UINavigationController.Operation,
            from fromVC: UIViewController,
            to toVC: UIViewController
        ) -> (any UIViewControllerAnimatedTransitioning)? {
            animatorAsks += 1
            return animator
        }

        func navigationController(
            _ navigationController: UINavigationController,
            didShow viewController: UIViewController,
            animated: Bool
        ) {
            didShows += 1
        }
    }

    final class AnimatorStub: NSObject, UIViewControllerAnimatedTransitioning {
        func transitionDuration(using transitionContext: (any UIViewControllerContextTransitioning)?) -> TimeInterval {
            0
        }
        func animateTransition(using transitionContext: any UIViewControllerContextTransitioning) {}
    }

    private struct Rig {
        let driver: InteractiveSlideDismissal
        let nav: UINavigationController
        let feed: StubFeed
        let saved: SavedDelegate
    }

    private func rig(words: Bool) -> Rig {
        let root = UIViewController()
        let feed = StubFeed()
        feed.drawsWords = words
        let nav = UINavigationController(rootViewController: root)
        let saved = SavedDelegate()
        nav.delegate = saved
        nav.viewControllers = [root, feed]
        let driver = InteractiveSlideDismissal()
        driver.attach(to: feed, axes: [.horizontal, .vertical])
        driver.install(on: nav)
        return Rig(driver: driver, nav: nav, feed: feed, saved: saved)
    }

    private func popAnimator(_ rig: Rig) -> (any UIViewControllerAnimatedTransitioning)? {
        rig.driver.navigationController(
            rig.nav, animationControllerFor: .pop, from: rig.feed, to: rig.nav.viewControllers[0]
        )
    }

    /// Words or a picture, the chevron's pop is the slide's own — never
    /// offered to the delegate it displaced, never a window.
    @Test(arguments: [true, false])
    func aNativelyPushedPageClosesWithTheSlide(words: Bool) {
        let rig = rig(words: words)

        let animator = popAnimator(rig)

        #expect(animator is TimelineSlidePopAnimator, "a native push's pop was not the slide")
        #expect(rig.saved.animatorAsks == 0, "a native push's pop was offered to a flight")
    }

    /// The displaced delegate still hears what showed: a notification, not a
    /// choice.
    @Test func theDisplacedDelegateStillHearsWhatShowed() {
        let rig = rig(words: true)

        rig.driver.navigationController(rig.nav, didShow: rig.feed, animated: true)

        #expect(rig.saved.didShows == 1)
    }

    /// An animator this driver built is never driven by anyone else.
    @Test func nobodyElseDrivesOurOwnAnimator() {
        let rig = rig(words: false)
        let animator = popAnimator(rig)

        let interaction = animator.flatMap {
            rig.driver.navigationController(rig.nav, interactionControllerFor: $0)
        }

        #expect(interaction == nil)
    }

    /// A new presentation forgets what the last one armed.
    @Test func aNewPresentationForgetsThePullAndTheFallbackAxis() {
        let rig = rig(words: true)
        rig.driver.closesByPull = true
        rig.driver.fallbackSlideAxis = .horizontal

        rig.driver.resetForNewPresentation()

        #expect(!rig.driver.closesByPull)
        #expect(rig.driver.fallbackSlideAxis == nil)
    }
}
