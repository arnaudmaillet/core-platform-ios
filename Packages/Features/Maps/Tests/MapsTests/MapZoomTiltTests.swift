import CoreGraphics
import Foundation
import LaunchArguments
import Testing
import UIKit
@testable import Maps

// The tilt that follows the zoom (#2668, part 2, `-map-zoom-tilt`): the
// curve, the one rule every camera move goes through, the 3D buildings with
// the tilt, the flag, and the edge zoom's bubble naming the angle. None of it
// needs a Mapbox map: the rule drives a stand-in camera.

struct MapZoomTiltCurveTests {
    @Test(arguments: [0.0, 1.5, 6, 10.5, 13, 13.5])
    func theMapIsFlatDownToNeighbourhood(zoom: Double) {
        #expect(MapZoomTilt.pitch(atZoom: zoom) == 0)
    }

    @Test(arguments: [16.5, 17, 19, 22])
    func itIsFortyFiveDegreesFromStreetOn(zoom: Double) {
        #expect(MapZoomTilt.pitch(atZoom: zoom) == 45)
    }

    /// A smooth curve with no step: it only rises, never faster than 22.5°
    /// a level (smoothstep's steepest, mid-way), and it leaves 0 and reaches
    /// 45 with no kink (its slope is 0 at both ends).
    @Test func betweenThemItRisesSmoothlyWithNoStep() {
        let step = 0.001
        var zoom = 12.0
        var last = MapZoomTilt.pitch(atZoom: zoom)
        var steepest = 0.0
        while zoom < 18 {
            zoom += step
            let pitch = MapZoomTilt.pitch(atZoom: zoom)
            #expect(pitch >= last)
            steepest = max(steepest, (pitch - last) / step)
            last = pitch
        }
        #expect(steepest <= 22.5 + 1e-6)
        #expect(steepest > 22)
        // No kink at either end: the first and last hundredth of a level move
        // the pitch by under a hundredth of a degree.
        #expect(MapZoomTilt.pitch(atZoom: 13.51) < 0.01)
        #expect(45 - MapZoomTilt.pitch(atZoom: 16.49) < 0.01)
        #expect(abs(MapZoomTilt.pitch(atZoom: 15) - 22.5) < 1e-9)
        #expect(MapZoomTilt.pitch(atZoom: .nan) == 0)
    }

    /// Flat is exactly flat; elsewhere Mapbox's read-back (45° reads as
    /// 44.992°, through a float in radians) is left alone.
    @Test func theCorrectionLaysItExactlyFlatAndIgnoresMapboxsRounding() {
        #expect(MapZoomTilt.correction(zoom: 12, pitch: 0.03) == 0)
        #expect(MapZoomTilt.correction(zoom: 12, pitch: 0) == nil)
        #expect(MapZoomTilt.correction(zoom: 16.5, pitch: 44.992) == nil)
        #expect(MapZoomTilt.correction(zoom: 16.5, pitch: 30) == 45)
    }

    @Test func theBuildingsShowOnlyWhileTilted() {
        #expect(!MapZoomTilt.showsObjects(pitch: MapZoomTilt.pitch(atZoom: 13.5)))
        #expect(!MapZoomTilt.showsObjects(pitch: 0))
        #expect(MapZoomTilt.showsObjects(pitch: MapZoomTilt.pitch(atZoom: 15)))
        #expect(MapZoomTilt.showsObjects(pitch: MapZoomTilt.pitch(atZoom: 16.5)))
    }
}

/// A camera as Mapbox moves it: a gesture or an animation sets the zoom (an
/// animation with a pitch of its own when given one), then the camera-changed
/// signal reaches the rule — synchronously, from inside the set, as the worst
/// case: the rule's own set signals again.
@MainActor
private final class FakeTiltCamera: MapZoomTiltCamera {
    var tiltZoom: Double
    var tiltPitch: Double
    var driver: MapZoomTiltDriver?
    private(set) var pitchSets: [(pitch: Double, anchor: CGPoint?)] = []
    private(set) var objects: [Bool] = []

    init(zoom: Double, pitch: Double = 0) {
        tiltZoom = zoom
        tiltPitch = pitch
    }

    func setTiltPitch(_ pitch: Double, anchor: CGPoint?) {
        pitchSets.append((pitch, anchor))
        tiltPitch = pitch
        driver?.cameraChanged(anchor: anchor)
    }

    func setTiltObjects(_ shown: Bool) { objects.append(shown) }

    /// A pinch's frame: the zoom about the fingers.
    func pinch(to zoom: Double, fingers: CGPoint) {
        tiltZoom = zoom
        driver?.cameraChanged(anchor: fingers)
    }

