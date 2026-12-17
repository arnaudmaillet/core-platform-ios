import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// Every defaulted member of the three hero protocols, observed THROUGH the
/// existential a conformer is actually held as.
///
/// ⚠️ Why this suite exists: a protocol-extension method with no requirement
/// behind it dispatches STATICALLY — every conformer's override is invisible
/// through `any P` and the default is the only answer anyone ever gets. That
/// exact trap shipped once: `zoomLiveMediaSurfaceIfReady` was an extension
/// member, the mid-flight retry held `any ZoomTransitionSource`, and the
/// grid's override was never called — the retry ran, reported itself asking,
/// and adopted nothing, indistinguishable from "no player was ready".
///
/// The machinery holds BOTH sides as existentials everywhere (`ZoomAnimator`,
/// the grab driver, `ZoomLiveMediaRetry`, `ZoomFlight.build`), so every
/// member here must stay a REQUIREMENT declared in the protocol body. Adding
/// a defaulted extension member without its requirement will not fail this
/// suite by name — add the new member to the spy below when you add it to the
/// protocol; that is the maintenance contract this file buys.
@MainActor
struct ZoomExistentialDispatchTests {
    // MARK: - Source (defaulted members)

    @Test func everyDefaultedSourceMemberDispatchesDynamically() {
        let spy = SpySource()
        let source: any ZoomTransitionSource = spy
        let probe = UIView()

        #expect(source.zoomLiveMediaSurfaceIfReady() === spy.readySurface)
        #expect(source.zoomFlightCarriesLivePlayer == false)
        #expect(source.zoomPresenterDepthView === spy.depthView)
        source.zoomSourceWillStageDismissal()
        source.zoomSourceDidAbandonDismissal()
        source.zoomAdoptLiveMediaView(probe)
        #expect(source.zoomLandingMediaIsReady == false)
        source.zoomFinalizeLanding()
        #expect(source.zoomLandingAcceptsHero == false)
        #expect(source.zoomLandingReceivesWords == true)
        #expect(source.zoomFlightMediaTime == 1.5)
        #expect(source.zoomArrivalLiveMediaSurface() === spy.arrival)
        source.zoomArrivalDidCross(0.5)

        #expect(spy.calls == [
            "surfaceIfReady", "carriesLivePlayer", "depthView", "willStageDismissal", "abandonDismissal", "adopt",
            "landingReady", "finalizeLanding",
            "landingAcceptsHero", "landingReceivesWords", "flightMediaTime", "arrival", "cross",
        ])
    }

    // MARK: - Destination (16 defaulted members)

    @Test func everyDefaultedDestinationMemberDispatchesDynamically() {
        let spy = SpyDestination()
        let destination: any ZoomTransitionDestination = spy
        let probe = UIView()

        #expect(destination.zoomDismissalKind == .card)
        #expect(destination.zoomDestinationContentIsReady == false)
        #expect(destination.zoomOwnsInteractiveDismissal == false)
        #expect(destination.zoomGrabCarriesLiveInterface)
        #expect(destination.concealsAppTabBar == false)
        #expect(destination.zoomDestinationMediaIsRendering == false)
        #expect(destination.zoomVerticalDismissalPermitted(at: .zero, in: probe) == false)
        #expect(destination.zoomHorizontalDismissalPermitted(at: .zero, in: probe) == false)
        #expect(destination.zoomMirrorLiveMedia(onto: probe))
        #expect(destination.zoomDonateLiveMediaView() === spy.donation)
        destination.zoomReclaimLiveMediaView(probe)
        destination.zoomAdoptLiveMediaView(probe)
        destination.zoomTransitionWillBegin(flyingLivePlayer: true)
        destination.zoomTransitionWillStartMedia(at: 1)
        destination.zoomTransitionWillDepart()
        destination.zoomPrepareForPresentation(in: .zero)
        destination.setZoomDismissState(ZoomDismissState(
            progress: 0.5, card: .zero, cornerRadius: 1, isSettling: false
        ))
        #expect(destination.zoomParkLiveMediaForHandoff())
        #expect(destination.zoomPageFraming(sourcePicture: nil)?.mediaAspect == spy.framingAspect)
        #expect(destination.zoomArrivalLiveMediaSurface() === spy.arrival)
        destination.zoomArrivalDidCross(0.5)

        #expect(spy.calls == [
            "kind", "contentReady", "ownsDismissal", "carriesLiveInterface", "concealsTabBar", "mediaRendering",
            "verticalPermitted", "horizontalPermitted", "mirror", "donate",
            "reclaim", "adopt", "willBegin", "startMedia", "willDepart", "prepareForPresentation", "dismissState", "park",
            "framing", "arrival", "cross",
        ])
    }

    // MARK: - Flight card, window and content (every defaulted member)

    @Test func everyDefaultedFlightCardMemberDispatchesDynamically() {
        let spy = SpyCard()
        let card: any ZoomFlightCard = spy
        let probe = UIView()

        #expect(card.zoomLiveMediaIsDrawing == false)
        #expect(card.zoomLiveMediaDebugState == "spy-state")
        #expect(card.zoomLiveMediaNativeSize == CGSize(width: 16, height: 9))
        #expect(card.zoomLiveMediaSurface === spy.surface)
        #expect(card.zoomCoverSurface === spy.cover)
        #expect(card.zoomLiveMediaContentRect == CGRect(x: 1, y: 2, width: 3, height: 4))
        card.adoptZoomLiveMedia { _ in true }
        card.adoptZoomLiveMediaView(probe)
        card.holdAdoptedLiveMediaUntilLanding()
        #expect(card.zoomLiveMediaTracksCardBounds)
        card.setZoomContentBlend(0.5)
        card.setZoomLandingLiveMedia(probe)
        card.prepareZoomLiveMediaForFlight(destinationSize: CGSize(width: 3, height: 4))
        card.applyZoomRestingShadow(to: CALayer())
        card.fadeInAdoptedLiveMedia(over: 0.1)
        card.zoomLiveMediaDidStall()
        #expect(card.zoomPresentedContentBlend == 0.25)
        #expect(card.zoomRestingOutline == ZoomRestingOutline(exponent: 3))
        card.applyZoomOutline(nil, size: .zero)
        // The hero's two roles (#2984), through the card AND through each
        // role's own existential: the flight holds the content as either.
        #expect(card.zoomContentRelation == .sameLayout)
        card.applyZoomContentPose(ZoomContentPose(relation: .sameLayout, tileShare: 1, windowSize: .zero))
        #expect(card.zoomWindowContent === spy.windowContent)
        let content: any ZoomFlightContent = spy
        #expect(content.zoomContentRelation == .sameLayout)
        content.setZoomContentBlend(0.5)
        let window: any ZoomFlightWindow = spy
        #expect(window.zoomWindowContent === spy.windowContent)
        window.applyZoomOutline(nil, size: .zero)

        #expect(spy.calls == [
            "isDrawing", "debugState", "nativeSize", "surface", "cover", "contentRect",
            "adoptMirror", "adoptView", "hold", "tracksBounds", "blend", "landingLive", "prepare",
            "applyShadow", "fadeIn", "stalled", "presentedBlend", "outline", "applyOutline",
            "relation", "contentPose", "windowContent",
            "relation", "blend", "windowContent", "applyOutline",
        ])
    }
}

