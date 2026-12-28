import DesignSystem
import TestSupport
@testable import Transitions
import UIKit

/// The screen a conformance check runs on: a window, the presenting screen,
/// the page the hero opens, and UIKit's part of the transition played by hand.
/// Every flight is the production one (`ZoomAnimator`, the grab's driver).
@MainActor
public final class HeroStage {
    /// The post as the presenting screen draws it, in the kit's own colour.
    static let twinColour = UIColor(red: 0, green: 1, blue: 0, alpha: 1)
    static let presenterColour = UIColor(red: 1, green: 0, blue: 1, alpha: 1)

    /// Where a source with no view of its own stands, in the window.
    public let place = CGRect(x: 60, y: 320, width: 120, height: 160)
    /// The presenting screen: an adopter with real views adds them here.
    public let presenter = UIViewController()
    /// Whether the landing's own picture is on screen.
    public internal(set) var landingIsShown = false {
        didSet {
            guard landingIsShown != oldValue else { return }
            if log.hasLanded { returningSurface?.setDrawn(landingIsShown) }
            onLandingShown?(landingIsShown)
        }
    }
    /// For a landing that has to be told.
    public var onLandingShown: ((Bool) -> Void)?
    /// For a landing whose answer reads a clock (a clip's last frame): run as
    /// the hold asks, so the answer is about what is on screen now, however
    /// long the machine took to get here.
    public var onLandingAsked: ((Bool) -> Void)?
    /// What the presenting screen owns, open or not (a map's canvas).
    public var ownedByScreen: [AnyObject] = []
    /// What only the open screen keeps alive: gone when the pop ends the
    /// session, in the middle of the landing's hold (#3003).
    public var ownedBySession: [AnyObject] = []
    /// The surface the source's card takes off with, when it opens live.
    public internal(set) var departingSurface: UIView?
    /// The surface a close flies home and the landing adopts. Taken off its
    /// card it stops drawing, until `landingIsShown`.
    public internal(set) var returningSurface: HeroTestSurface?

    let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
    let container: UIView
    let page: HeroStagePage
    let log = HeroSourceLog()
    /// The post under the card: shown while the source is.
    let twin = UIView()
    /// The session's hold on the source and on the driver of the leg.
    private var session: [AnyObject] = []

    init(framed: Bool) {
        container = UIView(frame: window.bounds)
        page = HeroStagePage(framed: framed)
        presenter.view.frame = window.bounds
        presenter.view.backgroundColor = Self.presenterColour
        container.addSubview(presenter.view)
        window.addSubview(container)
        window.isHidden = false
        twin.backgroundColor = Self.twinColour
        log.onHidden = { [twin] in twin.isHidden = $0 }
    }

    func takeDown() {
        session = []
        ownedBySession = []
        ownedByScreen = []
        window.subviews.forEach { $0.removeFromSuperview() }
        window.isHidden = true
    }

    /// Puts the adopter in: its source, watched, and the twin where it stands.
    func adopt(_ source: any ZoomTransitionSource) {
        log.onAsked = { [weak self] in
            guard let self else { return }
            onLandingAsked?(landingIsShown)
        }
        session = [HeroSourceWatch(source, log: log)]
        twin.frame = source.zoomHeroFrame(in: presenter.view)
        presenter.view.addSubview(twin)
        presenter.view.layoutIfNeeded()
    }

    private var source: (any ZoomTransitionSource)? { session.first as? HeroSourceWatch }

    // MARK: - The legs

    /// A push, staged and not started: the card lies on the source, and only
    /// the first-frame gate runs.
    func stagePresent() -> HeroStagedLeg? {
        stage(ZoomAnimator(isPresenting: true, source: source ?? HeroNoSource(), destination: page),
              from: presenter, to: page)
    }

    /// The whole push, landed.
    func open() -> Bool {
        guard let leg = stagePresent() else { return false }
        leg.finish(at: .end)
        return leg.context.completed == true
    }

    /// A pop from the back button, staged and not started.
    func stageTapBack() -> HeroStagedLeg? {
        stage(ZoomAnimator(isPresenting: false, source: source ?? HeroNoSource(), destination: page),
              from: page, to: presenter)
    }

    private func stage(_ animator: ZoomAnimator, from: UIViewController, to: UIViewController) -> HeroStagedLeg? {
        let context = makeContext(from: from, to: to)
        guard let property = animator.interruptibleAnimator(using: context) as? UIViewPropertyAnimator
        else { return nil }
        session.append(animator)
        return HeroStagedLeg(property: property, context: context)
    }

    /// A grab of the page, begun and held.
    func stageGrab() -> HeroStagedGrab {
        let context = makeContext(from: page, to: presenter)
        let driver = ZoomDismissInteractionController()
        // The device's Reduce Motion (or Low Power Mode) is not this stage's.
        driver.reducesMotion = { false }
        driver.attach(to: page.view, source: source ?? HeroNoSource(), destination: page) { [weak driver] in
            driver?.startInteractiveTransition(context)
        }
        driver.beginGrab()
        session.append(driver)
        return HeroStagedGrab(driver: driver, context: context, page: page.view)
    }

