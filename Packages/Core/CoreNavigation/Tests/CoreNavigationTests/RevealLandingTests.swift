import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The text window's landing on its bubble (#2653): the travel arrives on the
/// bubble's own shape, and the bounce after it is a uniform scale.
///
/// ⚠️ ON THE TRANSITION'S POSES, IN A WINDOW. Each close is the real driver —
/// `RevealPopAnimator` for the tap-back, `RevealDismissInteractionController`
/// for the released grab — staged through a fake transition context, its
/// landing animator paused and scrubbed through its progress. What is read is
/// the window as DRAWN: the mask's presented frame seen through the host's
/// presented transform (`RevealLanding.drawn`), and that transform's scale on
/// each axis.
@Suite(.serialized, .timeLimit(.minutes(10)))
@MainActor
struct RevealLandingTests {
    /// The map's rounded text bubble, about the size #2646 measured.
    private static let bubble = CGRect(x: 56, y: 520, width: 291, height: 74)

    private struct Drawn {
        let progress: CGFloat
        let rect: CGRect
        let scaleX: CGFloat
        let scaleY: CGFloat
        /// The stand-in mounted beside the host, drawn, when there is one.
        let beside: CGRect?
    }

    // MARK: - The tap-back

    /// The acceptance criterion on the tap-back: from the arrival on, the
    /// drawn width / height is the bubble's own, ± 0.02 — and the travel
    /// before it never passes the bubble on either axis.
    @Test func aTapBackLandsInTheBubblesShape() throws {
        let samples = try tapBack()
        try expectLandsInShape(samples)
    }

    /// The dip is `ZoomLandingBounce.dip`, the zoom hero's one constant, on
    /// both axes, and the window is back on the bubble at the end.
    @Test func aTapBackDipsByTheSharedConstantAndComesBack() throws {
        #expect(RevealLanding.bounce().depth == ZoomLandingBounce.dip)
        let samples = try tapBack()
        let deepest = try #require(samples.min { $0.scaleX < $1.scaleX })
        #expect(abs(deepest.scaleX - (1 - ZoomLandingBounce.dip)) < 0.005, "deepest \(deepest.scaleX)")
        #expect(abs(deepest.rect.width / Self.bubble.width - deepest.rect.height / Self.bubble.height) < 0.001)
        let last = try #require(samples.last)
        #expect(abs(last.scaleX - 1) < 0.0001 && rect(last.rect, equals: Self.bubble))
    }

    /// A stand-in mounted beside the host (a map pin wearing its badge) wears
    /// the window's scale around the same centre: drawn, it IS the window.
    @Test func aStandInBesideTheHostDipsWithTheWindow() throws {
        let samples = try tapBack(standIn: OverhangingStandIn())
        try expectLandsInShape(samples)
        for sample in samples where sample.progress >= ZoomLandingBounce.arrival {
            let beside = try #require(sample.beside)
            #expect(rect(beside, equals: sample.rect), "stand-in \(beside) against window \(sample.rect)")
        }
    }

    // MARK: - The released grab

    /// The same criterion on a grab let go past the threshold: the release
    /// lands on the landing animator, not on the spring.
    @Test func aReleasedGrabLandsInTheBubblesShape() async throws {
        let samples = try await releasedGrab(velocity: .zero)
        try expectLandsInShape(samples)
        let deepest = try #require(samples.map(\.scaleX).min())
        #expect(abs(deepest - (1 - ZoomLandingBounce.dip)) < 0.005, "a gentle release lands like a tap")
    }

    /// The hand-off waits for the bounce: the bubble is shown again only once
    /// the window, as drawn, is back on it — run on the clock, not scrubbed.
    @Test func aReleasedGrabHandsOverOnlyOnceTheDipIsBack() async throws {
        var scaleAtHandOff: CGFloat?
        let rig = LandingRig(bubble: Self.bubble, standIn: nil) { host in
            scaleAtHandOff = RevealLanding.scale(of: (host.layer.presentation() ?? host.layer).affineTransform()).x
        }
        defer { rig.takeDown() }
        let context = rig.closingContext()
        let grab = RevealDismissInteractionController(geometry: rig.geometry, axis: .horizontal)
        grab.startInteractiveTransition(context)
        grab.update(translation: CGPoint(x: 300, y: 0), in: rig.container)
        grab.release(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: rig.container)
        for _ in 0..<1_000 where context.completed == nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(context.completed == true)
        let scale = try #require(scaleAtHandOff, "the bubble was never shown again")
        #expect(scale > 0.999, "handed over at \(scale) of the bubble's size")
    }

    /// A fling dips deeper than a tap, and still uniformly.
    @Test func aFlungGrabDipsDeeperStillUniformly() async throws {
        let tapped = try await releasedGrab(velocity: .zero)
        let flung = try await releasedGrab(velocity: CGPoint(x: 2_400, y: 0))
        let tapLow = try #require(tapped.map(\.scaleX).min())
        let flingLow = try #require(flung.map(\.scaleX).min())
        #expect(flingLow < tapLow - 0.02, "fling \(flingLow) against tap \(tapLow)")
        #expect(flingLow >= 1 - ZoomLandingBounce.deepestDip - 0.005)
        try expectLandsInShape(flung)
    }