// MARK: - Spies (override EVERY defaulted member with a non-default answer)

private final class SpySource: NSObject, ZoomTransitionSource {
    private(set) var calls: [String] = []
    let readySurface = UIView()
    let depthView = UIView()

    // Required members.
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { SpyCard() }
    func setZoomSourceHidden(_ hidden: Bool) {}

    // Defaulted members, all overridden with observable answers.
    func zoomLiveMediaSurfaceIfReady() -> UIView? { calls.append("surfaceIfReady"); return readySurface }
    var zoomFlightCarriesLivePlayer: Bool { calls.append("carriesLivePlayer"); return false }
    var zoomPresenterDepthView: UIView? { calls.append("depthView"); return depthView }
    func zoomSourceWillStageDismissal() { calls.append("willStageDismissal") }
    func zoomSourceDidAbandonDismissal() { calls.append("abandonDismissal") }
    func zoomAdoptLiveMediaView(_ view: UIView) { calls.append("adopt") }
    var zoomLandingMediaIsReady: Bool { calls.append("landingReady"); return false }
    func zoomFinalizeLanding() { calls.append("finalizeLanding") }
    var zoomLandingAcceptsHero: Bool { calls.append("landingAcceptsHero"); return false }
    var zoomLandingReceivesWords: Bool { calls.append("landingReceivesWords"); return true }
    var zoomFlightMediaTime: TimeInterval? { calls.append("flightMediaTime"); return 1.5 }
    let arrival = UIView()
    func zoomArrivalLiveMediaSurface() -> UIView? { calls.append("arrival"); return arrival }
    func zoomArrivalDidCross(_ share: CGFloat) { calls.append("cross") }
}

private final class SpyDestination: NSObject, ZoomTransitionDestination {
    private(set) var calls: [String] = []
    let donation = UIView()

