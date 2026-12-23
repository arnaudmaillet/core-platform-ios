import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A hero tends to its source's outline (#2949): a map face's tile — a
/// super-ellipse across its short side — at the source end, the page's
/// rounded corner at the other, continuously between, read off the corner the
/// drivers sweep. A card that states no outline flies on its corner alone,
/// exactly as before: the feed's, the profile's, the row's stories'.
@MainActor
struct ZoomFlightOutlineTests {
    let heard = CGSize(width: 134, height: 168)
    let tile = ZoomRestingOutline(exponent: 3.43)

    // MARK: - Pure

    @Test func theProgressIsReadOffTheCorner() {
        #expect(ZoomRestingOutline.progress(corner: 35.5, resting: 35.5, page: 55) == 0)
        #expect(ZoomRestingOutline.progress(corner: 55, resting: 35.5, page: 55) == 1)
        #expect(abs(ZoomRestingOutline.progress(corner: 45.25, resting: 35.5, page: 55) - 0.5) < 1e-9)
        #expect(ZoomRestingOutline.progress(corner: 20, resting: 35.5, page: 55) == 0, "clamped")
        #expect(ZoomRestingOutline.progress(corner: 55, resting: 55, page: 55) == 0, "no span: at rest")
    }

    /// The first frame of a dismissal's landing — and of an open — is the
    /// source's outline; the page end is the page's rounded rectangle.
    @Test func theFirstAndLastFramesAreTheTwoOutlines() {
        let rest = tile.pose(progress: 0, size: heard, corner: 35.5)
        #expect(rest.radius == 67, "the tile spans the whole short side")
        #expect(rest.exponent == 3.43)
        let page = tile.pose(progress: 1, size: CGSize(width: 402, height: 874), corner: 55)
        #expect(page.radius == 55)
        #expect(page.exponent == 2)
    }

    @Test func theOutlineTendsContinuously() {
        var last = tile.pose(progress: 0, size: heard, corner: 35.5)
        for step in 1...100 {
            let p = CGFloat(step) / 100
            let size = CGSize(width: 134 + 268 * p, height: 168 + 706 * p)
            let pose = tile.pose(progress: p, size: size, corner: 35.5 + 19.5 * p)
            #expect(abs(pose.exponent - last.exponent) < 0.02)
            #expect(pose.exponent <= last.exponent)
            last = pose
        }
    }

    /// The path at the source end IS the face's outline: every point of a
    /// corner on |x|ⁿ + |y|ⁿ = 1 about its centre, the long side straight —
    /// `MapFaceShape.outlineDistance`'s shape.
    @Test func thePathAtTheSourceIsTheTile() {
        let pose = tile.pose(progress: 0, size: heard, corner: 35.5)
        let points = Self.points(ZoomRestingOutline.path(size: heard, radius: pose.radius, exponent: pose.exponent))
        #expect(points.count > 80)
        for point in points {
            let cx = point.x < heard.width / 2 ? 67 : heard.width - 67
            let cy = point.y < heard.height / 2 ? 67 : heard.height - 67
            let u = abs(point.x - cx) / 67, v = abs(point.y - cy) / 67
            #expect(abs(pow(u, 3.43) + pow(v, 3.43) - 1) < 1e-6, "\(point)")
        }
        let box = ZoomRestingOutline.path(size: heard, radius: 67, exponent: 3.43).boundingBoxOfPath
        #expect(abs(box.width - 134) < 1e-6 && abs(box.height - 168) < 1e-6, "edge to edge")
    }

    @Test func thePathAtThePageIsACircularCorner() {
        let size = CGSize(width: 402, height: 874)
        for point in Self.points(ZoomRestingOutline.path(size: size, radius: 55, exponent: 2)) {
            let cx = point.x < size.width / 2 ? 55 : size.width - 55
            let cy = point.y < size.height / 2 ? 55 : size.height - 55
            #expect(abs(hypot(point.x - cx, point.y - cy) - 55) < 1e-6)
        }
    }

