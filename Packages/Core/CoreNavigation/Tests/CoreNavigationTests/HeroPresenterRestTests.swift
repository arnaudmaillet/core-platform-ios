import Testing
import TestSupport
@testable import Transitions
@testable import TransitionsTestKit
import UIKit

/// What a close brings back lands with the card (#3206): the presenter's
/// corners on the landing's own curve, and the source told how long it has.
@MainActor
struct HeroPresenterRestTests {
    private static let screenRadius: CGFloat = 55

    /// The corners used to stand until the end and go in one frame there.
    @Test func aTapBackTakesTheDarkCornersHomeWithTheCard() throws {
        let stage = Self.openStage()
        defer { stage.takeDown() }
        let layer = stage.presenter.view.layer
        let leg = try #require(stage.stageTapBack())
        #expect(layer.masksToBounds, "precondition: the presenter wears the screen's corners")
        layer.cornerRadius = Self.screenRadius

        leg.property.startAnimation()
        #expect(layer.cornerRadius == 0, "the corners are not part of the landing")
        #expect(layer.animationKeys()?.contains { $0.hasPrefix("cornerRadius") } == true, "they go in one frame")
        #expect(stage.log.landingDuration == HeroTiming.closeDuration)

        leg.property.stopAnimation(false)
        leg.property.finishAnimation(at: .end)
        #expect(layer.cornerRadius == 0 && !layer.masksToBounds)
    }

    /// Caught in the air and thrown back: the presenter keeps nothing of it.
    @Test func aTapBackTakenBackLeavesThePresenterAsItWas() throws {
        let stage = Self.openStage()
        defer { stage.takeDown() }
        let layer = stage.presenter.view.layer
        let leg = try #require(stage.stageTapBack())
        leg.finish(at: .start)
        #expect(layer.cornerRadius == 0 && !layer.masksToBounds)
    }

    /// Held by a finger, the corners stand; let go to land, they leave with
    /// the card.
    @Test func aGrabTakesThemOnlyOnceItIsLetGo() {
        let stage = Self.openStage()
        defer { stage.takeDown() }
        let layer = stage.presenter.view.layer
        let grab = stage.stageGrab()
        layer.cornerRadius = Self.screenRadius
        let pull = CGPoint(x: 300, y: 0)
        grab.driver?.updateDrag(translation: pull, in: grab.page)
        #expect(layer.cornerRadius == Self.screenRadius)
        #expect(stage.log.landingDuration == nil, "a held card is not on its way home")

        grab.driver?.releaseGrab(translation: pull, velocity: .zero, ended: true, in: grab.page)
        #expect(layer.cornerRadius == 0, "the corners are not part of the landing")
        #expect(stage.log.landingDuration == HeroTiming.closeDuration)
    }

    private static func openStage() -> HeroStage {
        let stage = HeroStage(framed: false)
        stage.adopt(StillSource(place: stage.place))
        #expect(stage.open())
        return stage
    }
}

private final class StillSource: ZoomTransitionSource {
    private let place: CGRect
    init(place: CGRect) { self.place = place }
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect { place }
    var zoomSourceIsOnScreen: Bool { true }
    func makeZoomFlightCard() -> any ZoomFlightCard { Card() }
    func setZoomSourceHidden(_ hidden: Bool) {}

    private final class Card: UIView, ZoomFlightCard {
        var zoomRestingCornerRadius: CGFloat { 12 }
        var zoomRestingChrome: UIView? { nil }
        func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
    }
}
