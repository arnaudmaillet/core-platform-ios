import TestSupport
import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A re-grab reads a caught pose back into the drag's terms (#2362): the
/// position exactly, the shrink exactly at the catch and back on the curve at
/// both ends.
@MainActor
struct ZoomGrabCatchTests {
    private typealias Grab = ZoomDismissInteractionController
    private let width: CGFloat = 402

    /// What the drag would pose for a translation, along the horizontal axis —
    /// the same banding `applyDrag` applies.
    private func bandedOffset(_ translation: CGPoint) -> CGPoint {
        let along = translation.x >= 0
            ? ZoomTransitionGeometry.rubberBand(
                translation.x, limit: ZoomTransitionGeometry.forwardDragLimit(forSpan: width)
            )
            : ZoomTransitionGeometry.rubberBand(translation.x, limit: ZoomTransitionGeometry.backDragLimit)
        let across = ZoomTransitionGeometry.rubberBand(
            translation.y, limit: ZoomTransitionGeometry.crossDriftLimit
        )
        return CGPoint(x: along, y: across)
    }

    @Test func theBandRunsBackwards() {
        for value in stride(from: -50.0, through: 170.0, by: 10.0) {
            let limit: CGFloat = value < 0 ? 60 : 180
            let banded = ZoomTransitionGeometry.rubberBand(CGFloat(value), limit: limit)
            let back = ZoomTransitionGeometry.inverseRubberBand(banded, limit: limit)
            #expect(abs(back - CGFloat(value)) < 1e-6, "\(value) came back as \(back)")
        }
    }

    /// The caught position IS the position the drag poses at the catch's
    /// translation: no step under the finger.
    @Test func theCaughtPositionIsExact() {
        let offset = CGPoint(x: 48, y: -9)
        let caught = ZoomGrabCatch(offset: offset, scale: 0.97, axis: .horizontal, span: width)
        let posed = bandedOffset(caught.translation)
        #expect(abs(posed.x - offset.x) < 1e-6)
        #expect(abs(posed.y - offset.y) < 1e-6)
    }

    /// The caught size IS the size the drag poses at the catch, and the curve
    /// takes over toward both ends: whole at the page, the floor at the span.
    @Test func theCaughtShrinkIsExactAndRejoinsTheCurve() {
        let caught = ZoomGrabCatch(offset: CGPoint(x: 48, y: 0), scale: 0.97, axis: .horizontal, span: width)
        #expect(abs(Grab.grabScale(forEase: caught.ease(at: caught.progress)) - 0.97) < 1e-9)
        #expect(caught.ease(at: 0) == 0, "a re-grab pulled back to the page left the card shrunk")
        #expect(abs(caught.ease(at: 1) - 1) < 1e-9, "a re-grab missed the floor at the full span")
        // Continuous and monotonic on the way, both sides of the catch.
        var previous = caught.ease(at: 0)
        for step in 1...1000 {
            let value = caught.ease(at: CGFloat(step) / 1000)
            #expect(value >= previous - 1e-9, "the shrink went back at \(step)")
            #expect(value - previous < 0.01, "a step of \(value - previous) at \(step)")
            previous = value
        }
    }

    /// A cancel spring's overshoot, caught past the page: the card a hair
    /// larger than the page, and the drag forward takes it back to the curve.
    @Test func anOvershootCaughtPastThePageStaysContinuous() {
        let caught = ZoomGrabCatch(offset: CGPoint(x: -3, y: 0), scale: 1.01, axis: .horizontal, span: width)
        #expect(caught.progress == 0)
        #expect(abs(Grab.grabScale(forEase: caught.ease(at: 0)) - 1.01) < 1e-9)
        #expect(abs(caught.ease(at: 1) - 1) < 1e-9)
    }

    /// A grab from rest continues from nothing.
    @Test func aGrabFromRestIsTheCurve() {
        for step in 0...10 {
            let progress = CGFloat(step) / 10
            #expect(ZoomGrabCatch.none.ease(at: progress) == Grab.grabEase(at: progress))
        }
    }
}

