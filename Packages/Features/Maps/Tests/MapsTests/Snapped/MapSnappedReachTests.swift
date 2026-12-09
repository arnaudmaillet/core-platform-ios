import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// Snapped navigation's reach (#2803, the owner 2026-12-09): the swipe as a
/// bearing, the pick on the globe, the probes, the short way round.
struct MapSnappedReachTests {
    private func post(_ id: String, _ latitude: Double, _ longitude: Double) -> MapSnappedReach.Post {
        MapSnappedReach.Post(id: id, point: .init(latitude: latitude, longitude: longitude))
    }

    private let paris = MapSnappedReach.Point(latitude: 48.86, longitude: 2.35)

    /// Down the screen is south on a map facing north; the camera's bearing
    /// turns it.
    @Test func theSwipeIsABearing() {
        #expect(abs(MapSnappedReach.bearing(of: CGVector(dx: 0, dy: 1), cameraBearing: 0) - 180) < 1e-9)
        #expect(abs(MapSnappedReach.bearing(of: CGVector(dx: -1, dy: 0), cameraBearing: 0) - 270) < 1e-9)
        #expect(abs(MapSnappedReach.bearing(of: CGVector(dx: 0, dy: -1), cameraBearing: 90) - 90) < 1e-9)
    }

    /// Paris → Madrid: about 1,050 km, south-west.
    @Test func theGeographyIsTheGlobes() {
        let madrid = MapSnappedReach.Point(latitude: 40.42, longitude: -3.70)
        let distance = MapSnappedReach.distance(from: paris, to: madrid)
        #expect(abs(distance - 1_053_000) < 15_000)
        let bearing = MapSnappedReach.initialBearing(from: paris, to: madrid)
        #expect(bearing > 200 && bearing < 220)
    }

    /// Within the 40° cone the nearest wins; the wider cone only when the
    /// first is empty; nothing behind.
    @Test func thePickIsTheNearestInTheCone() {
        let posts = [post("lyon", 45.76, 4.84), post("marseille", 43.30, 5.37), post("lille", 50.63, 3.06),
                     post("bordeaux", 44.84, -0.58)]
        #expect(MapSnappedReach.pick(from: paris, bearing: 180, among: posts)?.id == "lyon")
        #expect(MapSnappedReach.pick(from: paris, bearing: 0, among: posts)?.id == "lille")
        #expect(MapSnappedReach.pick(from: paris, bearing: 270, among: posts)?.id == "bordeaux", "the wide cone")
        #expect(MapSnappedReach.pick(from: paris, bearing: 90, among: [post("lille", 50.63, 3.06)]) == nil)
    }

    /// Across the antimeridian, the short way: from Fiji east to Samoa.
    @Test func theReachGoesTheShortWayRound() {
        let fiji = MapSnappedReach.Point(latitude: -17.7, longitude: 178.0)
        let samoa = post("samoa", -13.8, -171.8)
        #expect(MapSnappedReach.pick(from: fiji, bearing: 80, among: [samoa])?.id == "samoa")
        #expect(abs(MapSnappedReach.unwrapped(-171.8, near: 178) - 188.2) < 1e-9)
        #expect(MapSnappedReach.unwrapped(178, near: -171.8) == -182)
        #expect(MapSnappedReach.unwrapped(10, near: 0) == 10)
    }

    /// Behind the globe is off the screen, whatever Mapbox projects; a
    /// quarter turn apart the camera holds both, not farther.
    @Test func theFarSideIsNotOnTheScreen() {
        let antipode = MapSnappedReach.Point(latitude: -48.86, longitude: -177.65)
        let lyon = MapSnappedReach.Point(latitude: 45.76, longitude: 4.84)
        #expect(MapSnappedReach.isOnNearSide(lyon, of: paris))
        #expect(!MapSnappedReach.isOnNearSide(antipode, of: paris))
        #expect(MapSnappedReach.fitTogether(paris, lyon))
        #expect(!MapSnappedReach.fitTogether(paris, antipode))
    }

