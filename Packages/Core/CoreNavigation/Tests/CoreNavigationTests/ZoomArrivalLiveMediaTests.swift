import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// ONE capability, both legs (#2926): the end a flight lands on shows its own
/// moving picture on the card, under the departure's blend — the source on a
/// dismissal, the destination on a present — and the other end is never asked.
@MainActor
struct ZoomArrivalLiveMediaTests {
    private let sourceFrame = CGRect(x: 40, y: 200, width: 56, height: 56)
    private let pageFrame = CGRect(x: 0, y: 0, width: 402, height: 874)

    private func build(_ source: ArrivalSource, _ page: ArrivalPage, presents: Bool) -> ZoomFlight {
        ZoomFlight.build(
            source: source, destination: page, sourceFrame: sourceFrame, pageFrame: pageFrame, presents: presents
        )
    }

    @Test func aDismissalLandsOnTheSourcesLivePictureUnderTheBlend() {
        let source = ArrivalSource(), page = ArrivalPage()
        _ = build(source, page, presents: false)
        #expect(source.asked == 1 && page.asked == 0, "the end the close leaves was asked for the arrival")
        #expect(source.card.landing === source.surface, "the card's rising operand is not the face's live picture")
        #expect(source.card.adopted == nil)
    }

    @Test func aPresentLandsOnThePagesLivePictureAsTheCardsMedia() {
        let source = ArrivalSource(), page = ArrivalPage()
        _ = build(source, page, presents: true)
        #expect(page.asked == 1 && source.asked == 0, "the end the open leaves was asked for the arrival")
        #expect(source.card.adopted === page.surface, "the card does not carry the page's live picture")
        #expect(source.card.landing == nil)
    }

    /// A card that flies a player already (a grid tile's clip) IS the
    /// arrival's picture: the page is not asked for another.
    @Test func aPresentFlyingAPlayerAsksNothing() {
        let source = ArrivalSource(), page = ArrivalPage()
        source.card.ownSurface = UIView()
        _ = build(source, page, presents: true)
        #expect(page.asked == 0)
    }

    /// A card that draws no blend would show the arrival whole from take-off.
    @Test func aCardWithoutABlendAsksNothing() {
        let source = ArrivalSource(), page = ArrivalPage()
        source.card.drawsBlend = false
        _ = build(source, page, presents: true)
        _ = build(source, page, presents: false)
        #expect(page.asked == 0 && source.asked == 0)
    }

    /// The share at the arrival is the blend read from the leg's side.
    @Test func theShareFollowsTheBlendOnBothLegs() {
        #expect(ZoomArrivalLiveMedia.arrivalShare(blend: 0.25, presents: false) == 0.25)
        #expect(ZoomArrivalLiveMedia.arrivalShare(blend: 0.25, presents: true) == 0.75)
        #expect(ZoomArrivalLiveMedia.arrivalShare(blend: 1.4, presents: true) == 0)
    }
}

private final class ArrivalCard: UIView, ZoomFlightCard {
    var ownSurface: UIView?
    var drawsBlend = true
    var zoomPresentedContentBlend: CGFloat? { drawsBlend ? 1 : nil }
    private(set) var adopted: UIView?
    private(set) var landing: UIView?
    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}
    var zoomLiveMediaSurface: UIView? { adopted ?? ownSurface }
    func adoptZoomLiveMediaView(_ view: UIView) { adopted = view }
    func setZoomLandingLiveMedia(_ view: UIView) { landing = view }
}

private final class ArrivalSource: ZoomTransitionSource {
    let card = ArrivalCard()
    let surface = UIView()
    private(set) var asked = 0
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { card }
    func setZoomSourceHidden(_ hidden: Bool) {}
    func zoomArrivalLiveMediaSurface() -> UIView? {
        asked += 1
        return surface
    }
}

private final class ArrivalPage: UIViewController, ZoomTransitionDestination {
    let surface = UIView()
    private(set) var asked = 0
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
    func zoomArrivalLiveMediaSurface() -> UIView? {
        asked += 1
        return surface
    }
}