    /// Reduce Motion: no bounce at all, on either close, and both still arrive
    /// on the bubble at the arrival and rest there.
    @Test func reduceMotionLandsWithoutABounce() async throws {
        let tapped = try tapBack(reducesMotion: true)
        let flung = try await releasedGrab(velocity: CGPoint(x: 2_400, y: 0), reducesMotion: true)
        for sample in tapped + flung {
            #expect(abs(sample.scaleX - 1) < 0.0001 && abs(sample.scaleY - 1) < 0.0001)
            if sample.progress >= ZoomLandingBounce.arrival {
                #expect(rect(sample.rect, equals: Self.bubble), "\(sample.rect) at \(sample.progress)")
            }
        }
    }

    // MARK: - The clock

    /// The close keeps its timing: on the reveal's curve the travel arrives
    /// when the old spring (damping 0.78, from rest, over 0.55 s) first
    /// touched the bubble, never passes it, and follows the old rise on the way.
    @Test func theTravelArrivesWhenTheOldSpringTouchedDown() {
        let duration = CGFloat(RevealStage.springDuration)
        func oldSpring(_ time: CGFloat) -> CGFloat {
            let damping = RevealStage.springDamping, pulsation = Self.oldPulsation
            let damped = pulsation * (1 - damping * damping).squareRoot()
            let sine = -damping * pulsation / damped
            return 1 + exp(-damping * pulsation * time) * (-cos(damped * time) + sine * sin(damped * time))
        }
        let contact = (1...550).map { CGFloat($0) / 1000 }.first { oldSpring($0) >= 1 } ?? 0
        #expect(abs(contact - Self.measuredContact) < 0.005, "the old spring touched at \(contact) s")
        let atContact = ZoomLandingBounce.progress(atTime: contact / duration, curve: RevealLanding.curve)
        #expect(abs(atContact - ZoomLandingBounce.arrival) < 0.01, "arrives at progress \(atContact)")
        var previous: CGFloat = 0
        for step in 1...200 {
            let time = CGFloat(step) / 200
            let progress = ZoomLandingBounce.progress(atTime: time, curve: RevealLanding.curve)
            #expect(progress >= previous - 1e-9 && progress <= 1 + 1e-9, "the curve went back or past 1 at \(time)")
            previous = progress
            let seconds = time * duration
            guard seconds < contact else { continue }
            let travel = ZoomLandingBounce.none.travel(atProgress: progress)
            #expect(abs(travel - oldSpring(seconds)) < 0.03,
                    "travel \(travel) against \(oldSpring(seconds)) at \(seconds)s")
        }
    }

    /// The old spring's pulsation, fitted so its first contact lands where the
    /// sampler measured it (`dev/reveal-landing-2653/fit.txt`).
    private static let oldPulsation: CGFloat = 16.5
    private static let measuredContact: CGFloat = 0.239

    // MARK: - Checks

    private func expectLandsInShape(_ samples: [Drawn]) throws {
        let ratio = Self.bubble.width / Self.bubble.height
        var arrived = 0
        for sample in samples {
            #expect(abs(sample.scaleX - sample.scaleY) < 0.0001, "a non-uniform scale at \(sample.progress)")
            if sample.progress >= ZoomLandingBounce.arrival {
                arrived += 1
                let relative = (sample.rect.width / sample.rect.height) / ratio
                #expect(abs(relative - 1) <= 0.02, "w/h \(relative) of the bubble's at \(sample.progress)")
            } else {
                #expect(sample.rect.width >= Self.bubble.width - 0.01
                        && sample.rect.height >= Self.bubble.height - 0.01,
                        "the travel passed the bubble at \(sample.progress): \(sample.rect.size)")
            }
        }
        #expect(arrived > 5, "no sample after the arrival")
        let atArrival = try #require(samples.first { $0.progress >= ZoomLandingBounce.arrival })
        #expect(abs(atArrival.rect.width / atArrival.scaleX - Self.bubble.width) < 0.01
                && abs(atArrival.rect.height / atArrival.scaleY - Self.bubble.height) < 0.01,
                "arrived at \(atArrival.rect.size) / \(atArrival.scaleX)")
    }

    private func rect(_ rect: CGRect, equals other: CGRect) -> Bool {
        abs(rect.minX - other.minX) < 0.05 && abs(rect.minY - other.minY) < 0.05
            && abs(rect.width - other.width) < 0.05 && abs(rect.height - other.height) < 0.05
    }

    // MARK: - Drivers

    /// ⚠️ `reducesMotion` is set on the shared policy only around the
    /// synchronous staging that reads it, so no other test can run inside it.
    private func withMotionPolicy<T>(reducesMotion: Bool, _ body: () throws -> T) rethrows -> T {
        let saved = HeroMotionPolicy.reducesMotion
        HeroMotionPolicy.reducesMotion = { reducesMotion }
        defer { HeroMotionPolicy.reducesMotion = saved }
        return try body()
    }

    private func tapBack(standIn: UIView? = nil, reducesMotion: Bool = false) throws -> [Drawn] {
        let rig = LandingRig(bubble: Self.bubble, standIn: standIn)
        defer { rig.takeDown() }
        let context = rig.closingContext()
        let staged = withMotionPolicy(reducesMotion: reducesMotion) {
            RevealPopAnimator(geometry: rig.geometry).interruptibleAnimator(using: context)
        }
        let close = try #require(staged as? UIViewPropertyAnimator)
        let samples = try scrub(close, rig: rig)
        close.stopAnimation(false)
        close.finishAnimation(at: .end)
        #expect(context.completed == true)
        return samples
    }

    private func releasedGrab(velocity: CGPoint, reducesMotion: Bool = false) async throws -> [Drawn] {
        let rig = LandingRig(bubble: Self.bubble, standIn: nil)
        defer { rig.takeDown() }
        let context = rig.closingContext()
        let grab = RevealDismissInteractionController(geometry: rig.geometry, axis: .horizontal)
        grab.startInteractiveTransition(context)
        grab.update(translation: CGPoint(x: 300, y: 0), in: rig.container)
        withMotionPolicy(reducesMotion: reducesMotion) {
            grab.release(translation: CGPoint(x: 300, y: 0), velocity: velocity, ended: true, in: rig.container)
        }
        let landing = try #require(grab.landingAnimator, "a committed release did not land on the landing animator")
        let samples = try scrub(landing, rig: rig)
        landing.stopAnimation(false)
        landing.finishAnimation(at: .end)
        for _ in 0..<1_000 where context.completed == nil {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        #expect(context.completed == true)
        return samples
    }

    /// One sample per progress step of a paused landing animator. The
    /// animators scrub linearly, so the fraction IS the landing's progress.
    private func scrub(_ animator: UIViewPropertyAnimator, rig: LandingRig, steps: Int = 200) throws -> [Drawn] {
        let host = try #require(rig.page.view.superview, "the page is not staged in a host")
        let mask = try #require(host.mask)
        animator.pauseAnimation()
        var samples: [Drawn] = []
        for step in 0...steps {
            let progress = CGFloat(step) / CGFloat(steps)
            animator.fractionComplete = progress
            CATransaction.flush()
            let presentedHost = try #require(host.layer.presentation())
            let presentedMask = try #require(mask.layer.presentation())
            let scale = RevealLanding.scale(of: presentedHost.affineTransform())
            let beside = rig.standIn.flatMap { standIn in
                standIn.superview === host ? nil : standIn.layer.presentation()?.frame
            }
            samples.append(Drawn(
                progress: progress,
                rect: RevealLanding.drawn(presentedMask.frame, through: presentedHost),
                scaleX: scale.x, scaleY: scale.y, beside: beside
            ))
        }
        return samples
    }
}