/// The grab itself, staged on a fake transition (#2362): no zoom out at the
/// grab, and a grab during the cancel spring that catches the card where it
/// is, in the same transition.
@MainActor
struct DismissDragCatchTests {
    /// No detach dip: at the grab, and one runloop turn later (where the dip
    /// used to fire), the card is the page — its size, nothing animating it —
    /// and it stays that size until the finger travels.
    @Test func theGrabDoesNotZoomOut() async throws {
        try await hosting { rig in
            rig.driver.beginGrab()
            let card = try #require(rig.driver.debugFlightCard)
            let page = try #require(rig.driver.debugPageFrame)
            #expect(card.bounds.size == page.size)
            #expect(Self.springKeys(on: card.layer).isEmpty)

            try await Task.sleep(nanoseconds: 50_000_000)
            #expect(card.bounds.size == page.size, "the card shrank at the grab")
            #expect(Self.springKeys(on: card.layer).isEmpty, "something animates the card at the grab")

            rig.driver.updateDrag(translation: .zero, in: rig.feed.view)
            #expect(card.bounds.size == page.size, "a grab held still zoomed out")
            #expect(rig.feed.lastState?.progress == 0)

            rig.driver.releaseGrab(translation: .zero, velocity: .zero, ended: true, in: rig.feed.view)
            try await Self.settle { rig.context.completed != nil }
        }
    }

    /// A grab during the cancel spring catches the card where it is — the
    /// presented pose, scale and position — with the transition still open,
    /// and the drag carries on from there without a step.
    @Test func aGrabDuringTheCancelStartsFromThePresentedPose() async throws {
        try await hosting { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 120, y: 0), in: view)
            rig.driver.releaseGrab(translation: CGPoint(x: 120, y: 0), velocity: .zero, ended: true, in: view)

            // Released short: a cancel, NOT yet reported — the transition stays
            // interactive while the spring carries the card home.
            #expect(rig.driver.isCancelSettling)
            #expect(!rig.context.wasCancelled, "the cancel was reported at the release")
            #expect(rig.context.completed == nil)
            let shield = try #require(rig.driver.debugReleaseShield)
            let regrab = try #require(shield.gestureRecognizers?.first)
            #expect(rig.driver.gestureRecognizerShouldBegin(regrab), "the re-grab was refused during the cancel")

            let card = try #require(rig.driver.debugFlightCard)
            let page = try #require(rig.driver.debugPageFrame)
            let presentedCenter = CGPoint(x: page.midX + 30, y: page.midY + 4)
            let presentedSize = CGSize(width: page.width * 0.97, height: page.height * 0.97)
            rig.driver.catchSettlingCard(
                presentedCenter: presentedCenter, presentedSize: presentedSize,
                panTranslation: CGPoint(x: 12, y: 0)
            )

            #expect(rig.driver.isInteracting)
            #expect(!rig.driver.isCancelSettling)
            #expect(!rig.context.wasCancelled)
            #expect(rig.context.completed == nil)
            #expect(!rig.driver.gestureRecognizerShouldBegin(regrab), "a second re-grab while held")
            #expect(Self.near(card.center, presentedCenter), "caught at \(card.center)")
            #expect(abs(card.bounds.width - presentedSize.width) < 0.01, "caught at \(card.bounds.width)")
            #expect(Self.springKeys(on: card.layer).isEmpty, "the cancel spring still runs under the hand")
            // The destination was told the caught pose as a held state.
            #expect(rig.feed.lastState?.isSettling == false)

            // The re-grab pan has not moved since its `.began`: nothing moves.
            rig.driver.updateDrag(translation: CGPoint(x: 12, y: 0), in: view)
            #expect(Self.near(card.center, presentedCenter, tolerance: 0.01))
            #expect(abs(card.bounds.width - presentedSize.width) < 0.01)

            // It travels on: the card follows, and keeps shrinking gently.
            rig.driver.updateDrag(translation: CGPoint(x: 52, y: 0), in: view)
            #expect(card.center.x > presentedCenter.x)
            #expect(card.bounds.width < presentedSize.width)
            #expect(card.bounds.width > page.width * 0.9)

