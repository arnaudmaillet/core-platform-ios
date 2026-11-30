import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// A present that took off before its page knew how it frames (#2633): a
/// cold open's page has no post at take-off, answers no framing, and the
/// flight fills. The post then lands and the page FITS it, so the landing
/// cover becomes the page window it would have been and its picture settles
/// onto the page's fitted rect before the cover is dropped.
///
/// The rect the picture lands on is pinned for each shape the page draws:
/// a portrait shorter than 9:16 and a square on the blurred ground, a
/// landscape on black bands, and a 9:16 that fills and must not change.
@MainActor
struct ZoomLandingCoverTests {
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let tile = CGRect(x: 120, y: 400, width: 56, height: 56)

    // MARK: - Where the picture lands, per shape

    /// The page's fitted rect for each shape that fits: full width, centred,
    /// bands above and below.
    @Test(arguments: [
        (CGSize(width: 900, height: 1200), CGFloat(536)),      // 3:4, the reported post
        (CGSize(width: 1080, height: 1080), CGFloat(402)),     // square
        (CGSize(width: 1600, height: 900), CGFloat(226.125))   // 16:9
    ])
    func aLateFramedCoverLandsOnThePagesFittedRect(shape: CGSize, height: CGFloat) throws {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        let framing = try #require(ZoomPageFraming(mediaAspect: shape, backdrop: .black))

        let framed = try #require(flight.lateFramed(by: framing))
        framed.poseAsPage(cornerRadius: 55)

        let expected = CGRect(x: 0, y: (874 - height) / 2, width: 402, height: height)
        #expect(Self.near(card.frame, expected))
        #expect(Self.near(framed.mediaFrame, expected))
        #expect(framed.card.frame == page)
        #expect(card.appliedCornerRadii.last == 0)
    }

    /// A 9:16 page fills: it answers no framing, and the cover is left as it
    /// flew — the flight that already landed exactly.
    @Test func aFillingPageLeavesTheCoverAlone() {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        #expect(flight.lateFramed(by: nil) == nil)
        #expect(card.superview === host)
        #expect(card.frame == page)
    }

