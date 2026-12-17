import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The heard face's satellites (#2982, the owner 2026-12-16): its eight
/// nearest faces, each on the crown axis that fits its true bearing best,
/// never more than 67.5° off it; an axis none of them takes filled from the
/// next nearest; held, a satellite the pass lays no more replaced by a face
/// drawn, never by a satellite drawn; a reserve the lens drew held as its
/// way's satellite; one settle, then held; and the step's target: the
/// satellite whose axis lies nearest the swipe's way within ±45°.
struct MapSatellitesTests {
    // MARK: - A map round the heard face

    static let origin = CGPoint(x: 200, y: 400)

    /// A way's index in `MapSatellites.ways`, by name, and its axis.
    static func way(_ name: String) -> Int {
        MapSatellites.ways.firstIndex { $0.name == name }!
    }

    static func axis(_ name: String) -> CGVector {
        MapSatellites.ways[way(name)].vector
    }

    /// A face `distance` points from the heard one at a screen bearing of
    /// `degrees` (0 east, 90 south: y down).
    static func face(_ id: String, _ distance: Double, at degrees: Double) -> MapSnappedPick.Candidate {
        let radians = degrees * Double.pi / 180
        let x = Double(origin.x) + distance * cos(radians)
        let y = Double(origin.y) + distance * sin(radians)
        return MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    static let heard = MapSnappedPick.Candidate(id: "heard", centre: origin)

    static func freeze(_ faces: [MapSnappedPick.Candidate]) throws -> MapSatellites {
        try #require(MapSatellites.freeze(heard: "heard", among: [heard] + faces, zoom: 14))
    }

    /// The satellites by way name.
    static func byWay(_ crown: MapSatellites) -> [String: String] {
        Dictionary(uniqueKeysWithValues: crown.satellites.map { (MapSatellites.ways[$0.way].name, $0.id) })
    }

    // MARK: - The freeze

    /// A face on each axis: each takes its own, whatever its distance; a
    /// ninth, farther, is no satellite.
    @Test func aFaceOnEachAxisTakesIt() throws {
        let names = ["E": 0.0, "SE": 45, "S": 90, "SW": 135, "W": 180, "NW": 225, "N": 270, "NE": 315]
        var faces = names.enumerated().map { index, entry in
            Self.face(entry.key, 100 + Double(index) * 10, at: entry.value)
        }
        faces.append(Self.face("ninth", 400, at: 10))
        let crown = try Self.freeze(faces)
        #expect(Self.byWay(crown) == Dictionary(uniqueKeysWithValues: names.keys.map { ($0, $0) }))
        #expect(crown.heard == "heard" && crown.origin == Self.origin && crown.zoom == 14)
        #expect(!crown.ids.contains("ninth"))
    }

    /// Two faces both nearest north-east of east: the assignment with the
    /// least total angle, not the nearest first served — 30° off east goes
    /// east (30°) and 40° goes north-east (5°), not 15° + 40°.
    @Test func theAssignmentFitsTheBearingsBestAsAWhole() throws {
        let crown = try Self.freeze([Self.face("a", 100, at: -30), Self.face("b", 110, at: -40)])
        #expect(Self.byWay(crown) == ["E": "a", "NE": "b"])
    }

    /// Never past 67.5°: four faces due east take east, then north-east and
    /// south-east (45° off); the fourth would be 90° off north or south — it
    /// is no satellite, but stands by as a reserve.
    @Test func noSatelliteLiesMoreThan67AndAHalfDegreesOffItsAxis() throws {
        #expect(abs(MapSatellites.maxOffAxis - 67.5 * Double.pi / 180) < 1e-12)
        let crown = try Self.freeze((1...4).map { Self.face("e\($0)", 90 + Double($0) * 10, at: 0) })
        #expect(Self.byWay(crown) == ["E": "e1", "NE": "e2", "SE": "e3"])
        #expect(crown.satellites.allSatisfy { $0.offAxis <= MapSatellites.maxOffAxis + 1e-9 })
        #expect(!crown.ids.contains("e4"))
        #expect(crown.reserves.map(\.id).contains("e4"), "the next nearest that fits a way stands by")
    }

    /// An axis none of the eight nearest takes takes the next nearest face
    /// that fits it — among the `reach` nearest only.
    @Test func anEmptyAxisTakesTheNextNearestFaceThatFitsIt() throws {
        let east = (1...8).map { Self.face("e\($0)", 90 + Double($0) * 10, at: 0) }
        let crown = try Self.freeze(east + [Self.face("west", 190, at: 180), Self.face("north", 200, at: 270)])
        let ways = Self.byWay(crown)
        #expect(ways["W"] == "west" && ways["N"] == "north")
        #expect(ways["E"] == "e1" && ways["S"] == nil, "south: none fits it")
        // Past the `reach` nearest, a face fitting an empty axis is not looked at.
        let crowd = (1...MapSatellites.reach).map { Self.face("c\($0)", 90 + Double($0), at: 0) }
        let far = try Self.freeze(crowd + [Self.face("west", 200, at: 180)])
        #expect(Self.byWay(far)["W"] == nil)
    }

    /// The heard face not laid: no crown.
    @Test func noCrownWithoutTheHeardFace() {
        #expect(MapSatellites.freeze(heard: "gone", among: [Self.face("a", 100, at: 0)], zoom: 14) == nil)
    }

    // MARK: - The target

    /// A swipe lands on the satellite whose axis lies nearest its way, within
    /// ±45°: east answers a swipe 30° up from east, north one 60° up; a swipe
    /// west, with neither within 45°, finds none.
    @Test func aSwipeLandsOnTheSatelliteWhoseAxisLiesNearestItsWay() throws {
        let east = Self.face("east", 100, at: 0), north = Self.face("north", 120, at: 270)
        let crown = try Self.freeze([east, north])
        let drawn = [Self.heard, east, north]
        func target(_ degrees: Double) -> String? {
            let radians = degrees * Double.pi / 180
            let way = CGVector(dx: cos(radians), dy: sin(radians))
            return crown.target(way, among: drawn, tuning: .standard)?.id
        }
        #expect(target(-30) == "east")
        #expect(target(-60) == "north")
        #expect(target(45) == "east", "south-east: its neighbour east, 45° off")
        #expect(target(180) == nil)
        #expect(crown.target(CGVector(dx: 1, dy: 0), among: [Self.heard], tuning: .standard) == nil,
                "a satellite no longer drawn answers nothing")
        // Exactly between two axes: the true bearing nearer the way (30°
        // off it against 35°).
        let tilted = try Self.freeze([Self.face("e", 100, at: -10), Self.face("n", 100, at: -75)])
        let shown = tilted.satellites.map { MapSnappedPick.Candidate(id: $0.id, centre: $0.frame.centre) }
        #expect(Self.byWay(tilted) == ["E": "e", "N": "n"])
        #expect(tilted.target(CGVector(dx: 1, dy: -1), among: shown, tuning: .standard)?.id == "n")
    }