    /// The edge zoom's frame: the zoom and its pitch in one set.
    func edgeZoom(to zoom: Double) {
        tiltZoom = zoom
        tiltPitch = MapZoomTilt.pitch(atZoom: zoom)
        driver?.cameraChanged()
    }

    /// An animation's frame (a fly, an ease, a cluster opening): the zoom
    /// along its path, and — had it been given one — a pitch on its own clock.
    func animationFrame(zoom: Double, ownPitch: Double?) {
        tiltZoom = zoom
        if let ownPitch { tiltPitch = ownPitch }
        driver?.cameraChanged()
    }

    static func driven(zoom: Double, pitch: Double = 0) -> FakeTiltCamera {
        let camera = FakeTiltCamera(zoom: zoom, pitch: pitch)
        camera.driver = MapZoomTiltDriver(camera: camera)
        return camera
    }
}

@MainActor
struct MapZoomTiltRuleTests {
    private let fingers = CGPoint(x: 140, y: 520)

    /// ONE RULE: at a given zoom the map has the same tilt whatever brought it
    /// there — a pinch, the edge zoom, a flight.
    @Test func aPinchTheEdgeZoomAndAFlightLandOnTheSameTilt() {
        let target = 15.6
        let pinched = FakeTiltCamera.driven(zoom: 10.5)
        for zoom in stride(from: 10.5, through: target, by: 0.05) { pinched.pinch(to: zoom, fingers: fingers) }
        pinched.pinch(to: target, fingers: fingers)
        let edged = FakeTiltCamera.driven(zoom: 10.5)
        for zoom in stride(from: 10.5, through: target, by: 0.025) { edged.edgeZoom(to: zoom) }
        edged.edgeZoom(to: target)
        let flown = FakeTiltCamera.driven(zoom: 12)
        // A flight out and back in: out to 9, then in to the target.
        let path = stride(from: 12.0, through: 9, by: -0.1).map { $0 } + stride(from: 9.0, through: target, by: 0.1)
        for zoom in path { flown.animationFrame(zoom: zoom, ownPitch: nil) }
        flown.animationFrame(zoom: target, ownPitch: nil)
        let wanted = MapZoomTilt.pitch(atZoom: target)
        for camera in [pinched, edged, flown] {
            #expect(abs(camera.tiltPitch - wanted) <= MapZoomTilt.tolerance)
        }
        // The edge zoom sets its own pitch: nothing left to correct.
        #expect(edged.pitchSets.isEmpty)
    }

    /// An animation that brings a pitch of its own (eased on its own clock)
    /// is tilted back to the zoom's at every frame: never 45° over a
    /// zoomed-out flight, never sky.
    @Test func anAnimationsOwnPitchNeverWins() {
        let camera = FakeTiltCamera.driven(zoom: 16.5, pitch: 45)
        for (index, zoom) in stride(from: 16.5, through: 8, by: -0.25).enumerated() {
            camera.animationFrame(zoom: zoom, ownPitch: 45 - Double(index) * 0.1)
            #expect(abs(camera.tiltPitch - MapZoomTilt.pitch(atZoom: zoom)) <= MapZoomTilt.tolerance)
        }
        #expect(camera.tiltPitch == 0)
    }

    /// The pinch tilts about its fingers, so the ground under them stays put.
    @Test func aPinchTiltsAboutItsFingers() {
        let camera = FakeTiltCamera.driven(zoom: 14)
        camera.pinch(to: 14.4, fingers: fingers)
        #expect(camera.pitchSets.count == 1)
        #expect(camera.pitchSets.first?.anchor == fingers)
        // An animation keeps the camera's centre.
        camera.animationFrame(zoom: 15, ownPitch: nil)
        #expect(camera.pitchSets.last.map { $0.anchor == nil } == true)
    }

    /// Zooming back out lays the map flat; the buildings come with the tilt
    /// and go with it.
    @Test func zoomingOutLaysItFlatAndTheBuildingsGo() {
        let camera = FakeTiltCamera.driven(zoom: 12)
        camera.pinch(to: 12.5, fingers: fingers)
        #expect(camera.objects == [false])
        camera.pinch(to: 16.5, fingers: fingers)
        #expect(camera.tiltPitch == 45)
        #expect(camera.objects == [false, true])
        camera.pinch(to: 15, fingers: fingers)
        #expect(camera.objects == [false, true])
        camera.pinch(to: 13.4, fingers: fingers)
        #expect(camera.tiltPitch == 0)
        #expect(camera.objects == [false, true, false])
    }