    // Required members.
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}

    // Defaulted members, all overridden with observable answers.
    var zoomDismissalKind: ZoomDismissalKind { calls.append("kind"); return .card }
    var zoomDestinationContentIsReady: Bool { calls.append("contentReady"); return false }
    var zoomOwnsInteractiveDismissal: Bool { calls.append("ownsDismissal"); return false }
    var zoomGrabCarriesLiveInterface: Bool { calls.append("carriesLiveInterface"); return true }
    var concealsAppTabBar: Bool { calls.append("concealsTabBar"); return false }
    var zoomDestinationMediaIsRendering: Bool { calls.append("mediaRendering"); return false }
    func zoomVerticalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool {
        calls.append("verticalPermitted"); return false
    }
    func zoomHorizontalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool {
        calls.append("horizontalPermitted"); return false
    }
    func zoomMirrorLiveMedia(onto surface: UIView) -> Bool { calls.append("mirror"); return true }
    func zoomDonateLiveMediaView() -> UIView? { calls.append("donate"); return donation }
    func zoomReclaimLiveMediaView(_ view: UIView) { calls.append("reclaim") }
    func zoomAdoptLiveMediaView(_ view: UIView) { calls.append("adopt") }
    func zoomTransitionWillBegin(flyingLivePlayer: Bool) { calls.append("willBegin") }
    func zoomTransitionWillStartMedia(at seconds: TimeInterval) { calls.append("startMedia") }
    func zoomTransitionWillDepart() { calls.append("willDepart") }
    func zoomPrepareForPresentation(in bounds: CGRect) { calls.append("prepareForPresentation") }
    func setZoomDismissState(_ state: ZoomDismissState) { calls.append("dismissState") }
    func zoomParkLiveMediaForHandoff() -> Bool { calls.append("park"); return true }
    let arrival = UIView()
    func zoomArrivalLiveMediaSurface() -> UIView? { calls.append("arrival"); return arrival }
    func zoomArrivalDidCross(_ share: CGFloat) { calls.append("cross") }
    let framingAspect = CGSize(width: 4, height: 5)
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? {
        calls.append("framing"); return ZoomPageFraming(mediaAspect: framingAspect, backdrop: .black)
    }
}

private final class SpyCard: UIView, ZoomFlightCard {
    private(set) var calls: [String] = []
    let surface = UIView()
    let cover = UIView()

    // Required members.
    var zoomRestingCornerRadius: CGFloat { 10 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) {}

    // Defaulted members, all overridden with observable answers.
    var zoomLiveMediaIsDrawing: Bool { calls.append("isDrawing"); return false }
    var zoomLiveMediaDebugState: String { calls.append("debugState"); return "spy-state" }
    var zoomLiveMediaNativeSize: CGSize? { calls.append("nativeSize"); return CGSize(width: 16, height: 9) }
    var zoomLiveMediaSurface: UIView? { calls.append("surface"); return surface }
    var zoomCoverSurface: UIView? { calls.append("cover"); return cover }
    var zoomLiveMediaContentRect: CGRect? {
        calls.append("contentRect"); return CGRect(x: 1, y: 2, width: 3, height: 4)
    }
    func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool) { calls.append("adoptMirror") }
    func adoptZoomLiveMediaView(_ view: UIView) { calls.append("adoptView") }
    func holdAdoptedLiveMediaUntilLanding() { calls.append("hold") }
    var zoomLiveMediaTracksCardBounds: Bool { calls.append("tracksBounds"); return true }
    func setZoomContentBlend(_ t: CGFloat) { calls.append("blend") }
    func setZoomLandingLiveMedia(_ view: UIView) { calls.append("landingLive") }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) { calls.append("prepare") }
    func applyZoomRestingShadow(to layer: CALayer) { calls.append("applyShadow") }
    func fadeInAdoptedLiveMedia(over duration: TimeInterval) { calls.append("fadeIn") }
    func zoomLiveMediaDidStall() { calls.append("stalled") }
    var zoomPresentedContentBlend: CGFloat? { calls.append("presentedBlend"); return 0.25 }
    var zoomRestingOutline: ZoomRestingOutline? { calls.append("outline"); return ZoomRestingOutline(exponent: 3) }
    func applyZoomOutline(_ path: CGPath?, size: CGSize) { calls.append("applyOutline") }
    var zoomContentRelation: ZoomContentRelation { calls.append("relation"); return .sameLayout }
    func applyZoomContentPose(_ pose: ZoomContentPose) { calls.append("contentPose") }
    let windowContent = SpyContent()
    var zoomWindowContent: any ZoomFlightContent { calls.append("windowContent"); return windowContent }
}

/// A content with every member defaulted: what the spy card's window holds.
private final class SpyContent: UIView, ZoomFlightContent {}
