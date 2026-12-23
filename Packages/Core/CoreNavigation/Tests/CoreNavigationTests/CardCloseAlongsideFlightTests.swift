@testable import CoreNavigation
@testable import Transitions
import Testing
import UIKit

/// The shared arming of the slide close beside a hero flight, for the pages
/// that flight cannot carry (`.card`).
///
/// Three hosts wrote this by hand — For You's grid, the place page's tiles —
/// and the third, a profile, never got it: a text page reached by paging from
/// a media post then had no drag and a chevron that cut. One implementation
/// now, and these pin its rules, because each rule is a defect that shipped
/// once already (see `DismissalDriverArbitrationTests`).
@MainActor
struct CardCloseAlongsideFlightTests {
    private final class StubFeed: UIViewController, ZoomTransitionDestination {
        var kind: ZoomDismissalKind = .hero

        var zoomDismissalKind: ZoomDismissalKind { kind }
        var isReadyForInteractiveDismissal: Bool { true }
        func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
        func zoomFlightChrome() -> UIView? { nil }
        func setZoomContentHidden(_ hidden: Bool) {}
        func zoomTransitionDidEnd() {}
        func setContentScrollEnabled(_ enabled: Bool) {}
    }

    private func armed(kind: ZoomDismissalKind) -> (InteractiveSlideDismissal, StubFeed) {
        let feed = StubFeed()
        feed.kind = kind
        let driver = InteractiveSlideDismissal()
        driver.armAsCardCloseAlongsideFlight(on: feed)
        return (driver, feed)
    }

    /// Arbitrated against the hero grab — otherwise both drivers claim a media
    /// page's drag, or (with the gate the other way round) neither claims a
    /// text page's — and on both axes, with a drag of its own.
    @Test func itArbitratesWithTheHeroGrabOnBothAxes() {
        let (driver, feed) = armed(kind: .card)
        #expect(driver.arbitratesWithHeroGrab)
        #expect(driver.debugArmedAxes == [.horizontal, .vertical])
        let pans = feed.view.gestureRecognizers?.filter { $0 is UIPanGestureRecognizer } ?? []
        #expect(pans.count == 1, "the close attached no drag of its own")
    }

    /// ⚠️ THE PLAIN PUSH'S CLOSE (#3019): a text page reached by paging closes
    /// as a text page pushed natively does — its vertical closes are pulls,
    /// released into the pop, never a window shrinking into the source.
    @Test func itClosesAsThePlainPushDoes() {
        let (driver, feed) = armed(kind: .card)
        #expect(driver.closesByPull)
        withExtendedLifetime(feed) {}
    }

    /// Nothing from the last opening survives into this one: arming clears a
    /// landing opinion left by the previous presentation.
    @Test func armingForgetsThePreviousPresentation() {
        let feed = StubFeed()
        let driver = InteractiveSlideDismissal()
        driver.heroLandingAcceptsHero = { false }
        driver.armAsCardCloseAlongsideFlight(on: feed)
        #expect(driver.heroLandingAcceptsHero == nil)
        #expect(driver.closesByPull)
    }

    /// ⚠️ THE FLIGHT'S PUSH SURVIVES THE CLOSE BEING INSTALLED FIRST. The
    /// close is installed right after the push, and a stack presented a moment
    /// earlier (the sound sheet's over-sheet host) asks for the push's
    /// animator only on its next turn — by then the slot is the close's. It
    /// answered nil and the tile opened with UIKit's slide. The push of OUR
    /// feed goes to the delegate it displaced; anything else stays native.
    @Test func theFeedsPushGoesToTheDisplacedFlight() {
        final class Flight: NSObject, UINavigationControllerDelegate, UIViewControllerAnimatedTransitioning {
            func transitionDuration(using context: (any UIViewControllerContextTransitioning)?) -> TimeInterval { 0 }
            func animateTransition(using context: any UIViewControllerContextTransitioning) {}
            func navigationController(
                _ navigationController: UINavigationController,
                animationControllerFor operation: UINavigationController.Operation,
                from fromVC: UIViewController, to toVC: UIViewController
            ) -> (any UIViewControllerAnimatedTransitioning)? { self }
        }
        let (driver, feed) = armed(kind: .hero)
        let host = UIViewController()
        let nav = UINavigationController(rootViewController: host)
        let flight = Flight()
        nav.delegate = flight
        driver.install(on: nav)
        #expect(nav.leasedDelegate === driver, "precondition: the close holds the slot")
        let pushed = driver.navigationController(nav, animationControllerFor: .push, from: host, to: feed)
        #expect(pushed === flight, "the feed's push fell to UIKit's slide")
        let other = driver.navigationController(nav, animationControllerFor: .push, from: host, to: UIViewController())
        #expect(other == nil, "a push of another screen was taken from UIKit")
        withExtendedLifetime(flight) {}
    }
}