    private func makeContext(from: UIViewController, to: UIViewController) -> HeroStageContext {
        let context = HeroStageContext(container: container, from: from, to: to)
        context.onCompleted = { [weak self] completed in
            // A pop that lands ends the session: what only it held goes, in
            // the turn the hold over the landing begins.
            guard let self, completed, to === self.presenter else { return }
            self.log.hasLanded = true
            self.returningSurface?.setDrawn(self.landingIsShown)
            self.session = []
            self.ownedBySession = []
        }
        return context
    }

    // MARK: - Looking

    /// The centre of the source's place, and of the page.
    var sourcePoint: CGPoint { CGPoint(x: twin.frame.midX, y: twin.frame.midY) }
    var pagePoint: CGPoint { CGPoint(x: container.bounds.midX, y: container.bounds.midY) }

    /// The colour the views draw at `point`: the model, so a surface whose
    /// layer has drawn nothing is the hole the viewer sees through.
    func colour(at point: CGPoint) -> HeroPixel {
        var bytes: [UInt8] = [0, 0, 0, 0]
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        bytes.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return }
            context.translateBy(x: -point.x, y: -point.y)
            container.layer.render(in: context)
        }
        return HeroPixel(red: Int(bytes[0]), green: Int(bytes[1]), blue: Int(bytes[2]))
    }
}

/// A leg built by `ZoomAnimator`, its animation in hand.
@MainActor
struct HeroStagedLeg {
    let property: UIViewPropertyAnimator
    let context: HeroStageContext

    /// Ends the animation in this very turn: at `.end` it landed, at `.start`
    /// it was taken back.
    func finish(at position: UIViewAnimatingPosition) {
        context.wasCancelled = position == .start
        property.startAnimation()
        property.stopAnimation(false)
        property.finishAnimation(at: position)
    }
}

/// A grab under way.
@MainActor
struct HeroStagedGrab {
    /// Weak: only the session holds it, so the hold is seen without it.
    weak var driver: ZoomDismissInteractionController?
    let context: HeroStageContext
    let page: UIView

    /// Pulled well past the threshold and let go: a close.
    func commit() async -> Bool {
        let pull = CGPoint(x: 300, y: 0)
        driver?.updateDrag(translation: pull, in: page)
        driver?.releaseGrab(translation: pull, velocity: .zero, ended: true, in: page)
        return await settle { context.completed != nil } && context.completed == true
    }

    /// Let go where it began: the page stays.
    func abandon() async {
        driver?.updateDrag(translation: .zero, in: page)
        driver?.releaseGrab(translation: .zero, velocity: .zero, ended: true, in: page)
        await settle { context.completed != nil }
    }
}

/// One drawn colour, compared loosely: a cover is resampled on its way.
struct HeroPixel: CustomStringConvertible {
    let red: Int, green: Int, blue: Int

    func matches(_ colour: UIColor) -> Bool {
        var other: (red: CGFloat, green: CGFloat, blue: CGFloat) = (0, 0, 0)
        colour.getRed(&other.red, green: &other.green, blue: &other.blue, alpha: nil)
        return abs(CGFloat(red) - other.red * 255) < 24 && abs(CGFloat(green) - other.green * 255) < 24
            && abs(CGFloat(blue) - other.blue * 255) < 24
    }

    var description: String { "(\(red), \(green), \(blue))" }
}

// MARK: - The page

/// The screen a hero opens: a black ground, as a media page's before its clip
/// draws. It flies `flying` home, and frames its picture or fills the screen.
final class HeroStagePage: UIViewController, ZoomTransitionDestination {
    private let content = UIView()
    private let framed: Bool
    /// The surface a close takes off with.
    var flying: UIView?
    /// The page's own picture is drawing: the cover over it may go.
    var isRendering = true
    private(set) var contentIsHidden = false

    init(framed: Bool) {
        self.framed = framed
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable) required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func viewDidLoad() {
        super.viewDidLoad()
        content.backgroundColor = .black
        content.frame = view.bounds
        content.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(content)
    }

    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? {
        framed ? ZoomPageFraming(mediaAspect: CGSize(width: 4, height: 3), backdrop: .black) : nil
    }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { container.bounds }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {
        contentIsHidden = hidden
        content.alpha = hidden ? 0 : 1
    }
    func zoomDonateLiveMediaView() -> UIView? { flying }
    var zoomDestinationMediaIsRendering: Bool { isRendering }
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

// MARK: - The source, watched

/// What the hero asked of the source, and what it answered.
@MainActor
final class HeroSourceLog {
    private(set) var isHidden = false
    var onHidden: ((Bool) -> Void)?
    /// The hold is about to ask whether the landing is ready.
    var onAsked: (() -> Void)?
    /// The card in the air: gone from the window when the landing is over.
    weak var card: UIView?
    /// The adopter's own source, to see it live through the hold.
    weak var source: AnyObject?
    /// The close has landed: from here on the questions are the hold's.
    var hasLanded = false
    /// The time the source was given to land in, on the last close.
    var landingDuration: TimeInterval?
    /// The hold's answers, in order.
    private(set) var landingAnswers: [Bool] = []