    /// The view grown four times round the origin, again while narrower
    /// than the world, then the world; a view already that wide asks for the
    /// world.
    @Test func theProbesGrowThenAskForTheWorld() {
        let probes = MapSnappedReach.probes(around: paris, latitudeSpan: 1, longitudeSpan: 3)
        #expect(probes.count == 4 && probes[3] == .world, "12°, 48°, 192°, the world")
        #expect(abs(probes[0].neLng - probes[0].swLng - 12) < 1e-9)
        #expect(abs(probes[0].neLat - probes[0].swLat - 4) < 1e-9)
        #expect(abs(probes[1].neLng - probes[1].swLng - 48) < 1e-9)
        #expect(MapSnappedReach.probes(around: paris, latitudeSpan: 60, longitudeSpan: 90) == [.world])
    }
}

// MARK: - The camera's way round (the owner 2026-12-09)

/// Only the antipode has two ways; every other move goes the short way
/// round, from every longitude — the antimeridian, Greenwich and the poles
/// above all — and for every swipe.
struct MapSnappedWayRoundTests {
    /// Where the bugs live: the antimeridian, Greenwich, either side of
    /// them, and the quarters.
    private static let longitudes: [Double] = [
        -180, -179.999999, -179, -170, -135, -90, -45, -0.000001, 0, 0.000001, 45, 90, 135, 170, 179,
        179.999999, 180,
    ]
    /// The equator, the mid latitudes and the poles' edges.
    private static let latitudes: [Double] = [-89.9, -60, -48.86, -10, 0, 10, 48.86, 60, 89.9]
    /// Every swipe, by fifteen degrees.
    private static let bearings = Array(stride(from: 0.0, to: 360, by: 15))
    /// Every gap short of a half turn, the near misses included.
    private static let gaps: [Double] = Array(stride(from: -179.5, through: 179.5, by: 0.5))
        + [-179.9999, -179.99, -0.0001, 0.0001, 179.99, 179.9999]

    /// A longitude brought into [-180, 180).
    private func wrapped(_ longitude: Double) -> Double {
        let value = (longitude + 180).truncatingRemainder(dividingBy: 360)
        return (value < 0 ? value + 360 : value) - 180
    }

    private func point(_ latitude: Double, _ longitude: Double) -> MapSnappedReach.Point {
        MapSnappedReach.Point(latitude: latitude, longitude: longitude)
    }

    /// From every start, every gap short of a half turn is gone the short
    /// way — exactly that gap, never the long way round — whatever the tie
    /// would choose.
    @Test func everyMoveGoesTheShortWayRound() {
        for start in Self.longitudes {
            for gap in Self.gaps {
                let target = wrapped(start + gap)
                for east in [true, false] {
                    let sent = MapSnappedReach.shortWay(to: target, from: start, eastOnTie: east)
                    #expect(abs(sent - start - gap) < 1e-6, "from \(start) by \(gap)")
                    #expect(abs(sent - start) < 180)
                }
            }
        }
    }

    /// A half turn exactly — the only move with two ways — goes the way the
    /// tie says; a hair short of it is the short way, whatever the tie says.
    @Test func onlyAHalfTurnHasTwoWays() {
        for start in Self.longitudes {
            let opposite = wrapped(start + 180)
            #expect(abs(MapSnappedReach.shortWay(to: opposite, from: start, eastOnTie: true) - start - 180) < 1e-6)
            #expect(abs(MapSnappedReach.shortWay(to: opposite, from: start, eastOnTie: false) - start + 180) < 1e-6)
            for miss in [0.0001, 0.01, 1] {
                for east in [true, false] {
                    let (eastern, western) = (wrapped(start + 180 - miss), wrapped(start - 180 + miss))
                    let eastward = MapSnappedReach.shortWay(to: eastern, from: start, eastOnTie: east)
                    #expect(abs(eastward - start - (180 - miss)) < 1e-6, "east of \(start), \(miss) short")
                    let westward = MapSnappedReach.shortWay(to: western, from: start, eastOnTie: east)
                    #expect(abs(westward - start + (180 - miss)) < 1e-6, "west of \(start), \(miss) short")
                }
            }
        }
    }