    /// The corner's drawing is a nine-slice: its corners fixed at the radius,
    /// a 2-pt middle stretched to whatever size the card is drawn at.
    @Test func theOutlineIsDrawnAsANineSlice() {
        let image = ZoomOutlineLayers.image(
            corner: ZoomOutlineCorner(radius: 67, exponent: 3.43), scale: 3, stroke: nil
        )
        #expect(image.size == CGSize(width: 136, height: 136))
        #expect(image.capInsets == UIEdgeInsets(top: 67, left: 67, bottom: 67, right: 67))
        #expect(image.resizingMode == .stretch)
        let drawn = ZoomOutlineCorner(radius: 67.13, exponent: 3.434).drawingKey
        #expect(drawn == ZoomOutlineCorner(radius: 67.25, exponent: 3.43))
    }

    /// ⚠️ THE MASK RIDES THE CARD'S OWN BOUNDS ANIMATION. A display link that
    /// set the mask's size from the presentation layer drew it a frame late,
    /// and every miss cut the card's right and bottom edges: the trembling
    /// window of the owner's film of a map face's open (2026-12-18), its left
    /// edge on the curve, its right and bottom edges up to 3 and 10 pt short
    /// on the same frames. The mask now gets the very animation the card's
    /// bounds get, in the same block: the same curve from the same value at
    /// the same time, so its edge is the card's on every frame.
    @Test func theMaskRidesTheCardsOwnBoundsAnimation() throws {
        let card = OutlineProbeCard(outline: tile)
        card.rim = ZoomRestingRim(color: .white, width: 1.5)
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 4, height: 5), backdrop: .black))
        let flight = Self.build(card: card, framing: framing)
        let window = try #require(flight.card as? ZoomPageWindowCard)
        let screen = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        screen.addSubview(window)
        screen.isHidden = false
        defer { screen.isHidden = true }
        flight.poseAtSource(at: CGRect(origin: CGPoint(x: 40, y: 300), size: heard))
        let mask = try #require(window.mask as? ZoomOutlineMaskView)
        #expect(mask.frame == CGRect(origin: .zero, size: heard))

        let animator = HeroTiming.animator(.close)
        animator.addAnimations { flight.poseAsPage(cornerRadius: 55) }
        animator.startAnimation()
        defer { animator.stopAnimation(true) }

        let page = CGSize(width: 402, height: 874)
        #expect(mask.frame == CGRect(origin: .zero, size: page), "the model: the card's")
        let cardBounds = try #require(Self.boundsAnimation(on: window.layer))
        let maskBounds = try #require(
            Self.boundsAnimation(on: mask.layer), "the mask's size is animated with the card's"
        )
        #expect(maskBounds.duration == cardBounds.duration)
        #expect(maskBounds.beginTime == cardBounds.beginTime)
        #expect(maskBounds.isAdditive == cardBounds.isAdditive)
        #expect(maskBounds.timingFunction == cardBounds.timingFunction)
        #expect(maskBounds.fromValue as? NSValue == cardBounds.fromValue as? NSValue)
        #expect(maskBounds.toValue as? NSValue == cardBounds.toValue as? NSValue)
        // The rim rides its host's bounds the same way.
        let stroke = try #require(window.rimView.subviews.compactMap { $0 as? ZoomOutlineStrokeView }.first)
        #expect(stroke.frame == window.rimView.bounds)
        #expect(Self.boundsAnimation(on: stroke.layer) != nil)
    }

    /// A size set with no animation — a grab's frame under the finger — is
    /// the mask's at once.
    @Test func theMaskTakesAnUnanimatedSizeAtOnce() throws {
        let card = OutlineProbeCard(outline: tile)
        let flight = Self.build(card: card, framing: nil)
        flight.poseAtSource(at: CGRect(origin: .zero, size: heard))
        let mask = try #require(card.mask as? ZoomOutlineMaskView)
        card.frame = CGRect(x: 12, y: 30, width: 251, height: 468)
        #expect(mask.frame == CGRect(x: 0, y: 0, width: 251, height: 468))
        #expect(mask.layer.animationKeys() == nil)
    }

    // MARK: - On the flight

    @Test func aCardWithAnOutlineLandsOnItAndTakesOffFromIt() throws {
        let card = OutlineProbeCard(outline: tile)
        let flight = Self.build(card: card, framing: nil)
        #expect(ZoomFlightOutline.driver(of: card) != nil)
        flight.poseAtSource(at: CGRect(origin: CGPoint(x: 40, y: 300), size: heard))
        let mask = try #require(card.mask as? ZoomOutlineMaskView)
        #expect(mask.frame.size == heard)
        #expect(mask.corner == ZoomOutlineCorner(radius: 67, exponent: 3.43), "the face's outline, pixel for pixel")
        // The page end: the display's own corner (none off the screen).
        let corner = ZoomFlight.screenCornerRadius(behind: card)
        flight.poseAsPage(cornerRadius: corner)
        #expect(mask.corner == ZoomOutlineCorner(radius: corner, exponent: 2).drawingKey)
        #expect(mask.frame.size == CGSize(width: 402, height: 874))
    }

    @Test func aPageWindowWearsTheOutlineAndItsRimFollowsIt() throws {
        let card = OutlineProbeCard(outline: tile)
        card.rim = ZoomRestingRim(color: .white, width: 1.5)
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 4, height: 5), backdrop: .black))
        let flight = Self.build(card: card, framing: framing)
        let window = try #require(flight.card as? ZoomPageWindowCard)
        flight.poseAtSource(at: CGRect(origin: .zero, size: heard))
        let mask = try #require(window.mask as? ZoomOutlineMaskView)
        #expect(mask.corner == ZoomOutlineCorner(radius: 67, exponent: 3.43))
        let stroke = try #require(window.rimView.subviews.compactMap { $0 as? ZoomOutlineStrokeView }.first)
        #expect(stroke.corner == mask.corner)
        #expect(stroke.frame == window.rimView.bounds)
        #expect(window.rimView.layer.borderWidth == 0, "no circular border beside it")
    }

    /// Every other hero path — the feed's, the profile's, the row's stories'
    /// cards state no outline — flies on its corner alone: no driver, no mask.
    @Test func aCardWithNoOutlineFliesAsBefore() {
        let card = OutlineProbeCard(outline: nil)
        let flight = Self.build(card: card, framing: nil)
        #expect(ZoomFlightOutline.driver(of: card) == nil)
        flight.poseAtSource(at: CGRect(origin: .zero, size: heard))
        #expect(card.mask == nil && card.layer.mask == nil)
        #expect(card.appliedCornerRadii.last == 10, "its own resting corner")
    }

    // MARK: - Helpers

    private static func build(card: OutlineProbeCard, framing: ZoomPageFraming?) -> ZoomFlight {
        ZoomFlight.build(
            source: OutlineProbeSource(card: card), destination: OutlineProbeDestination(framing: framing),
            sourceFrame: CGRect(origin: .zero, size: CGSize(width: 134, height: 168)),
            pageFrame: CGRect(x: 0, y: 0, width: 402, height: 874)
        )
    }

    /// The animation of `layer`'s size, whichever key UIKit filed it under.
    private static func boundsAnimation(on layer: CALayer) -> CABasicAnimation? {
        (layer.animationKeys() ?? [])
            .compactMap { layer.animation(forKey: $0) as? CABasicAnimation }
            .first { $0.keyPath == "bounds" || $0.keyPath == "bounds.size" }
    }

    private static func points(_ path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        path.applyWithBlock { element in
            let kind = element.pointee.type
            if kind == .moveToPoint || kind == .addLineToPoint { points.append(element.pointee.points[0]) }
        }
        return points
    }
}

// MARK: - Stage doubles

private final class OutlineProbeSource: NSObject, ZoomTransitionSource {
    private let card: OutlineProbeCard
    init(card: OutlineProbeCard) { self.card = card }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class OutlineProbeDestination: NSObject, ZoomTransitionDestination {
    let framing: ZoomPageFraming?
    init(framing: ZoomPageFraming?) { self.framing = framing }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? { framing }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

private final class OutlineProbeCard: UIView, ZoomFlightCard {
    let outline: ZoomRestingOutline?
    var rim: ZoomRestingRim?
    private(set) var appliedCornerRadii: [CGFloat] = []

    init(outline: ZoomRestingOutline?) {
        self.outline = outline
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var zoomRestingOutline: ZoomRestingOutline? { outline }
    var zoomRestingRim: ZoomRestingRim? { rim }
    /// The map face's matched circular corner at 134 pt (#2949's k = 0.6).
    var zoomRestingCornerRadius: CGFloat { outline == nil ? 10 : 35.5 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {
        appliedCornerRadii.append(radius)
        layer.cornerRadius = radius
    }
}
