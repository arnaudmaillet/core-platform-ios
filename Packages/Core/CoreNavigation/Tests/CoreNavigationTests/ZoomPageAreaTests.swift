import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A page whose picture stops short of the page (#2748, the feed's
/// `-snap-media-above-bar`) names its PICTURE AREA: the flight's page window
/// lands the picture there — covering it, or fitted and centred in it — with
/// the backdrop over the area alone and the window's black under it. Without
/// an area every rect is the one the page window always had.
@MainActor
struct ZoomPageAreaTests {
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let tile = CGRect(x: 8, y: 445, width: 180, height: 240)
    /// A picture area: the top 786 pt of an 874 pt page.
    private let area = CGRect(x: 0, y: 0, width: 1, height: 786.0 / 874.0)

    // MARK: - Geometry

    /// No area: the very functions the page window always used, bit for bit.
    @Test func withoutAnAreaTheRectsAreTodays() throws {
        let aspect = CGSize(width: 4, height: 5)
        let framing = try #require(ZoomPageFraming(mediaAspect: aspect, backdrop: .black))
        #expect(framing.pictureArea == nil && !framing.fillsArea)
        for fit in [CGFloat(0), 0.3, 1] {
            #expect(framing.mediaRect(inWindowOfSize: page.size, fit: fit)
                == ZoomTransitionGeometry.pageWindowMediaRect(window: page.size, aspect: aspect, fit: fit))
        }
        let detached = CGSize(width: 402 * 0.8, height: 874 * 0.8)
        #expect(framing.interpolatedMediaRect(from: detached, to: tile.size, progress: 0.4)
            == ZoomTransitionGeometry.interpolatedWindowMediaRect(
                from: detached, to: tile.size, aspect: aspect, progress: 0.4
            ))
        #expect(framing.areaRect(inWindowOfSize: page.size) == CGRect(origin: .zero, size: page.size))
    }

    /// A filling page's picture covers the area at the page end, the whole
    /// window at the tile end, and is the edge-by-edge blend between.
    @Test func aFillingPicturesRectRunsFromTheWindowToTheArea() throws {
        let framing = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 9, height: 16), backdrop: .black, pictureArea: area, fillsArea: true
        ))
        let landed = framing.mediaRect(inWindowOfSize: page.size, fit: 1)
        #expect(Self.near(landed, CGRect(x: 0, y: 0, width: 402, height: 786)))
        #expect(framing.mediaRect(inWindowOfSize: tile.size, fit: 0) == CGRect(origin: .zero, size: tile.size))
        let half = framing.mediaRect(inWindowOfSize: page.size, fit: 0.5)
        #expect(Self.near(half, CGRect(x: 0, y: 0, width: 402, height: (874 + 786) / 2)))
    }

    /// A fitted picture is centred in the AREA, not in the page.
    @Test func aFittedPictureIsCentredInTheArea() throws {
        let framing = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 3, height: 4), backdrop: .black, pictureArea: area
        ))
        #expect(!framing.fillsArea)
        let landed = framing.pageEndMediaRect(inWindowOfSize: page.size)
        #expect(Self.near(landed, CGRect(x: 0, y: (786 - 536) / 2, width: 402, height: 536)))
    }

    /// The grab's way home starts from the page end's rect in the detached
    /// page and ends on the whole tile.
    @Test func theGrabsInterpolationStartsFromTheArea() throws {
        let framing = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 9, height: 16), backdrop: .black, pictureArea: area, fillsArea: true
        ))
        let detached = CGSize(width: 402 * 0.8, height: 874 * 0.8)
        let start = framing.interpolatedMediaRect(from: detached, to: tile.size, progress: 0)
        #expect(Self.near(start, CGRect(x: 0, y: 0, width: detached.width, height: detached.height * area.height)))
        let end = framing.interpolatedMediaRect(from: detached, to: tile.size, progress: 1)
        #expect(Self.near(end, CGRect(origin: .zero, size: tile.size)))
    }

    /// An area outside the page, or empty, is no area; covering needs one.
    @Test func aDegenerateAreaIsNoArea() throws {
        let outside = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 1, height: 1), backdrop: .black,
            pictureArea: CGRect(x: 0, y: 0, width: 1, height: 1.2), fillsArea: true
        ))
        #expect(outside.pictureArea == nil && !outside.fillsArea)
        let empty = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 1, height: 1), backdrop: .black, pictureArea: .zero
        ))
        #expect(empty.pictureArea == nil)
    }

    // MARK: - The flight

    /// Built with an area: a page window whose picture lands on the area and
    /// whose backdrop covers the area alone, the window black under it.
    @Test func theFlightLandsThePictureOnTheArea() throws {
        let card = AreaProbeCard()
        let framing = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 9, height: 16), backdrop: .picture(UIImage()),
            pictureArea: area, fillsArea: true
        ))
        let flight = ZoomFlight.build(
            source: AreaProbeSource(card: card), destination: AreaProbeDestination(framing: framing),
            sourceFrame: tile, pageFrame: page
        )
        let window = try #require(flight.card as? ZoomPageWindowCard)
        #expect(flight.isFramed && card.superview === window)
        #expect(Self.near(flight.mediaFrame, CGRect(x: 0, y: 0, width: 402, height: 786)))
        #expect(Self.near(window.backdropView.frame, CGRect(x: 0, y: 0, width: 402, height: 786)))
        #expect(window.backgroundColor == .black)

        flight.poseAsPage(cornerRadius: 55)
        #expect(Self.near(card.frame, CGRect(x: 0, y: 0, width: 402, height: 786)))
        flight.poseAtSource()
        #expect(card.frame == CGRect(origin: .zero, size: tile.size))
        // The backdrop keeps its share of the window as it shrinks.
        window.layoutIfNeeded()
        let shrunk = CGRect(x: 0, y: 0, width: tile.width, height: tile.height * area.height)
        #expect(Self.near(window.backdropView.frame, shrunk, 0.6), "\(window.backdropView.frame)")
    }

    // MARK: - The landing cover

    /// A flight that took off covering the area (a post not held yet) and
    /// lands on a page that FITS is re-framed in place: the picture stays
    /// where it stands, the old window goes, and the settle fits it in the
    /// area. A page that fills after all leaves the cover alone.
    @Test func aCoverCoveringTheAreaIsReframedInPlaceWhenThePageFits() throws {
        let covering = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 1, height: 1), backdrop: .black, pictureArea: area, fillsArea: true
        ))
        let card = AreaProbeCard()
        let flight = ZoomFlight.build(
            source: AreaProbeSource(card: card), destination: AreaProbeDestination(framing: covering),
            sourceFrame: tile, pageFrame: page
        )
        let host = UIView(frame: page)
        host.addSubview(flight.card)
        flight.poseAsPage(cornerRadius: 55)
        let standing = card.frame
        #expect(Self.near(standing, CGRect(x: 0, y: 0, width: 402, height: 786)))
        #expect(flight.lateFramed(by: covering) == nil, "a page that fills after all was re-framed")

        let fits = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 3, height: 4), backdrop: .black, pictureArea: area
        ))
        let old = flight.card
        let framed = try #require(flight.lateFramed(by: fits))
        #expect(old.superview == nil, "the old window stayed behind the new one")
        #expect(framed.card.superview === host && card.superview === framed.card)
        #expect(card.frame == standing, "the picture moved at the swap")
        framed.poseAsPage(cornerRadius: 55)
        #expect(Self.near(card.frame, CGRect(x: 0, y: (786 - 536) / 2, width: 402, height: 536)))
    }

    // MARK: - Helpers

    private static func near(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 0.001) -> Bool {
        abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }
}

// MARK: - Stage doubles

private final class AreaProbeSource: NSObject, ZoomTransitionSource {
    private let card: AreaProbeCard
    init(card: AreaProbeCard) { self.card = card }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class AreaProbeDestination: NSObject, ZoomTransitionDestination {
    let framing: ZoomPageFraming?
    init(framing: ZoomPageFraming?) { self.framing = framing }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? { framing }
    func zoomFlightChrome() -> UIView? { UIView() }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

private final class AreaProbeCard: UIView, ZoomFlightCard {
    var zoomRestingCornerRadius: CGFloat { 10 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
    var zoomLiveMediaSurface: UIView? { nil }
    var zoomLiveMediaNativeSize: CGSize? { nil }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {}
}
