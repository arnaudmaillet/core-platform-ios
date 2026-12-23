import DesignSystem
import Testing
import UIKit
@testable import CoreNavigation
@testable import Transitions

/// The ground a hero flies on (#3129): read from the destination and handed
/// to every participant while the flight stages, before it has a frame.
@MainActor
struct HeroGroundTests {
    private let page = CGRect(x: 0, y: 0, width: 402, height: 874)
    private let tile = CGRect(x: 40, y: 300, width: 64, height: 64)

    /// On a present and on a close, the borrowed chrome and the replica have
    /// the destination's ground when the flight comes back, not yet posed.
    @Test(arguments: [true, false], [ScreenGround.media, .content])
    func everyParticipantHasTheGroundBeforeTheFlightStarts(presents: Bool, ground: ScreenGround) throws {
        let destination = PagedDestination(ground: ground)
        let flight = ZoomFlight.build(
            source: PlainSource(), destination: destination, sourceFrame: tile, pageFrame: page, presents: presents
        )
        #expect(destination.worn == [ground], "the bars were told \(destination.worn)")
        #expect(destination.reads == 1, "the ground was read \(destination.reads) times: it may change between two")
        let replica = try #require(flight.chrome)
        #expect(replica.overrideUserInterfaceStyle == ground.chromeStyle)
    }

    /// A light presenter's container does not reach a media page's replica.
    @Test func theReplicaIsDarkOverALightScreen() throws {
        let window = UIWindow(frame: page)
        window.overrideUserInterfaceStyle = .light
        window.isHidden = false
        defer { window.isHidden = true }
        let flight = ZoomFlight.build(
            source: PlainSource(), destination: PagedDestination(ground: .media),
            sourceFrame: tile, pageFrame: page, presents: true
        )
        window.addSubview(flight.card)
        window.layoutIfNeeded()
        #expect(try #require(flight.chrome).traitCollection.userInterfaceStyle == .dark)
        #expect(flight.card.traitCollection.userInterfaceStyle == .light, "the source's end keeps the source's look")
    }

    /// Over a picture, dark whatever the device says; over words, the device's.
    @Test func aGroundsChromeStyle() {
        #expect(ScreenGround.media.chromeStyle == .dark)
        #expect(ScreenGround.content.chromeStyle == .unspecified)
    }

    /// A destination that says nothing flies on the ground its screen
    /// declares, and one that declares none on words.
    @Test func theDefaultIsTheScreensOwnGround() {
        let declared: any ZoomTransitionDestination = DeclaredScreen()
        let silent: any ZoomTransitionDestination = SilentScreen()
        #expect(declared.zoomGround == .media)
        #expect(silent.zoomGround == .content)
    }
}

// MARK: - Doubles

private final class PlainCard: UIView, ZoomFlightCard {
    var zoomRestingCornerRadius: CGFloat { 12 }
    var zoomRestingChrome: UIView? { nil }
    func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
}

private final class PlainSource: NSObject, ZoomTransitionSource {
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { PlainCard() }
    func setZoomSourceHidden(_ hidden: Bool) {}
}

/// A screen whose page stands on `ground`, recording what it is told to wear.
private final class PagedDestination: NSObject, ZoomTransitionDestination {
    private let ground: ScreenGround
    private(set) var reads = 0
    private(set) var worn: [ScreenGround] = []
    init(ground: ScreenGround) { self.ground = ground }

    var zoomGround: ScreenGround {
        reads += 1
        return ground
    }
    func zoomWearGround(_ ground: ScreenGround) { worn.append(ground) }

    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { UIView() }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

private class SilentScreen: UIViewController, ZoomTransitionDestination {
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect { .zero }
    func zoomFlightChrome() -> UIView? { nil }
    func setZoomContentHidden(_ hidden: Bool) {}
    func zoomTransitionDidEnd() {}
    var isReadyForInteractiveDismissal: Bool { true }
    func setContentScrollEnabled(_ enabled: Bool) {}
}

private final class DeclaredScreen: SilentScreen, GroundedScreen {
    var ground: ScreenGround { .media }
}
