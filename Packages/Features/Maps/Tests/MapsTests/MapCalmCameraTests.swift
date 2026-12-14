import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The camera moves only for you (#2923, `-map-mvp`): three shapes by
/// distance, none past a second; no snap-back camera; a capped reach; tilt
/// on request — and the flag off, today's.
struct MapCalmCameraTests {
    @Test func aStepIsAStraightEaseOf250To350Milliseconds() {
        #expect(MapCalmCamera.shape(screens: 0.4, fromZoom: 12, toZoom: 12, asked: 0.33, reducesMotion: false)
            == .pan(duration: 0.33))
        #expect(MapCalmCamera.shape(screens: 1.5, fromZoom: 12, toZoom: 12, asked: 0.8, reducesMotion: false)
            == .pan(duration: 0.35))
        #expect(MapCalmCamera.shape(screens: 1, fromZoom: 12, toZoom: 13, asked: nil, reducesMotion: false)
            == .pan(duration: 0.3))
        #expect(MapCalmCamera.shape(screens: 0.2, fromZoom: 12, toZoom: 12, asked: 0.12, reducesMotion: false)
            == .pan(duration: 0.25))
    }

    @Test func theSameCityIsAnArcAtMostTwoLevelsOut() {
        let shape = MapCalmCamera.shape(screens: 4, fromZoom: 13, toZoom: 13, asked: 0.8, reducesMotion: false)
        #expect(shape == .arc(duration: 0.9, outZoom: 11))
        // Never more than two levels below the lower end.
        #expect(MapCalmCamera.outZoom(screens: 6, fromZoom: 14, toZoom: 12) == 10)
        #expect(MapCalmCamera.outZoom(screens: 1.6, fromZoom: 12, toZoom: 12) > 11)
    }

    @Test func fartherIsADipNeverAFlight() {
        #expect(MapCalmCamera.shape(screens: 40, fromZoom: 12, toZoom: 12, asked: 1.6, reducesMotion: false) == .dip)
        #expect(MapCalmCamera.shape(screens: 2, fromZoom: 4, toZoom: 12, asked: nil, reducesMotion: false) == .dip)
    }

    @Test func reduceMotionFadesInsteadOfArcs() {
        #expect(MapCalmCamera.shape(screens: 4, fromZoom: 13, toZoom: 13, asked: nil, reducesMotion: true) == .dip)
        #expect(MapCalmCamera.shape(screens: 1, fromZoom: 13, toZoom: 13, asked: 0.3, reducesMotion: true)
            == .pan(duration: 0.3))
    }

    @Test func noAutomaticMoveLastsMoreThanASecond() {
        for screens in stride(from: 0.0, through: 60, by: 0.7) {
            for zoomChange in [0.0, 1, 2.5, 6] {
                for reduces in [false, true] {
                    let shape = MapCalmCamera.shape(
                        screens: screens, fromZoom: 10, toZoom: 10 + zoomChange, asked: 1.6, reducesMotion: reduces
                    )
                    #expect(MapCalmCamera.duration(of: shape) <= MapCalmCamera.longest)
                }
            }
        }
    }

    @Test func theCompassShowsOnlyWhileTurnedOrTilted() {
        #expect(!MapCalmTiltControls.showsCompass(bearing: 0, pitch: 0))
        #expect(!MapCalmTiltControls.showsCompass(bearing: 360, pitch: 0.2))
        #expect(MapCalmTiltControls.showsCompass(bearing: 12, pitch: 0))
        #expect(MapCalmTiltControls.showsCompass(bearing: 0, pitch: 30))
        #expect(MapCalmTiltControls.showsCompass(bearing: -90, pitch: 0))
    }

    // MARK: The flags

    @Test func theMVPTakesTheZoomTiltAwayAndKeepsTheSnappedSteps() {
        #expect(MapFlags.zoomTilts(flagOn: true, mvp: false))
        #expect(!MapFlags.zoomTilts(flagOn: true, mvp: true))
        #expect(!MapFlags.zoomTilts(flagOn: false, mvp: false))
        #expect(MapFlags.snappedNavs(flagOn: false, mvp: true))
        #expect(MapFlags.snappedNavs(flagOn: true, mvp: false))
        #expect(!MapFlags.snappedNavs(flagOn: false, mvp: false))
    }

    @Test func theMVPTuningCapsTheReachAndHopsInTheComfortZone() {
        let today = MapSnappedNavTuning.standard
        #expect(today.reachesFarther)
        #expect(!today.hopsInComfortZone)
        let calm = MapSnappedNavTuning.launch(mvp: true)
        #expect(!calm.reachesFarther)
        #expect(calm.hopsInComfortZone)
        #expect(calm.offscreenReach == 1.5)
        #expect(MapSnappedNavTuning.launch(mvp: false) == today)
    }

    /// No snap-back camera: the halo hops to the nearest post in the comfort
    /// zone, a farther one left where it is.
    @Test func theHaloHopsToTheNearestPostInTheComfortZone() {
        let comfort = CGRect(x: 100, y: 100, width: 200, height: 300)
        let candidates = [
            MapSnappedPick.Candidate(id: "edge", centre: CGPoint(x: 90, y: 240)),
            MapSnappedPick.Candidate(id: "inside", centre: CGPoint(x: 200, y: 360)),
        ]
        let spot = CGPoint(x: 110, y: 240)
        #expect(MapSnappedPick.nearest(to: spot, among: candidates) == "edge")
        #expect(MapSnappedPick.nearest(to: spot, among: candidates, within: comfort) == "inside")
        // None inside: the nearest anywhere.
        #expect(MapSnappedPick.nearest(to: spot, among: [candidates[0]], within: comfort) == "edge")
    }
}