            // Released short again: this time the cancel lands and is reported.
            rig.driver.releaseGrab(translation: CGPoint(x: 12, y: 0), velocity: .zero, ended: true, in: view)
            try await Self.settle { rig.context.completed != nil }
            #expect(rig.context.wasCancelled)
            #expect(rig.context.completed == false)
            #expect(rig.driver.debugReleaseShield == nil)
        }
    }

    /// A commit's spring is untouchable: no re-grab.
    @Test func aCommitCannotBeCaught() async throws {
        try await hosting { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 300, y: 0), in: view)
            rig.driver.releaseGrab(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: view)
            #expect(!rig.driver.isCancelSettling)
            let regrab = try #require(rig.driver.debugReleaseShield?.gestureRecognizers?.first)
            #expect(!rig.driver.gestureRecognizerShouldBegin(regrab))
            try await Self.settle { rig.context.completed != nil }
            #expect(rig.context.completed == true)
        }
    }

    /// #3004: UIKit may stage a pop a pass after it was asked for, so a flick
    /// whose pan began and ended in one pass is released BEFORE its flight is
    /// staged. The release is held and flown once staged — not dropped, which
    /// left a staged grab no finger would ever release: the page frozen in the
    /// grab, every later grab refused.
    @Test func aReleaseBeforeTheStagingStillFlies() async throws {
        try await hosting(startsDeferred: true) { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.releaseGrab(
                translation: CGPoint(x: 24, y: 0), velocity: CGPoint(x: 2_500, y: 0), ended: true, in: view
            )
            #expect(rig.driver.isInteracting, "a release before the staging disarmed the grab")
            rig.startDeferredPop()
            // ⚠️ A RECORDED FACT, NOT THE RELEASE SHIELD. The shield stands only
            // for the landing, and a look resumes through the cooperative pool:
            // on a starved runner the main thread flew the whole landing and
            // lifted the shield before the first look (CI, #3010; reproduced
            // with the pool saturated: the first look at 8 s, the flight home).
            #expect(await TestSupport.settle { rig.context.finishes > 0 },
                    "the staged grab was never released: the page waits for a finger that has lifted")
            #expect(await TestSupport.settle { rig.context.completed != nil })
            #expect(rig.context.completed == true, "the flick did not fly home")
            #expect(rig.context.finishes == 1, "the commit was reported \(rig.context.finishes) times")
            #expect(!rig.context.wasCancelled)
            #expect(rig.driver.debugReleaseShield == nil, "the release's shield outlived its landing")
            #expect(!rig.driver.isInteracting, "the driver stayed armed: every later grab refused")
        }
    }

    /// The landing can end before the main queue turns once: a run loop inside
    /// another main-queue block ticks the screen but not the queue, as a
    /// starved runner did (CI, 2026-12-26). The commit is reported all the
    /// same, before the end — UIKit is never told of an end it was not told
    /// was coming.
    @Test func aLandingThatBeatsTheMainQueueStillReportsTheCommit() async throws {
        try await hosting { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 300, y: 0), in: view)
            var queueTurned = false
            DispatchQueue.main.async { queueTurned = true }
            rig.driver.releaseGrab(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: view)
            Self.runLoopWithoutTheQueue { rig.context.completed != nil }
            #expect(!queueTurned, "the main queue turned: the race is not staged")
            #expect(rig.context.completed == true)
            #expect(rig.context.finishesAtCompletion == 1, "the end came before the commit's report")
            #expect(await TestSupport.settle { queueTurned })
            #expect(rig.context.finishes == 1, "the commit was reported \(rig.context.finishes) times")
        }
    }

    /// #3006: a released grab onto a source that asks for the bounce dips
    /// under the source's size and hands over (the source shown again) only
    /// once the card is back at EXACTLY that size — never on the way up,
    /// where #2934 saw "the face jump bigger".
    @Test func aBouncingLandingHandsOverAtExactlyTheSourcesSize() async throws {
        try await hosting(landing: .bounces) { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 300, y: 0), in: view)
            let card = try #require(rig.driver.debugFlightCard)
            var handedOverAt: (CGFloat, CGFloat)?
            rig.source.onShown = { handedOverAt = Self.drawnScale(of: card) }
            let probe = FrameProbe { Self.drawnScale(of: card) }
            rig.driver.releaseGrab(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: view)
            // And the dip the landing GAVE the render server, off its own
            // keyframes: the travel flows into a later, shorter dip (#3063),
            // of which a starved runner samples a frame or none.
            let scheduled = Self.deepestScheduledScale(on: card.layer)
            #expect(await TestSupport.settle { rig.context.completed != nil })
            probe.stop()
            #expect(rig.context.completed == true)
            #expect(min(probe.deepest, scheduled) < 1 - ZoomLandingBounce.heroDip / 2,
                    "never dipped: \(probe.deepest) over \(probe.frames) frames, \(scheduled) scheduled")
            let (scaleX, scaleY) = try #require(handedOverAt, "the source was never shown again")
            #expect(abs(scaleX - 1) < 0.002 && abs(scaleY - 1) < 0.002, "handed over at \(scaleX) × \(scaleY)")
        }
    }

    /// The default (#3006): the same release onto a plain source never dips
    /// beyond the grab's own give.
    @Test func aPlainLandingDoesNotDip() async throws {
        try await hosting { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 300, y: 0), in: view)
            let card = try #require(rig.driver.debugFlightCard)
            let probe = FrameProbe { Self.drawnScale(of: card) }
            rig.driver.releaseGrab(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: view)
            #expect(await TestSupport.settle { rig.context.completed != nil })
            probe.stop()
            #expect(rig.context.completed == true)
            #expect(probe.frames > 0, "no frame was sampled")
            #expect(probe.deepest > 1 - GrabDeformation.Tuning.maximumStretch, "dipped to \(probe.deepest)")
        }
    }

    /// #3004: a released grab flies its whole landing even when what it
    /// carries drops its animations mid-flight — the device's one-frame cut.
    /// A property animator ends when the one animation holding its clock
    /// stops, wherever UIKit put it (`HeroPacer`): here the clock is taken off
    /// every view but the hero's pacer, and the page and the presenter drop
    /// every animation they have, as a page's own views and glass do.
    @Test func aLandingFliesWhenThePageDropsItsAnimations() async throws {
        try await hosting { rig in
            let view = rig.feed.view!
            rig.driver.beginGrab()
            rig.driver.updateDrag(translation: CGPoint(x: 300, y: 0), in: view)
            let card = try #require(rig.driver.debugFlightCard)
            let released = CACurrentMediaTime()
            rig.driver.releaseGrab(translation: CGPoint(x: 300, y: 0), velocity: .zero, ended: true, in: view)
            let clocks = Self.layers(in: rig.window.layer).filter { !Self.clockKeys(on: $0).isEmpty }
            #expect(clocks.allSatisfy { $0.delegate is HeroPacer }, "the landing's clock is on a view the hero does not own")
            Self.dropEveryAnimationButTheHeros(rig)
            let arrived = try await Self.firstSeen(in: rig, since: released) {
                (card.layer.presentation()?.bounds.width ?? .infinity) <= 121
            }
            #expect(rig.context.completed == true)
            #expect(arrived > Self.cutWindow, "the card cut to its tile \(arrived) s after the release")
        }
    }

    // MARK: - Harness

    /// A cut shows the card at its end a frame or two after the release; no
    /// landing gets there in under a tenth of a second.
    private static let cutWindow: CFTimeInterval = 0.1

    /// How long after `since` `isAtTheEnd` first held on the PRESENTED card
    /// (the model is at the end from the release on), watched until the
    /// transition completes. Read against `cutWindow`: a starved main actor
    /// only sees it later, never sooner.
    private static func firstSeen(
        in rig: CatchRig, since start: CFTimeInterval, _ isAtTheEnd: () -> Bool
    ) async throws -> CFTimeInterval {
        var seen: CFTimeInterval = .infinity
        for _ in 0..<1_000 where rig.context.completed == nil {
            if seen == .infinity, isAtTheEnd() { seen = CACurrentMediaTime() - start }
            try await Task.sleep(nanoseconds: 4_000_000)
        }
        return min(seen, CACurrentMediaTime() - start)
    }

    /// Takes the clock off every view but the hero's pacer, and the page and
    /// the presenter drop every animation, as a page's own views and glass do.
    private static func dropEveryAnimationButTheHeros(_ rig: CatchRig) {
        for layer in layers(in: rig.window.layer) where !(layer.delegate is HeroPacer) {
            clockKeys(on: layer).forEach(layer.removeAnimation(forKey:))
        }
        layers(in: rig.feed.view.layer).forEach { $0.removeAllAnimations() }
        layers(in: rig.presenter.view.layer).forEach { $0.removeAllAnimations() }
    }

    /// Every layer under `root`, `root` included.
    private static func layers(in root: CALayer) -> [CALayer] {
        [root] + (root.sublayers ?? []).flatMap { layers(in: $0) }
    }

    /// The keys of a property animator's clock on `layer`: UIKit's progress
    /// animation (`uiFractionalProgress`).
    private static func clockKeys(on layer: CALayer) -> [String] {
        (layer.animationKeys() ?? []).filter {
            (layer.animation(forKey: $0) as? CAPropertyAnimation)?.keyPath == "uiFractionalProgress"
        }
    }

    /// The smallest scale `sample` reads on either axis, on EVERY FRAME from
    /// its creation to `stop()`: a display link on the main run loop, the
    /// clock CoreAnimation composites on.
    ///
    /// ⚠️ NOT A POLL. A look resumes through the cooperative pool: on a starved
    /// hosted runner (#3015, run 50709859446) the bounce's ~110 ms passed
    /// between two looks, and the deepest scale seen was 1.0 — a red with
    /// nothing wrong on screen. A display link fires on the main thread for
    /// each frame the landing draws, however late the test's task resumes.
    @MainActor
    private final class FrameProbe: NSObject {
        private let sample: () -> (CGFloat, CGFloat)
        private var link: CADisplayLink?
        private(set) var deepest: CGFloat = 1
        private(set) var frames = 0

        init(_ sample: @escaping () -> (CGFloat, CGFloat)) {
            self.sample = sample
            super.init()
            let link = CADisplayLink(target: self, selector: #selector(tick))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        /// Invalidates the link, which retains the probe until then.
        func stop() {
            link?.invalidate()
            link = nil
        }

        @objc private func tick() {
            let (scaleX, scaleY) = sample()
            frames += 1
            deepest = min(deepest, scaleX, scaleY)
        }
    }

    /// The card's presented scale on each axis: the bounce and the grab's give.
    private static func drawnScale(of view: UIView) -> (CGFloat, CGFloat) {
        let transform = (view.layer.presentation() ?? view.layer).transform
        return (hypot(transform.m11, transform.m12), hypot(transform.m21, transform.m22))
    }

    /// The smallest scale a layer's running transform keyframes draw.
    private static func deepestScheduledScale(on layer: CALayer) -> CGFloat {
        let values = (layer.animationKeys() ?? []).compactMap { layer.animation(forKey: $0) as? CAKeyframeAnimation }
            .filter { $0.keyPath == "transform" }.flatMap { $0.values ?? [] }
        return values.compactMap { ($0 as? NSValue)?.caTransform3DValue }.map { hypot($0.m11, $0.m12) }.min() ?? 1
    }

    /// Animation keys on a layer other than the give's transform.
    private static func springKeys(on layer: CALayer) -> [String] {
        (layer.animationKeys() ?? []).filter {
            (layer.animation(forKey: $0) as? CAPropertyAnimation)?.keyPath != "transform"
        }
    }

    /// Runs the run loop from inside this main-queue block: display links
    /// tick, the queue does not turn.
    private static func runLoopWithoutTheQueue(until condition: () -> Bool) {
        for _ in 0..<3_000 where !condition() {
            RunLoop.main.run(mode: .default, before: Date(timeIntervalSinceNow: 0.01))
        }
    }

    private static func near(_ a: CGPoint, _ b: CGPoint, tolerance: CGFloat = 1e-6) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
    }

    private func hosting(
        startsDeferred: Bool = false, landing: HeroLanding = .settles, _ body: (CatchRig) async throws -> Void
    ) async rethrows {
        let rig = CatchRig(startsDeferred: startsDeferred)
        rig.source.zoomLanding = landing
        defer { rig.takeDown() }
        try await body(rig)
    }

    private static func settle(until condition: () -> Bool) async throws {
        for _ in 0..<1_000 where !condition() {
            try await Task.sleep(nanoseconds: 10_000_000)
        }
    }
}