    /// ⚠️ NO FEEDBACK: the rule's own set signals a camera change again (as
    /// Mapbox may, from inside the set); it finds nothing to correct, and a
    /// camera already on the rule is never set.
    @Test func theRulesOwnSetFeedsNothingBack() {
        let camera = FakeTiltCamera.driven(zoom: 15)
        camera.animationFrame(zoom: 15, ownPitch: nil)
        #expect(camera.pitchSets.count == 1)
        for _ in 0..<5 { camera.animationFrame(zoom: 15, ownPitch: nil) }
        #expect(camera.pitchSets.count == 1)
        #expect(camera.driver?.corrections == 1)
        // A pan moves no zoom: no set.
        camera.driver?.cameraChanged()
        #expect(camera.pitchSets.count == 1)
    }

    /// A style reload starts from the base's configuration (no 3D): the
    /// buildings are set again.
    @Test func aStyleReloadSetsTheBuildingsAgain() {
        let camera = FakeTiltCamera.driven(zoom: 16)
        camera.driver?.cameraChanged()
        #expect(camera.objects == [true])
        camera.driver?.styleReloaded()
        #expect(camera.objects == [true, true])
    }
}

struct MapZoomTiltFlagTests {
    @Test func theFlagIsSwitchableFromTheDashboardOffByDefaultAndMapboxOnly() {
        #expect(DebugFlags.all.contains { $0.argument == "-map-zoom-tilt" && $0.appliesAtLaunch })
        let suite = "MapZoomTiltFlagTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite) ?? .standard
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(!DebugFlags.isOn("-map-zoom-tilt", arguments: [], defaults: defaults))
        #expect(MapFlags.zoomTilt(flagOn: true, isDebugBuild: true))
        #expect(!MapFlags.zoomTilt(flagOn: false, isDebugBuild: true))
        #expect(!MapFlags.zoomTilt(flagOn: true, isDebugBuild: false))
    }

    /// The flag off, the base is what it was: no 3D, flat. With the tilt,
    /// the buildings come with the landmarks' models and the trees, never
    /// the facades (#2747, the owner's pick).
    @Test func theBaseKeepsItsThreeDOffAndTheTiltBringsBuildingsLandmarksAndTrees() {
        let style = MapboxBaseStyle()
        #expect(style.configuration(dark: false)["show3dObjects"] == .bool(false))
        #expect(style.configuration(dark: true)["show3dObjects"] == .bool(false))
        #expect(style.configuration(dark: false)["show3dTrees"] == nil)
        #expect(MapboxBaseStyle.objects(shown: false) == ["show3dObjects": .bool(false)])
        let shown = MapboxBaseStyle.objects(shown: true)
        #expect(shown["show3dObjects"] == .bool(true))
        #expect(shown["show3dTrees"] == .bool(true))
        #expect(shown["show3dLandmarks"] == .bool(true))
        #expect(shown["show3dFacades"] == .bool(false))
        // The buildings take the theme's colours: no colour of our own.
        #expect(!shown.keys.contains { $0.hasPrefix("color") })
    }
}

@MainActor
struct MapZoomTiltBubbleTests {
    @Test func theBubbleAddsTheAngleOnceTilted() {
        #expect(MapEdgeZoomScale.levelText(at: 10.5, tilt: 0) == "City")
        #expect(MapEdgeZoomScale.levelText(at: 13.5, tilt: 0.3) == "Neighbourhood")
        #expect(MapEdgeZoomScale.levelText(at: 16.5, tilt: 45) == "Street 45°")
        #expect(MapEdgeZoomScale.levelText(at: 15.2, tilt: MapZoomTilt.pitch(atZoom: 15.2)) == "Street 27°")
    }

    /// The angle changes in place: no crossfade for a new angle, one for a
    /// new level.
    @Test func aNewAngleIsWrittenInPlaceANewLevelCrossfades() {
        let ruler = MapEdgeZoomRulerView(reducesMotion: { false })
        ruler.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        ruler.tilt = { MapZoomTilt.pitch(atZoom: $0) }
        ruler.layoutIfNeeded()
        let tape = MapEdgeZoomTape(
            originY: 400, originZoom: 15.2, thumbY: 400, zoom: 15.2, limits: 0...22, band: 120...680
        )
        ruler.show(side: .right, tape: tape)
        ruler.settle()
        #expect(ruler.bubbleText == "Street 27°")
        ruler.update(zoom: 15.6, thumbY: 384)
        #expect(ruler.bubbleText == "Street 35°")
        #expect(ruler.nameSwap.outgoing.isEmpty)
        ruler.update(zoom: 14.6, thumbY: 424)
        #expect(ruler.bubbleText == "Neighbourhood 14°")
        #expect(!ruler.nameSwap.outgoing.isEmpty)
    }
}