    /// The forced way goes the way asked, less than a turn.
    @Test func aForcedWayGoesTheWayAsked() {
        for start in Self.longitudes {
            for gap in Self.gaps + [180] {
                let target = wrapped(start + gap)
                let east = MapSnappedReach.way(to: target, from: start, eastward: true) - start
                let west = MapSnappedReach.way(to: target, from: start, eastward: false) - start
                #expect(east >= 0 && east <= 360 && west <= 0 && west >= -360)
                #expect(abs(east - west - 360) < 1e-6 || (abs(east) < 1e-9 && abs(west) < 1e-9))
            }
        }
    }

    /// The flight to a post: the short way for every swipe; the antipode,
    /// the swipe's way — east for a bearing below 180°, else west.
    @Test func theFlightGoesTheShortWayButToTheAntipode() {
        for latitude in Self.latitudes {
            for longitude in Self.longitudes {
                let origin = point(latitude, longitude)
                let antipode = point(-latitude, wrapped(longitude + 180))
                #expect(MapSnappedReach.isTie(origin, antipode))
                for bearing in Self.bearings {
                    let sent = MapSnappedReach.flightLongitude(to: antipode, from: origin, bearing: bearing)
                    #expect(abs(abs(sent - longitude) - 180) < 1e-6)
                    #expect((sent > longitude) == MapSnappedReach.isEastward(bearing), "\(origin) swiped \(bearing)")
                    for miss in [-5.0, -1, -0.01, 0.01, 1, 5] {
                        let near = point(-latitude, wrapped(longitude + 180 + miss))
                        #expect(!MapSnappedReach.isTie(origin, near))
                        let shortest = MapSnappedReach.flightLongitude(to: near, from: origin, bearing: bearing)
                        #expect(abs(shortest - longitude) < 180, "\(origin) to \(near) swiped \(bearing)")
                        #expect((shortest > longitude) == (miss < 0), "the short side of the antipode")
                    }
                }
            }
        }
    }

    /// The owner's cases (2026-12-09): the Pacific to Asia goes west, back
    /// east; North America to Asia across the Pacific, and back.
    @Test func thePacificIsCrossedBothWays() {
        let pacific = -169.3, asia = 115.3, japan = 150.0, america = -127.6
        #expect(abs(MapSnappedReach.shortWay(to: asia, from: pacific, eastOnTie: true) - (asia - 360)) < 1e-9)
        #expect(abs(MapSnappedReach.shortWay(to: pacific, from: asia, eastOnTie: false) - (pacific + 360)) < 1e-9)
        #expect(abs(MapSnappedReach.shortWay(to: america, from: japan, eastOnTie: false) - (america + 360)) < 1e-9)
        #expect(abs(MapSnappedReach.shortWay(to: japan, from: america, eastOnTie: true) - (japan - 360)) < 1e-9)
    }

    /// The antipode lies every way: from every place, the poles' edges and
    /// the antimeridian included, every swipe reaches it.
    @Test func theAntipodeLiesEveryWay() {
        for latitude in Self.latitudes {
            for longitude in Self.longitudes {
                let origin = point(latitude, longitude)
                let antipode = MapSnappedReach.Post(id: "antipode", point: point(-latitude, wrapped(longitude + 180)))
                for bearing in Self.bearings {
                    #expect(
                        MapSnappedReach.pick(from: origin, bearing: bearing, among: [antipode])?.id == "antipode",
                        "\(origin) swiped \(bearing)"
                    )
                }
            }
        }
    }

    /// A post a degree or five off the antipode lies one way: the swipe
    /// towards it reaches it, the swipe away from it does not.
    @Test func aNearAntipodeLiesOneWay() {
        for latitude in [-60.0, -10, 0, 10, 48.86, 60] {
            for longitude in Self.longitudes {
                let origin = point(latitude, longitude)
                for miss in [-5.0, -1, 1, 5] {
                    let near = MapSnappedReach.Post(
                        id: "near", point: point(-latitude, wrapped(longitude + 180 + miss))
                    )
                    let towards = MapSnappedReach.initialBearing(from: origin, to: near.point)
                    #expect(MapSnappedReach.pick(from: origin, bearing: towards, among: [near])?.id == "near")
                    #expect(
                        MapSnappedReach.pick(from: origin, bearing: towards + 180, among: [near]) == nil,
                        "\(origin), \(miss)° off the antipode"
                    )
                }
            }
        }
    }
}