    /// With satellites the step's target is the crown's — not a nearer face
    /// the corridor meets first on the way; none answering that way, none
    /// at all: an empty way (#2989), never a face off the screen.
    @Test func withSatellitesTheStepTargetsTheCrownAlone() throws {
        let east = Self.face("east", 100, at: 0)
        let crown = try Self.freeze([east])
        let onTheWay = Self.face("onTheWay", 60, at: 2)
        let drawn = [Self.heard, onTheWay, east]
        let offScreen = [Self.face("farWest", 500, at: 180)]
        func first(_ direction: CGVector, _ satellites: MapSatellites?) -> String? {
            MapSnappedAim.first(
                from: Self.origin, direction: direction, onScreen: drawn, offScreen: { offScreen }, reach: 1_000,
                excluding: "heard", seen: [], tuning: .standard, satellites: satellites
            )?.id
        }
        #expect(first(CGVector(dx: 1, dy: 0), crown) == "east")
        #expect(first(CGVector(dx: -1, dy: 0), crown) == nil, "an empty way: nothing off the screen")
        #expect(first(CGVector(dx: -1, dy: 0), nil) == "farWest", "without a crown: off the screen, as before")
        #expect(first(CGVector(dx: 1, dy: 0), nil) == "onTheWay", "without a crown: the corridor's first")
    }

    // MARK: - Held