/// The grab on a fake transition; `ZoomWordsFlightTests` stages a page of words
/// on it.
@MainActor
final class CatchRig {
    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    let container: UIView
    let feed = CatchFeed()
    let presenter = UIViewController()
    let source = CatchSource()
    let driver = ZoomDismissInteractionController()
    let context: CatchTransitionContext

    /// `startsDeferred`: the pop is staged only by `startDeferredPop`, as UIKit
    /// stages it in a later layout pass (#3004).
    init(startsDeferred: Bool = false) {
        container = UIView(frame: window.bounds)
        window.addSubview(container)
        window.isHidden = false
        presenter.view.frame = window.bounds
        feed.view.frame = window.bounds
        container.addSubview(feed.view)
        container.layoutIfNeeded()
        let staged = CatchTransitionContext(container: container, from: feed, to: presenter)
        context = staged
        // The device's Reduce Motion (or Low Power Mode) is not this rig's.
        driver.reducesMotion = { false }
        driver.attach(to: feed.view, source: source, destination: feed) { [driver] in
            if !startsDeferred { driver.startInteractiveTransition(staged) }
        }
        // The pop is on its way, not yet staged: the screen is off its stack.
        if startsDeferred { driver.dismissalIsPending = { _ in true } }
    }

    func startDeferredPop() { driver.startInteractiveTransition(context) }