    /// A flight that took off framed (a warm open) has nothing to learn late.
    @Test func aFlightAlreadyFramedIsNotFramedAgain() throws {
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 3, height: 4), backdrop: .black))
        let card = CoverProbeCard()
        let flight = ZoomFlight.build(
            source: CoverProbeSource(card: card), destination: CoverProbeDestination(framing: framing),
            sourceFrame: tile, pageFrame: page
        )
        let host = UIView(frame: page)
        host.addSubview(flight.card)
        #expect(flight.lateFramed(by: framing) == nil)
    }

    // MARK: - The hand-over itself

    /// At fit 0 the window is the cover as it was: same frame, same place in
    /// the host, the picture covering it, the chrome replica still spanning
    /// the page — so becoming a window changes no pixel.
    @Test func becomingAWindowChangesNothingOnScreen() throws {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let above = UIView()
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        host.addSubview(above)
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 1, height: 1), backdrop: .black))

        let framed = try #require(flight.lateFramed(by: framing))
        let window = try #require(framed.card as? ZoomPageWindowCard)
        #expect(window.superview === host)
        #expect(host.subviews.firstIndex(of: window) == 0)
        #expect(host.subviews.last === above)
        #expect(window.frame == page)
        #expect(window.autoresizingMask == [.flexibleWidth, .flexibleHeight])
        #expect(card.superview === window)
        #expect(card.frame == CGRect(origin: .zero, size: page.size))
        let chrome = try #require(flight.chrome)
        #expect(chrome.superview === window)
        #expect(chrome.frame == CGRect(origin: .zero, size: page.size))
        #expect(card.enteredPageWindow)
    }

    /// The page's blurred ground is the window's: the page's own pixels.
    @Test func theWindowWearsThePagesBackdrop() throws {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        let ground = UIImage()
        let framing = try #require(ZoomPageFraming(
            mediaAspect: CGSize(width: 3, height: 4), backdrop: .picture(ground)
        ))
        let window = try #require(flight.lateFramed(by: framing)?.card as? ZoomPageWindowCard)
        #expect(window.backdropView.image === ground)
    }

    /// The live or still surface was laid out covering the PAGE (the flight
    /// filled), and settles to cover the fitted picture exactly, centred in it.
    @Test func theSurfaceSettlesCoveringTheFittedPicture() throws {
        let card = CoverProbeCard()
        let surface = UIView()
        card.addSubview(surface)
        card.ownSurface = surface
        card.nativeSize = CGSize(width: 1080, height: 1440)
        let host = UIView(frame: page)
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        flight.poseAsPage(cornerRadius: 55)
        #expect(Self.near(flight.liveMediaSize, CGSize(width: 655.5, height: 874)))
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 3, height: 4), backdrop: .black))

        let framed = try #require(flight.lateFramed(by: framing))
        framed.poseAsPage(cornerRadius: 55)

        let shown = CGSize(
            width: surface.bounds.width * surface.transform.a,
            height: surface.bounds.height * surface.transform.d
        )
        #expect(Self.near(shown, CGSize(width: 402, height: 536), 0.01))
        #expect(Self.near(surface.center, CGPoint(x: 201, y: 268)))
    }

    /// No late framing: the cover hands its surface over and goes, as it
    /// always did.
    @Test func aCoverWithNothingToLearnIsDroppedAtOnce() {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let surface = UIView()
        card.addSubview(surface)
        card.ownSurface = surface
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        let destination = CoverProbeDestination(framing: nil)
        let lease = ZoomLandingLeftovers.lease(card, over: host)
        var done = false

        ZoomLandingCover.settle(flight, lease: lease, destination: destination) { done = true }

        #expect(card.superview == nil)
        #expect(!lease.isLive)
        #expect(destination.adopted === surface)
        #expect(done)
    }

    /// A late framing replaces the cover by its window at once and leases the
    /// window: a close that clears the screen while the picture settles takes
    /// the window away, not just the picture inside it.
    @Test func aLateFramedCoverIsLeasedAsItsWindow() throws {
        let (card, host) = Self.parkedCover(page: page, tile: tile)
        let flight = Self.unframedFlight(card: card, page: page, tile: tile)
        Self.park(flight, in: host)
        let framing = try #require(ZoomPageFraming(mediaAspect: CGSize(width: 3, height: 4), backdrop: .black))
        let destination = CoverProbeDestination(framing: framing)
        let lease = ZoomLandingLeftovers.lease(card, over: host)

        ZoomLandingCover.settle(flight, lease: lease, destination: destination)

        #expect(!lease.isLive)
        let window = try #require(host.subviews.first as? ZoomPageWindowCard)
        #expect(card.superview === window)
        ZoomLandingLeftovers.clear(over: host)
        #expect(window.superview == nil)
        #expect(destination.adopted == nil)
    }

    // MARK: - Helpers

    private static func parkedCover(page: CGRect, tile: CGRect) -> (CoverProbeCard, UIView) {
        (CoverProbeCard(), UIView(frame: page))
    }

    /// The flight a cold open builds: the page has no post yet, no framing.
    private static func unframedFlight(card: CoverProbeCard, page: CGRect, tile: CGRect) -> ZoomFlight {
        ZoomFlight.build(
            source: CoverProbeSource(card: card), destination: CoverProbeDestination(framing: nil),
            sourceFrame: tile, pageFrame: page
        )
    }

    /// What `ZoomAnimator` does at the landing: the card in page pose, parked
    /// full-bleed over the page.
    private static func park(_ flight: ZoomFlight, in host: UIView) {
        flight.poseAsPage(cornerRadius: 55)
        flight.card.frame = host.bounds
        flight.card.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        host.addSubview(flight.card)
    }

    private static func near(_ a: CGRect, _ b: CGRect, _ tolerance: CGFloat = 0.001) -> Bool {
        abs(a.minX - b.minX) < tolerance && abs(a.minY - b.minY) < tolerance
            && abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }

    private static func near(_ a: CGSize, _ b: CGSize, _ tolerance: CGFloat = 0.001) -> Bool {
        abs(a.width - b.width) < tolerance && abs(a.height - b.height) < tolerance
    }

    private static func near(_ a: CGPoint, _ b: CGPoint, _ tolerance: CGFloat = 0.001) -> Bool {
        abs(a.x - b.x) < tolerance && abs(a.y - b.y) < tolerance
    }
}

// MARK: - Stage doubles

private final class CoverProbeSource: NSObject, ZoomTransitionSource {
    private let card: CoverProbeCard
    init(card: CoverProbeCard) { self.card = card }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

private final class CoverProbeDestination: NSObject, ZoomTransitionDestination {
    let framing: ZoomPageFraming?
    private(set) var adopted: UIView?
    init(framing: ZoomPageFraming?) { self.framing = framing }
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? { framing }
    func zoomFlightChrome() -> UIView? { UIView() }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    func zoomAdoptLiveMediaView(_ view: UIView) { adopted = view }
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

private final class CoverProbeCard: UIView, ZoomFlightCard {
    var ownSurface: UIView?
    var nativeSize: CGSize?
    private(set) var appliedCornerRadii: [CGFloat] = []
    private(set) var enteredPageWindow = false
    func zoomCardDidEnterPageWindow() { enteredPageWindow = true }

    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { appliedCornerRadii.append(radius) }
    var zoomLiveMediaSurface: UIView? { ownSurface }
    var zoomLiveMediaNativeSize: CGSize? { nativeSize }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {
        ownSurface?.bounds = CGRect(origin: .zero, size: destinationSize)
    }
}
