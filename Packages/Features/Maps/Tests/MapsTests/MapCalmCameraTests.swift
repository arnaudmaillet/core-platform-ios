import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The camera moves only for you (#2923): three shapes by distance, none
/// past a second; after a free move the halo hops back in the viewfinder,
/// the camera staying where it rested.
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

    // MARK: The trip to where the viewer is (#3278)

    private func trip(_ screens: Double, _ from: Double, _ to: Double, reduced: Bool = false) -> MapCalmCamera.Shape {
        MapCalmCamera.shape(
            screens: screens, fromZoom: from, toZoom: to, asked: nil, reducesMotion: reduced, travels: true
        )
    }

    /// Mapbox's own flight, near or far; a step keeps its short ease.
    @Test func theTripTravelsHoweverFar() {
        // The owner's recording: the city on the screen, five levels in.
        #expect(trip(0.4, 6, 11) == .travel(duration: 1.2))
        // The same city, where any other move goes out and back in.
        guard case .travel(let near) = trip(4, 13, 11), case .travel(let country) = trip(180, 11, 11),
              case .travel(let continent) = trip(1_600, 11, 11) else {
            Issue.record("the trip does not travel")
            return
        }
        #expect(near >= 0.95 && near < country && country < continent && continent <= MapCalmCamera.longestTravel)
        #expect(trip(20_000, 16, 11) == .travel(duration: MapCalmCamera.longestTravel))
        #expect(trip(0.4, 11, 11.5) == .pan(duration: 0.3))
        #expect(MapCalmCamera.usageCause(of: .travel(duration: 1.2)) == nil, "counted as a cut")
    }

    @Test func underReduceMotionTheTripFades() {
        #expect(trip(0.4, 6, 11, reduced: true) == .dip)
        #expect(trip(900, 11, 11, reduced: true) == .dip)
    }

    /// The faces leave as it starts and come back where it ends, or from
    /// where they were if it ends at once.
    @Test func theFacesStandAsideOnTheWay() {
        var aside = MapFacesAside()
        #expect(aside.share(at: 9) == 1 && !aside.isMoving(at: 9))
        aside.turn(true, at: 10)
        #expect(aside.share(at: 10) == 1 && aside.isMoving(at: 10.1))
        #expect(aside.share(at: 10.2) == 0 && !aside.isMoving(at: 10.2))
        aside.turn(false, at: 11)
        #expect(aside.share(at: 11) == 0 && aside.share(at: 11.3) == 1 && !aside.isMoving(at: 11.3))
        aside.turn(true, at: 12)
        aside.turn(false, at: 12.075)
        #expect(abs(aside.share(at: 12.075) - 0.5) < 0.001, "it jumped")
    }

    // MARK: The hop back

    /// No camera move after a free move: the halo comes back to the post in
    /// the viewfinder (#3067) — its plain outline on the reticle — and a
    /// nearer centre whose face does not reach it is left where it is.
    @Test func theHaloHopsToThePostInTheViewfinder() {
        let spot = CGPoint(x: 110, y: 240)
        let candidates = [
            MapFocusPick.Candidate(id: "small", centre: CGPoint(x: 132, y: 240), outline: .circle(radius: 12)),
            MapFocusPick.Candidate(id: "large", centre: CGPoint(x: 110, y: 270), outline: .circle(radius: 24)),
        ]
        #expect(MapFocusPick.nearest(to: spot, among: candidates) == "small")
        #expect(MapFocusPick.inViewfinder(.ring, spot: spot, among: candidates) == "large")
        // None in the viewfinder: none.
        #expect(MapFocusPick.inViewfinder(.ring, spot: spot, among: [candidates[0]]) == nil)
    }
}
