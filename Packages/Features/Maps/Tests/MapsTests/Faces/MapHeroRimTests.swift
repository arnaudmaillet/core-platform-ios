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

    /// Out over 120 ms as the face lifts off, back over 450 ms once it is
    /// down (#2805: progressively, not at once), eased; still at either end.
    @Test func theHaloFadesOutAndBackIn() {
        var fade = MapFaceHaloFade()
        #expect(fade.value == 1 && !fade.isMoving(shown: true))
        fade.step(shown: false, elapsed: 0.06)
        #expect(abs(fade.progress - 0.5) < 1e-6 && abs(fade.value - 0.5) < 1e-6 && fade.isMoving(shown: false))
        fade.step(shown: false, elapsed: 0.1)
        #expect(fade.value == 0 && !fade.isMoving(shown: false))
        fade.step(shown: true, elapsed: 0.09)
        #expect(abs(fade.progress - 0.09 / 0.45) < 1e-5, "back at the pace it should")
        #expect(fade.value < fade.progress, "the way back starts eased")
        for _ in 0..<10 { fade.step(shown: true, elapsed: 0.05) }
        #expect(fade.value == 1)
        fade.step(shown: true, elapsed: -1)
        #expect(fade.value == 1)
    }

    /// The first frame after a post covered the map for seconds is one
    /// frame's step, not the whole visit (#2805: the halo popped back).
    @Test func aLongPauseIsOneFramesStep() {
        var fade = MapFaceHaloFade()
        fade.step(shown: false, elapsed: 0.1)
        fade.step(shown: false, elapsed: 0.1)
        #expect(fade.progress == 0)
        fade.step(shown: true, elapsed: 8)
        #expect(abs(fade.progress - Float(MapFaceHaloFade.maxStep / MapFaceHaloFade.fadeIn)) < 1e-5)
        #expect(fade.value < 0.2, "the halo came back at once")
    }

    /// A hidden face is culled; its halo fades out in the halo's own pass
    /// (#2792: one halo component), at its place, by the fade's value.
    @Test func aHiddenFacesHaloFadesInTheHalosPass() {
        let source = MapFacesShaders.source
        #expect(source.contains("if ((f.flags & 1u) != 0u || alpha <= 0.002 || radiusPt <= 0.05) {"))
        #expect(!source.contains("haloOnly"), "the face still draws a halo of its own")
        let face = MapHaloShape(centre: CGPoint(x: 50, y: 60), outlineRadius: 30, visibleRadius: 30, corner: 1,
                                cuts: false)
        let resting = MapHaloHandoffUniforms.resting(
            on: face, level: 0.4, brightness: 0.25, viewSize: CGSize(width: 400, height: 800)
        )
        #expect(resting.view.z == 0.25 && resting.view.w == 0.4)
    }
}
