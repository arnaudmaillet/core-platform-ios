import CoreGraphics
import CoreLocation
import QuartzCore
import Testing
import Transitions
import UIKit
@testable import Maps

/// What stands round a face comes back as its twin lands, not after (#3206).
@MainActor
struct MapFaceReturnTests {
    @Test func itRunsOverTheLandingAndNoLonger() {
        let landing = MapFaceReturn(id: "p", start: 10, duration: 0.22)
        #expect(landing.progress(at: 9) == 0)
        #expect(abs(landing.progress(at: 10.11) - 0.5) < 1e-9)
        #expect(landing.progress(at: 10.22) >= 1 - 1e-9 && landing.progress(at: 12) == 1)
        #expect(landing.share(at: 10.055) < 0.25, "eased out of nothing")
        #expect(abs(landing.share(at: 10.11) - 0.5) < 1e-9)
        #expect(MapFaceReturn(id: "p", start: 10, duration: 0).share(at: 10) == 1)
    }

    /// The name and the halo, on the scene that draws them. A landing far
    /// longer than any test: its share is read, no clock is waited for.
    @Test func theNameAndTheHaloComeBackUnderTheTwin() async throws {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(posts: [], centre: home, zoom: 13)
        let pins = MapLoadRig.field("home", around: home, zoom: 13, rows: 1, columns: 1)
        rig.addFaces(pins)
        let face = try #require(pins.first).postID.rawValue
        #expect(await rig.rest())
        rig.scene.setHaloFace(face)
        rig.scene.placeLabels.show([MapPlaceLabels.Label(
            place: "place", face: face, art: MapPlaceLabelArt(name: "Place", isDark: false, fontSize: 13, scale: 3)
        )])
        #expect(await rig.rest())
        #expect(rig.frame().placeNames.first?.opacity == 1, "precondition: the name is at rest")
        #expect(rig.scene.haloFade.progress == 1, "precondition: the halo is at rest")

        // Lifted off: neither.
        rig.scene.setState(MapboxMarkerFeature.concealedKey, true, for: face, applied: nil)
        rig.scene.haloFade.restart()
        #expect(rig.frame().placeNames.isEmpty)
        #expect(rig.scene.haloFade.progress == 0)

        // Halfway home: half of each, the face itself still hidden.
        let now = CACurrentMediaTime()
        rig.scene.setLanding(MapFaceReturn(id: face, start: now - 5_000, duration: 10_000))
        let halfway = rig.frame()
        #expect(abs((halfway.placeNames.first?.opacity ?? 0) - 0.5) < 0.01)
        #expect(rig.scene.haloFade.progress >= 0.5)
        #expect(rig.scene.model.records[face]?.isConcealed == true)

        // Landed: both at rest, before the face is even shown.
        rig.scene.setLanding(MapFaceReturn(id: face, start: now - 5_000, duration: 0.22))
        #expect(rig.frame().placeNames.first?.opacity == 1)
        #expect(rig.scene.haloFade.progress == 1)
        rig.scene.setState(MapboxMarkerFeature.concealedKey, false, for: face, applied: nil)
        #expect(rig.frame().placeNames.first?.opacity == 1)
        #expect(rig.scene.landing == nil, "a landing over still asks for frames")
    }

    /// The close thrown back: the face is hidden again, and so is the rest.
    @Test func aLandingAbandonedTakesThemAway() async throws {
        let home = MapLoadJourney.home
        let rig = try MapLoadRig(posts: [], centre: home, zoom: 13)
        let pins = MapLoadRig.field("home", around: home, zoom: 13, rows: 1, columns: 1)
        rig.addFaces(pins)
        let face = try #require(pins.first).postID.rawValue
        #expect(await rig.rest())
        rig.scene.setHaloFace(face)
        rig.scene.setState(MapboxMarkerFeature.concealedKey, true, for: face, applied: nil)
        rig.scene.setLanding(MapFaceReturn(id: face, start: CACurrentMediaTime(), duration: 10_000))
        #expect(rig.scene.haloIsShown)

        rig.scene.setState(MapboxMarkerFeature.concealedKey, true, for: face, applied: nil)

        #expect(rig.scene.landing == nil && !rig.scene.haloIsShown)
    }

    // MARK: - The badge under the held twin

    /// A hole where the badge is, whether the twin wears an outline's mask or
    /// none, and the rest of the twin as it was. Read off the mask: a window
    /// with no scene draws no snapshot.
    @Test(arguments: [true, false]) func theTwinMakesRoomForTheBadge(masked: Bool) throws {
        let twin = UIView(frame: CGRect(x: 10, y: 10, width: 80, height: 80))
        if masked { ZoomOutlineLayers.mask(twin, corner: ZoomOutlineCorner(radius: 20, exponent: 4)) }
        let outline = twin.mask
        try #require((outline != nil) == masked, "precondition")

        MapFaceReturn.cut(twin, round: CGPoint(x: 40, y: 72), radius: 12)

        #expect(twin.mask === outline, "the twin lost its outline")
        let shown = try Self.shown((outline ?? twin).layer)
        #expect(!shown(40, 72) && !shown(40, 61), "the twin still covers the badge")
        #expect(shown(40, 59) && shown(40, 30) && shown(10, 50), "the hole is larger than the badge")
    }

    /// A page window's card holds the twin's picture between a ground and a rim
    /// of its own: the hole goes through all of it.
    @Test func theHoleGoesThroughTheWholeFlyingCard() throws {
        let card = FlyingCard(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        let twin = UIView(frame: CGRect(x: 10, y: 10, width: 80, height: 80))
        card.addSubview(twin)

        MapFaceReturn.cut(twin, round: CGPoint(x: 40, y: 72), radius: 12)

        #expect(twin.layer.mask == nil, "only the picture inside was cut")
        let shown = try Self.shown(card.layer)
        #expect(!shown(50, 82) && shown(50, 69) && shown(50, 40))
    }

    /// Told once, by the next frame drawn.
    @Test func theRoomIsMadeByTheNextFrameDrawn() throws {
        let rig = try MapLoadRig(posts: [], centre: MapLoadJourney.home, zoom: 13)
        var told = 0
        rig.scene.onceDrawn = { told += 1 }
        #expect(told == 0)
        rig.drawOnly()
        rig.drawOnly()
        #expect(told == 1)
    }

    /// Whether a point of `layer` is still drawn through the hole's mask.
    private static func shown(_ layer: CALayer) throws -> (CGFloat, CGFloat) -> Bool {
        let hole = try #require(layer.mask as? CAShapeLayer, "nothing was cut")
        let path = try #require(hole.path)
        try #require(hole.fillRule == .evenOdd)
        return { path.contains(CGPoint(x: $0, y: $1), using: .evenOdd) }
    }

    private final class FlyingCard: UIView, ZoomFlightCard {
        var zoomRestingCornerRadius: CGFloat { 12 }
        var zoomRestingChrome: UIView? { nil }
        func setZoomCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }
    }
}
