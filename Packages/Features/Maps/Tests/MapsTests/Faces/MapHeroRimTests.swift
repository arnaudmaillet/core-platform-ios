import Testing
import Transitions
import UIKit
@testable import Maps

/// The hero off a map face keeps the face's rim (#2773): the twin wears the
/// faces' renderer's colour and width — never `.systemBackground` resolved
/// in the dark page — hands it to the page window's edge, and the pressed
/// face dims its picture instead of turning its rim dark; the halo fades out
/// as the face lifts off and back once it is down.
@MainActor
struct MapHeroRimTests {
    // MARK: - The twin's ring

    /// The twin's ring is exactly what it is handed, in a dark page too, and
    /// it is the rim a page window draws.
    @Test func theTwinWearsTheRimItIsHanded() throws {
        let card = PinCardView()
        card.overrideUserInterfaceStyle = .dark
        card.wearRing(color: .white, width: 1.5)
        let rim = try #require(card.zoomRestingRim)
        #expect(rim.color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .dark)) == .white)
        #expect(rim.width == 1.5)
        #expect(card.ringView.layer.borderColor == UIColor.white.cgColor)
        #expect(card.ringView.layer.borderWidth == 1.5)
    }

    /// In a page window the window draws the rim; the card's own goes off and
    /// stays off.
    @Test func inAPageWindowTheCardsOwnRingGoesOff() {
        let card = PinCardView()
        card.wearRing(color: .white, width: 1.5)
        #expect(!card.ringView.isHidden)
        card.zoomCardDidEnterPageWindow()
        #expect(card.ringView.isHidden && card.ridesPageWindow)
    }

    /// The faces' rim as a colour: white on the light map, the renderer's
    /// near-black on the dark one.
    @Test func theFacesRimReadsAsTheRenderersColour() {
        let light = MapboxCanvas.color(ofRim: MapFacesRenderer.rim(dark: false))
        #expect(light.cgColor.components?.prefix(3).allSatisfy { $0 == 1 } == true)
        let dark = MapboxCanvas.color(ofRim: MapFacesRenderer.rim(dark: true))
        let components = dark.cgColor.components ?? []
        #expect(components.count >= 3 && abs(components[0] - 0.11) < 1e-6 && abs(components[2] - 0.13) < 1e-6)
    }

    // MARK: - The press

    /// A pressed face's rim keeps its colour (it was inverted — a tap flashed
    /// it black); its picture dims.
    @Test func aPressedFaceDimsItsPictureNotItsRim() {
        let source = MapFacesShaders.source
        #expect(!source.contains("float3(1.0) - u.rim.rgb"), "the pressed rim is inverted again")
        #expect(source.contains("float3 tint = u.rim.rgb;"))
        #expect(source.contains("picture *= kPressedDim"))
        #expect(MapFaceInstance.pressedDim > 0.6 && MapFaceInstance.pressedDim < 1)
    }

    // MARK: - The halo's fade

    /// Out over 120 ms as the face lifts off, back over 120 ms once it is
    /// down; still at either end.
    @Test func theHaloFadesOutAndBackIn() {
        var fade = MapFaceHaloFade()
        #expect(fade.value == 1 && !fade.isMoving(shown: true))
        fade.step(shown: false, elapsed: 0.06)
        #expect(abs(fade.value - 0.5) < 1e-6 && fade.isMoving(shown: false))
        fade.step(shown: false, elapsed: 0.1)
        #expect(fade.value == 0 && !fade.isMoving(shown: false))
        fade.step(shown: true, elapsed: 0.03)
        #expect(abs(fade.value - 0.25) < 1e-6)
        fade.step(shown: true, elapsed: 1)
        #expect(fade.value == 1)
        fade.step(shown: true, elapsed: -1)
        #expect(fade.value == 1)
    }

    /// The shader keeps a hidden face only for its halo, faded by the
    /// uniform, and draws nothing else of it.
    @Test func aHiddenFaceDrawsItsHaloAloneWhileItFades() {
        let source = MapFacesShaders.source
        #expect(source.contains("bool haloOnly = (f.flags & 1u) != 0u && (f.flags & 32u) != 0u && u.halo.y > 0.002;"))
        #expect(source.contains("if ((in.flags & 1u) != 0u) { return halo * in.alpha; }"))
        #expect(source.contains("* (1.0 - in.dotMix) * u.halo.y"))
    }
}