    /// The crown as drawn: only the faces the lens seated on their own
    /// way's axis; the others are no target.
    @Test func theTargetsAreTheCrownAsDrawn() throws {
        let crown = try Self.freeze([Self.face("e", 100, at: 0), Self.face("n", 110, at: 270)])
        let east = Self.axis("E"), north = Self.axis("N")
        #expect(crown.drawn(["e": east]).satellites.map(\.id) == ["e"])
        #expect(crown.drawn(["e": east, "n": east]).satellites.map(\.id) == ["e"], "n off its own axis is none")
        #expect(Set(crown.drawn(["e": east, "n": north]).ids) == ["e", "n"])
    }

    /// A satellite the pass lays no more gives its axis to the nearest face
    /// drawn on the screen that fits it — never to a face not shown, never
    /// to a satellite drawn on another way.
    @Test func anUnlaidSatelliteIsReplacedByAShownFaceNeverByADrawnSatellite() throws {
        let east = Self.face("east", 100, at: 0), north = Self.face("north", 100, at: 270)
        let crown = try Self.freeze([east, north])
        let hidden = Self.face("hidden", 110, at: 5)
        let drawnSatellite = Self.face("satellite", 120, at: -10)
        let shown = Self.face("shown", 160, at: 10)
        let laid = [Self.heard, north, hidden, drawnSatellite, shown]
        let replaced = crown.replacing(
            ["east"], among: laid, shown: ["north", "satellite", "shown"], drawn: ["north", "satellite"]
        )
        #expect(Self.byWay(replaced) == ["E": "shown", "N": "north"])
        #expect(crown.replacing([], among: laid, shown: ["shown"]) == crown, "nothing gone: unchanged")
        // None fits the freed axis: it stays empty.
        let empty = crown.replacing(["east"], among: [Self.heard, north], shown: ["north"])
        #expect(Self.byWay(empty) == ["N": "north"])
    }

    /// A way's reserve the lens drew is held as its satellite (r23: a drawn
    /// satellite is never swapped for a better one): the satellite before it
    /// becomes the way's first reserve.
    @Test func aReserveTheLensDrewIsHeldAsItsWaysSatellite() throws {
        let crown = try Self.freeze((1...4).map { Self.face("e\($0)", 90 + Double($0) * 10, at: 0) })
        let east = Self.axis("E")
        let reserve = try #require(crown.reserves.first { $0.way == Self.way("E") })
        #expect(reserve.id == "e4")
        let held = crown.holdingDrawn([reserve.id: east, "e2": Self.axis("NE")])
        #expect(Self.byWay(held) == ["E": "e4", "NE": "e2", "SE": "e3"])
        #expect(held.reserves.first { $0.way == Self.way("E") }?.id == "e1", "the old one stands by")
        #expect(crown.holdingDrawn(["e1": east]) == crown, "every way drew its satellite: unchanged")
    }

    // MARK: - One settle

    /// The settle comes once the faces are quiet for 0.4 s after the last
    /// pass at rest, never later than 1.5 s after the landing. Pure: no
    /// clock.
    @Test func theSettleWaitsForAQuietSpellNeverPastItsCap() {
        #expect(MapCrownSettle.quiet == 0.4 && MapCrownSettle.cap == 1.5)
        #expect(MapCrownSettle.due(now: 10, landed: 10) == 10.4, "the landing itself: a quiet spell")
        #expect(abs(MapCrownSettle.due(now: 10.5, landed: 10) - 10.9) < 1e-9, "another pass: from it")
        #expect(MapCrownSettle.due(now: 11.3, landed: 10) == 11.5, "never past the cap")
    }

    /// A crown owes one settle; a finger landed on the map since its freeze,
    /// it is held as it stands (no recompute after a touch); settled, it owes
    /// none.
    @Test func aCrownWorkedOutAgainOnlyIfNoFingerLandedSince() throws {
        var crown = try Self.freeze([Self.face("e", 100, at: 0)])
        crown.touches = 3
        crown.owesSettle = true
        #expect(crown.recomputesAtSettle(touchesNow: 3))
        #expect(!crown.recomputesAtSettle(touchesNow: 4), "a finger landed since")
        crown.owesSettle = false
        #expect(!crown.recomputesAtSettle(touchesNow: 3), "settled once: held")
    }
}
