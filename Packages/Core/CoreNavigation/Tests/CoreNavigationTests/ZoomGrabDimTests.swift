import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The dim behind a held grab (`ZoomGrabDim`): a page of words shows its
/// landing from the first point the card leaves, never black around the page;
/// a media page keeps the eased dim of #2362.
@MainActor
struct ZoomGrabDimTests {
    private typealias Grab = ZoomDismissInteractionController

    /// The scripted short grab (`debugScriptedGrab`'s first): a fifth of the
    /// span, released short.
    private let shortGrab: CGFloat = 0.22

    @Test func aPageOfWordsLiftsTheDimWithTheTravel() {
        let dim = ZoomGrabDim(liftsOnTravel: true)
        for step in 0...20 {
            let progress = CGFloat(step) / 20
            let alpha = dim.alpha(forShrink: Grab.grabEase(at: progress))
            #expect(abs(alpha - (1 - progress)) < 1e-9, "\(alpha) at \(progress)")
        }
        #expect(dim.alpha(forShrink: Grab.grabEase(at: shortGrab)) < 0.8)
    }

    @Test func aMediaPageKeepsTheEasedDim() {
        let dim = ZoomGrabDim(liftsOnTravel: false)
        for step in 0...20 {
            let shrink = Grab.grabEase(at: CGFloat(step) / 20)
            #expect(abs(dim.alpha(forShrink: shrink) - (1 - shrink)) < 1e-9)
        }
    }

    /// The cancel spring presents a dim linear in the shrink; a re-grab takes
    /// it as it is and owes the gap back to the curve.
    @Test func aCatchTakesTheDimTheSpringPresented() {
        var dim = ZoomGrabDim(liftsOnTravel: true)
        let shrink = Grab.grabEase(at: 0.11)
        dim.caught(presenting: 0.9, atShrink: shrink)
        #expect(abs(dim.alpha(forShrink: shrink, owed: 1) - 0.9) < 1e-9, "the dim stepped at the catch")
        #expect(abs(dim.alpha(forShrink: shrink, owed: 0) - 0.89) < 1e-9)

        var media = ZoomGrabDim(liftsOnTravel: false)
        media.caught(presenting: 0.9, atShrink: shrink)
        #expect(media.catchOffset == 0, "a media page's dim already rides the spring's curve")
    }

    /// The grab itself, staged: what shows around the page on a short grab.
    @Test(arguments: [true, false])
    func aShortGrabShowsTheLandingAroundAPageOfWords(drawsWords: Bool) async throws {
        let rig = DimRig(drawsWords: drawsWords)
        defer { rig.takeDown() }
        rig.driver.beginGrab()
        rig.driver.updateDrag(
            translation: CGPoint(x: shortGrab * rig.container.bounds.width, y: 0), in: rig.page.view
        )
        let dim = try #require(rig.dimView)
        let eased = 1 - Grab.grabEase(at: shortGrab)
        if drawsWords {
            #expect(dim.alpha < 0.8, "a page of words stood on black: dim \(dim.alpha)")
        } else {
            #expect(abs(dim.alpha - eased) < 1e-3, "a media page's dim changed: \(dim.alpha)")
        }
        rig.driver.releaseGrab(translation: .zero, velocity: .zero, ended: true, in: rig.page.view)
        for _ in 0..<1_000 where rig.context.completed == nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(rig.context.completed == false, "the short grab did not spring back")
    }
}

@MainActor
private final class DimRig {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    let container: UIView
    let page: DimPage
    let presenter = UIViewController()
    /// Held here: the driver holds its source weakly.
    let source = DimSource()
    let driver = ZoomDismissInteractionController()
    let context: DimTransitionContext

    init(drawsWords: Bool) {
        page = DimPage(drawsWords: drawsWords)
        container = UIView(frame: window.bounds)
        window.addSubview(container)
        window.isHidden = false
        presenter.view.frame = window.bounds
        page.view.frame = window.bounds
        container.addSubview(page.view)
        container.layoutIfNeeded()
        let staged = DimTransitionContext(container: container, from: page, to: presenter)
        context = staged
        driver.attach(to: page.view, source: source, destination: page) { [driver] in
            driver.startInteractiveTransition(staged)
        }
    }

    /// The flight's dim: black, the whole container, under the page.
    var dimView: UIView? {
        container.subviews.first { $0.backgroundColor == .black && $0.frame == container.bounds }
    }

    func takeDown() {
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
    }
}

@MainActor
private final class DimSource: NSObject, ZoomTransitionSource {
    var zoomLandingAcceptsHero: Bool { true }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect {
        CGRect(x: 20, y: 300, width: 120, height: 160)
    }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { DimCard() }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class DimCard: UIView, ZoomFlightCard {
    var zoomRestingCornerRadius: CGFloat { 10 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
}

private final class DimPage: UIViewController, ZoomTransitionDestination {
    let zoomPageDrawsWords: Bool
    init(drawsWords: Bool) {
        zoomPageDrawsWords = drawsWords
        super.init(nibName: nil, bundle: nil)
    }
    @available(*, unavailable) required init?(coder: NSCoder) { nil }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    func setZoomDismissState(_ state: ZoomDismissState) {}
}

/// Just enough of UIKit's transition context to stage the grab.
private final class DimTransitionContext: NSObject, UIViewControllerContextTransitioning {
    let containerView: UIView
    private let from: UIViewController
    private let to: UIViewController
    private(set) var completed: Bool?

    init(container: UIView, from: UIViewController, to: UIViewController) {
        containerView = container
        self.from = from
        self.to = to
    }

    var isAnimated: Bool { true }
    var isInteractive: Bool { true }
    var transitionWasCancelled: Bool { false }
    var presentationStyle: UIModalPresentationStyle { .none }
    func updateInteractiveTransition(_ percentComplete: CGFloat) {}
    func finishInteractiveTransition() {}
    func cancelInteractiveTransition() {}
    func pauseInteractiveTransition() {}
    func completeTransition(_ didComplete: Bool) { completed = didComplete }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? {
        key == .from ? from : to
    }
    func view(forKey key: UITransitionContextViewKey) -> UIView? {
        key == .from ? from.view : to.view
    }
    var targetTransform: CGAffineTransform { .identity }
    func initialFrame(for vc: UIViewController) -> CGRect { containerView.bounds }
    func finalFrame(for vc: UIViewController) -> CGRect { containerView.bounds }
}
