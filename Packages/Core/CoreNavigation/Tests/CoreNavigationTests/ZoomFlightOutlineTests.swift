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

    /// A display link's mask is drawn a frame later: the size is carried to
    /// the link's target time; at rest it is the size.
    @Test func theSizeIsCarriedOneFrameAhead() {
        let now = 10.0
        let moving = ZoomFlightOutline.carried(
            CGSize(width: 212, height: 400), from: (now - 1.0 / 120, CGSize(width: 200, height: 380)), now: now,
            ahead: 1.0 / 120
        )
        #expect(abs(moving.width - 224) < 1e-6 && abs(moving.height - 420) < 1e-6)
        let still = ZoomFlightOutline.carried(
            heard, from: (now - 1.0 / 120, heard), now: now, ahead: 1.0 / 120
        )
        #expect(still == heard)
        #expect(ZoomFlightOutline.carried(heard, from: nil, now: now, ahead: 1.0 / 120) == heard)
    }

    /// ⚠️ A SHRINKING CARD IS NEVER MASKED INSIDE ITS OWN FRAME. Carried a
    /// frame ahead on the way home, the mask was smaller than the card being
    /// drawn and, anchored at its top-left, cut its right and bottom edges —
    /// where a live grab's page, which follows the card's frame, then stuck
    /// out (the owner's film, 2026-12-18; sampled 251 × 468 on 276 × 537).
    @Test func aShrinkingCardIsNeverMaskedInsideItsOwnFrame() {
        let now = 10.0
        let landing = CGSize(width: 276, height: 537)
        let shrunk = ZoomFlightOutline.carried(
            landing, from: (now - 1.0 / 60, CGSize(width: 301, height: 606)), now: now, ahead: 1.0 / 60
        )
        #expect(shrunk == landing, "the mask cut \(landing.width - shrunk.width) × \(landing.height - shrunk.height) pt")
        // One side growing while the other shrinks: each side on its own rule.
        let mixed = ZoomFlightOutline.carried(
            CGSize(width: 212, height: 400), from: (now - 1.0 / 120, CGSize(width: 200, height: 420)), now: now,
            ahead: 1.0 / 120
        )
        #expect(abs(mixed.width - 224) < 1e-6 && abs(mixed.height - 400) < 1e-6)
    }

    // MARK: - On the flight

    @Test func aCardWithAnOutlineLandsOnItAndTakesOffFromIt() throws {
        let card = OutlineProbeCard(outline: tile)
        let flight = Self.build(card: card, framing: nil)
        #expect(ZoomFlightOutline.driver(of: card) != nil)
        flight.poseAtSource(at: CGRect(origin: CGPoint(x: 40, y: 300), size: heard))
        let mask = try #require(card.layer.mask as? CAShapeLayer)
        #expect(mask.frame.size == heard)
        let expected = ZoomRestingOutline.path(size: heard, radius: 67, exponent: 3.43)
        #expect(mask.path == expected, "the face's outline, pixel for pixel")
        // The page end: the display's own corner (none off the screen).
        let corner = ZoomFlight.screenCornerRadius(behind: card)
        flight.poseAsPage(cornerRadius: corner)
        let page = try #require((card.layer.mask as? CAShapeLayer)?.path)
        #expect(page == ZoomRestingOutline.path(size: CGSize(width: 402, height: 874), radius: corner, exponent: 2))
    }

    @Test func aPageWindowWearsTheOutlineAndItsRimFollowsIt() throws {
        let card = OutlineProbeCard(outline: tile)
        card.rim = ZoomRestingRim(color: .white, width: 1.5)
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 4, height: 5), backdrop: .black))
        let flight = Self.build(card: card, framing: framing)
        let window = try #require(flight.card as? ZoomPageWindowCard)
        flight.poseAtSource(at: CGRect(origin: .zero, size: heard))
        let mask = try #require(window.layer.mask as? CAShapeLayer)
        #expect(mask.path == ZoomRestingOutline.path(size: heard, radius: 67, exponent: 3.43))
        let stroke = try #require(window.rimView.layer.sublayers?.compactMap { $0 as? CAShapeLayer }.first)
        #expect(stroke.path == mask.path)
        #expect(stroke.lineWidth == 3, "twice the rim, its inner half kept by the mask")
        #expect(window.rimView.layer.borderWidth == 0, "no circular border beside it")
    }

    /// Every other hero path — the feed's, the profile's, the row's stories'
    /// cards state no outline — flies on its corner alone: no driver, no mask.
    @Test func aCardWithNoOutlineFliesAsBefore() {
        let card = OutlineProbeCard(outline: nil)
        let flight = Self.build(card: card, framing: nil)
        #expect(ZoomFlightOutline.driver(of: card) == nil)
        flight.poseAtSource(at: CGRect(origin: .zero, size: heard))
        #expect(card.layer.mask == nil)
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