// MARK: - Stage

@MainActor
private final class LandingRig {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    let container: UIView
    let grid = UIViewController()
    let page: UIViewController
    let standIn: UIView?
    let geometry: RevealGeometry

    /// `onSourceShown` gets the page's host at the moment the close shows its
    /// source again: the hand-off.
    init(bubble: CGRect, standIn: UIView?, onSourceShown: ((UIView) -> Void)? = nil) {
        self.standIn = standIn
        let page = UIViewController()
        self.page = page
        geometry = RevealGeometry(
            sourceFrame: { _ in bubble },
            sourceCornerRadius: bubble.height / 2,
            makeDismissStandIn: { standIn },
            setSourceConcealed: { concealed in
                guard !concealed, let host = page.view.superview else { return }
                onSourceShown?(host)
            }
        )
        container = UIView(frame: window.bounds)
        window.addSubview(container)
        window.isHidden = false
        grid.view.frame = window.bounds
        page.view.frame = window.bounds
    }

    func closingContext() -> LandingTransitionContext {
        container.addSubview(page.view)
        container.layoutIfNeeded()
        return LandingTransitionContext(container: container, from: page, to: grid)
    }

    /// Taken down before the test returns: a window freed while still visible
    /// is laid out after it is gone.
    func takeDown() {
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
        window.layoutIfNeeded()
    }
}

/// A stand-in that draws outside its frame, so the stage mounts it beside the
/// host (`RevealStage.mountDismissStandIn`).
@MainActor
private final class OverhangingStandIn: UIView, RevealStandInShaping {
    func setCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
    func setContentOpacity(_ alpha: CGFloat) {}
    var revealStandInOverhangsWindow: Bool { true }
}

@MainActor
private final class LandingTransitionContext: NSObject, UIViewControllerContextTransitioning {
    let containerView: UIView
    private let from: UIViewController
    private let to: UIViewController
    private(set) var completed: Bool?
    private var cancelled = false

    init(container: UIView, from: UIViewController, to: UIViewController) {
        containerView = container
        self.from = from
        self.to = to
    }

    var isAnimated: Bool { true }
    var isInteractive: Bool { false }
    var transitionWasCancelled: Bool { cancelled }
    var presentationStyle: UIModalPresentationStyle { .none }
    func updateInteractiveTransition(_ percentComplete: CGFloat) {}
    func finishInteractiveTransition() {}
    func cancelInteractiveTransition() { cancelled = true }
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