    func takeDown() {
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
        window.layoutIfNeeded()
    }
}

@MainActor
final class CatchSource: NSObject, ZoomTransitionSource {
    var zoomLanding: HeroLanding = .settles
    /// A source that takes a page of words, at rest on a mark (#3229).
    var zoomTakesPageOfWords = false
    /// The hand-off: the source shown again under the landed card.
    var onShown: (() -> Void)?
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect {
        CGRect(x: 20, y: 300, width: 120, height: 160)
    }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard {
        CatchCard(face: zoomTakesPageOfWords ? .mark : .picture)
    }
    func setZoomSourceHidden(_ hidden: Bool) { if !hidden { onShown?() } }
}

private final class CatchCard: UIView, ZoomFlightCard {
    let zoomRestingFace: ZoomRestingFace
    init(face: ZoomRestingFace) {
        zoomRestingFace = face
        super.init(frame: .zero)
    }
    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var zoomRestingCornerRadius: CGFloat { 10 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
}

final class CatchFeed: UIViewController, ZoomTransitionDestination {
    private(set) var lastState: ZoomDismissState?
    /// The ground of a page of words (#3229), and what the flight showed of it.
    var wordsGround: UIColor?
    private(set) var wordsOpacities: [CGFloat] = []
    func zoomWordsGround() -> UIColor? { wordsGround }
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool {
        wordsOpacities.append(opacity)
        return true
    }
    /// The page the grab carries: it rides the card's curve, as a real page's
    /// window does.
    private let page = UIView()
    override func viewDidLoad() {
        super.viewDidLoad()
        view.addSubview(page)
    }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    func setZoomDismissState(_ state: ZoomDismissState) {
        lastState = state
        page.frame = state.card
    }
}

/// Just enough of UIKit's transition context to run the grab: views, frames,
/// and a record of how it was reported and completed.
final class CatchTransitionContext: NSObject, UIViewControllerContextTransitioning {
    let containerView: UIView
    private let from: UIViewController
    private let to: UIViewController
    private(set) var wasCancelled = false
    private(set) var completed: Bool?
    /// How many times a commit was reported (`finishInteractiveTransition`):
    /// a release that flew stays recorded after its landing has come and gone.
    private(set) var finishes = 0

    init(container: UIView, from: UIViewController, to: UIViewController) {
        containerView = container
        self.from = from
        self.to = to
    }

    var isAnimated: Bool { true }
    var isInteractive: Bool { true }
    var transitionWasCancelled: Bool { wasCancelled }
    var presentationStyle: UIModalPresentationStyle { .none }
    func updateInteractiveTransition(_ percentComplete: CGFloat) {}
    func finishInteractiveTransition() { finishes += 1 }
    func cancelInteractiveTransition() { wasCancelled = true }
    func pauseInteractiveTransition() {}
    /// How many commits had been reported when the end was.
    private(set) var finishesAtCompletion: Int?
    func completeTransition(_ didComplete: Bool) {
        completed = didComplete
        finishesAtCompletion = finishes
    }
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
