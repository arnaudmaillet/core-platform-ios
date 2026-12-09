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

// MARK: - The free mode's loupe (#2809, the owner 2026-12-09)

/// Through the loupe: the three nearest the spot, a member held unless a
/// newcomer is 20% nearer, sized by popularity among themselves.
struct MapFreeLoupeTests {
    private let viewport = CGRect(x: 0, y: 0, width: 400, height: 800)
    private let spot = CGPoint(x: 200, y: 340)

    private func candidate(_ id: String, _ x: CGFloat, _ y: CGFloat, likes: Int64) -> PlacementTopThree.Candidate {
        PlacementTopThree.Candidate(
            id: id, priority: PlacementPriority(rank: .rest, score: Double(likes)), centre: CGPoint(x: x, y: y)
        )
    }

    @Test func theThreeNearestTheSpotBySizeOfPopularity() {
        let candidates = [
            candidate("near", 200, 360, likes: 5), candidate("mid", 120, 260, likes: 50),
            candidate("third", 300, 460, likes: 20), candidate("famousFar", 60, 720, likes: 9_000),
        ]
        let picked = PlacementTopThree.loupe(candidates, centre: spot, viewport: viewport, current: [])
        #expect(picked == ["mid", "third", "near"], "the far famous post stays out; the three by popularity")
    }

    @Test func aMemberHoldsUnlessANewcomerIsAFifthNearer() {
        let held = [
            candidate("a", 200, 340, likes: 1), candidate("b", 200, 440, likes: 1),
            candidate("member", 200, 560, likes: 1), candidate("newcomer", 200, 140, likes: 1),
        ]
        // The member stands 220 pt off, the newcomer 200: not a fifth nearer.
        let kept = PlacementTopThree.loupe(held, centre: spot, viewport: viewport, current: ["a", "b", "member"])
        #expect(Set(kept) == ["a", "b", "member"])
        // Nothing held, the nearer one wins.
        let fresh = PlacementTopThree.loupe(held, centre: spot, viewport: viewport, current: [])
        #expect(Set(fresh) == ["a", "b", "newcomer"])
    }

    /// A sound always plays from the largest face (#2809): the best post
    /// with a sound leads, the others keep their ranks behind it; none, the
    /// ranks as they were.
    @Test func theBestPostWithASoundLeads() {
        let candidates = [
            candidate("silentStar", 200, 340, likes: 900), candidate("second", 100, 500, likes: 300),
            candidate("voice", 300, 600, likes: 40),
        ]
        let ranked = ["silentStar", "second", "voice"]
        #expect(PlacementTopThree.led(by: "voice", ranked, candidates: candidates) == ["voice", "silentStar", "second"])
        #expect(PlacementTopThree.led(by: nil, ranked, candidates: candidates) == ranked)
        #expect(PlacementTopThree.led(by: "silentStar", ranked, candidates: candidates) == ranked)
    }

    /// Through the loupe the sound is the most central post that has one,
    /// held unless another is a fifth nearer.
    @Test func theLoupesSoundIsTheMostCentral() {
        let sounding = [candidate("near", 200, 400, likes: 1), candidate("far", 200, 600, likes: 1)]
        #expect(PlacementTopThree.nearest(sounding, centre: spot, viewport: viewport, current: nil) == "near")
        let close = [candidate("held", 200, 410, likes: 1), candidate("barely", 200, 400, likes: 1)]
        // 70 pt off against 60: not a fifth nearer, it holds.
        #expect(PlacementTopThree.nearest(close, centre: spot, viewport: viewport, current: "held") == "held")
    }
}

// MARK: - The free mode's look (#2809, the owner 2026-12-09)

/// The ripple out from the double tap and back in onto the landing face,
/// and the edge light's outline hugging the display.
struct MapFreeModeTests {
    /// Out: nothing before it arrives (2000 pt/s), a sine dying away after.
    @Test func theRippleTravelsOutAndDiesAway() {
        #expect(MapFreeWave.push(distance: 1000, elapsed: 0.4) == 0, "it arrives at 0.5 s")
        #expect(MapFreeWave.push(distance: 0, elapsed: 0.05) > 1)
        #expect(abs(MapFreeWave.push(distance: 0, elapsed: 1.5)) < 0.01)
    }

    /// Back: in from the edges, the farthest corner first, the landing face
    /// last.
    @Test func theWayBackClosesInFromTheEdges() {
        let reach: Float = 900
        #expect(MapFreeWave.push(distance: 900, elapsed: 0.05, inwardFrom: reach) > 1, "the edge moves at once")
        #expect(MapFreeWave.push(distance: 0, elapsed: 0.3, inwardFrom: reach) == 0, "the face waits till 0.45 s")
        #expect(MapFreeWave.push(distance: 0, elapsed: 0.5, inwardFrom: reach) != 0)
        let wave = MapFreeWave(
            origin: CGPoint(x: 100, y: 100), in: CGSize(width: 400, height: 800), start: 0, inward: true
        )
        #expect(abs(wave.reach - hypot(300, 700)) < 0.001)
    }

    /// The soft edge: forty points, the sides `inset` in, the corners on
    /// arcs concentric with the display's — no chamfer.
    @Test func theEdgeLightHugsTheDisplay() {
        let size = CGSize(width: 400, height: 800), inset: CGFloat = 2, corner: CGFloat = 58
        let outline = MapFreeGlowLook.edge(size: size, inset: inset, corner: corner, wobble: 0, t: 0)
        #expect(outline.count == MapFreeGlowLook.outlineCount)
        for point in outline {
            #expect(point.x >= inset - 1e-6 && point.x <= size.width - inset + 1e-6)
            #expect(point.y >= inset - 1e-6 && point.y <= size.height - inset + 1e-6)
        }
        // The top-right arc (after the top side's four points).
        let centre = CGPoint(x: size.width - inset - corner, y: inset + corner)
        for point in outline[4..<10] {
            #expect(abs(hypot(point.x - centre.x, point.y - centre.y) - corner) < 1e-6)
        }
        #expect(MapFreeGlowLook.easeInOut(0) == 0 && MapFreeGlowLook.easeInOut(1) == 1)
        #expect(abs(MapFreeGlowLook.easeInOut(0.5) - 0.5) < 1e-9)
    }
}
