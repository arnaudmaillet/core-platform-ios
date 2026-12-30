import DesignSystem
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
        #expect(source.zoomFlightMediaTime == 1.5)
        #expect(source.zoomArrivalLiveMediaSurface() === spy.arrival)
        source.zoomArrivalDidCross(0.5)
        #expect(source.zoomTakesPageOfWords)
        #expect(source.zoomOpensOnWords)

        #expect(spy.calls == [
            "surfaceIfReady", "carriesLivePlayer", "depthView", "willStageDismissal", "abandonDismissal", "adopt",
            "landingReady", "flightMediaTime", "arrival", "cross", "takesWords", "opensOnWords",
        ])
    }

    // MARK: - Destination (18 defaulted members)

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
        #expect(destination.zoomGround == .media)
        destination.zoomWearGround(.media)
        destination.zoomSourceTakesWords(true, opensOnWords: true)
        #expect(destination.zoomWordsGround() == .red)
        #expect(destination.setZoomWordsOpacity(0.5))
        destination.animateZoomWords(nil)

        #expect(spy.calls == [
            "kind", "contentReady", "ownsDismissal", "carriesLiveInterface", "concealsTabBar", "mediaRendering",
            "verticalPermitted", "horizontalPermitted", "mirror", "donate",
            "reclaim", "adopt", "willBegin", "startMedia", "willDepart", "prepareForPresentation", "dismissState", "park",
            "framing", "arrival", "cross", "ground", "wearGround",
            "sourceTakesWords", "wordsGround", "wordsOpacity", "animateWords",
        ])
    }

    // MARK: - Flight card (14 defaulted members)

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
        card.setZoomContentBlend(0.5)
        card.setZoomLandingLiveMedia(probe)
        card.prepareZoomLiveMediaForFlight(destinationSize: CGSize(width: 3, height: 4))
        card.fadeInAdoptedLiveMedia(over: 0.1)
        card.zoomLiveMediaDidStall()
        card.zoomSourceShowsUnderCard(true)
        #expect(card.zoomPresentedContentBlend == 0.25)
        #expect(card.zoomRestingOutline == ZoomRestingOutline(exponent: 3))
        card.applyZoomOutline(nil)
        #expect(card.zoomRestingFace == .mark)

        #expect(spy.calls == [
            "isDrawing", "debugState", "nativeSize", "surface", "cover", "contentRect",
            "adoptMirror", "adoptView", "hold", "blend", "landingLive", "prepare",
            "fadeIn", "stalled", "sourceShowsUnder", "presentedBlend", "outline", "applyOutline",
            "restingFace",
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
    var zoomFlightMediaTime: TimeInterval? { calls.append("flightMediaTime"); return 1.5 }
    let arrival = UIView()
    func zoomArrivalLiveMediaSurface() -> UIView? { calls.append("arrival"); return arrival }
    func zoomArrivalDidCross(_ share: CGFloat) { calls.append("cross") }
    var zoomTakesPageOfWords: Bool { calls.append("takesWords"); return true }
    var zoomOpensOnWords: Bool { calls.append("opensOnWords"); return true }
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
    var zoomGround: ScreenGround { calls.append("ground"); return .media }
    func zoomWearGround(_ ground: ScreenGround) { calls.append("wearGround") }
    func zoomSourceTakesWords(_ takes: Bool, opensOnWords: Bool) { calls.append("sourceTakesWords") }
    func zoomWordsGround() -> UIColor? { calls.append("wordsGround"); return .red }
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool { calls.append("wordsOpacity"); return true }
    func animateZoomWords(_ fade: CAKeyframeAnimation?) { calls.append("animateWords") }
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
    func setZoomContentBlend(_ t: CGFloat) { calls.append("blend") }
    var zoomRestingFace: ZoomRestingFace { calls.append("restingFace"); return .mark }
    func setZoomLandingLiveMedia(_ view: UIView) { calls.append("landingLive") }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) { calls.append("prepare") }
    func fadeInAdoptedLiveMedia(over duration: TimeInterval) { calls.append("fadeIn") }
    func zoomLiveMediaDidStall() { calls.append("stalled") }
    func zoomSourceShowsUnderCard(_ shows: Bool) { calls.append("sourceShowsUnder") }
    var zoomPresentedContentBlend: CGFloat? { calls.append("presentedBlend"); return 0.25 }
    var zoomRestingOutline: ZoomRestingOutline? { calls.append("outline"); return ZoomRestingOutline(exponent: 3) }
    func applyZoomOutline(_ corner: ZoomOutlineCorner?) { calls.append("applyOutline") }
}