    func hid(_ hidden: Bool) {
        isHidden = hidden
        onHidden?(hidden)
    }

    func answered(_ isReady: Bool) {
        if hasLanded { landingAnswers.append(isReady) }
    }

    var cardIsUp: Bool { card?.window != nil }
}

/// The adopter's source behind a listener: every answer is its own.
@MainActor
final class HeroSourceWatch: ZoomTransitionSource {
    private let source: any ZoomTransitionSource
    private let log: HeroSourceLog

    init(_ source: any ZoomTransitionSource, log: HeroSourceLog) {
        self.source = source
        self.log = log
        log.source = source
    }

    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { source.zoomHeroFrame(in: container) }
    var zoomSourceIsOnScreen: Bool { source.zoomSourceIsOnScreen }
    func makeZoomFlightCard() -> any ZoomFlightCard {
        let card = source.makeZoomFlightCard()
        log.card = card
        return card
    }
    func setZoomSourceHidden(_ hidden: Bool) {
        source.setZoomSourceHidden(hidden)
        log.hid(hidden)
    }
    func zoomLiveMediaSurfaceIfReady() -> UIView? { source.zoomLiveMediaSurfaceIfReady() }
    var zoomFlightCarriesLivePlayer: Bool { source.zoomFlightCarriesLivePlayer }
    var zoomPresenterDepthView: UIView? { source.zoomPresenterDepthView }
    func zoomSourceWillStageDismissal() { source.zoomSourceWillStageDismissal() }
    func zoomSourceDidAbandonDismissal() { source.zoomSourceDidAbandonDismissal() }
    func zoomLandingDidStart(over duration: TimeInterval) {
        source.zoomLandingDidStart(over: duration)
        log.landingDuration = duration
    }
    func zoomAdoptLiveMediaView(_ view: UIView) { source.zoomAdoptLiveMediaView(view) }
    var zoomLandingMediaIsReady: Bool {
        if log.hasLanded { log.onAsked?() }
        let isReady = source.zoomLandingMediaIsReady
        log.answered(isReady)
        return isReady
    }
    var zoomFlightMediaTime: TimeInterval? { source.zoomFlightMediaTime }
    var zoomLanding: HeroLanding { source.zoomLanding }
    func zoomArrivalLiveMediaSurface() -> UIView? { source.zoomArrivalLiveMediaSurface() }
    func zoomArrivalDidCross(_ share: CGFloat) { source.zoomArrivalDidCross(share) }
}

/// Stands in when a check stages a leg with no source left: it never should.
private final class HeroNoSource: ZoomTransitionSource {
    private final class Card: UIView, ZoomFlightCard {
        var zoomRestingCornerRadius: CGFloat { 0 }
        var zoomRestingChrome: UIView? { nil }
        func setZoomCornerRadius(_ radius: CGFloat) {}
    }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { false }
    func makeZoomFlightCard() -> any ZoomFlightCard { Card() }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

// MARK: - UIKit's part

/// UIKit's transition context: views, frames, and how it ended.
final class HeroStageContext: NSObject, UIViewControllerContextTransitioning {
    let containerView: UIView
    private let from: UIViewController
    private let to: UIViewController
    var wasCancelled = false
    private(set) var completed: Bool?
    var onCompleted: ((Bool) -> Void)?

    init(container: UIView, from: UIViewController, to: UIViewController) {
        containerView = container
        self.from = from
        self.to = to
    }

    var isAnimated: Bool { true }
    var isInteractive: Bool { false }
    var transitionWasCancelled: Bool { wasCancelled }
    var presentationStyle: UIModalPresentationStyle { .none }
    func updateInteractiveTransition(_ percentComplete: CGFloat) {}
    func finishInteractiveTransition() {}
    func cancelInteractiveTransition() { wasCancelled = true }
    func pauseInteractiveTransition() {}
    func completeTransition(_ didComplete: Bool) {
        completed = didComplete
        // UIKit takes the screen that left out of the container.
        (didComplete ? from : to).view.removeFromSuperview()
        onCompleted?(didComplete)
    }
    func viewController(forKey key: UITransitionContextViewControllerKey) -> UIViewController? {
        key == .from ? from : to
    }
    func view(forKey key: UITransitionContextViewKey) -> UIView? { key == .from ? from.view : to.view }
    var targetTransform: CGAffineTransform { .identity }
    func initialFrame(for vc: UIViewController) -> CGRect { containerView.bounds }
    func finalFrame(for vc: UIViewController) -> CGRect { containerView.bounds }
}
