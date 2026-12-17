import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A cap on a satellite's true distance (#2991): a face whose true place
/// lies farther than `MapSatellites.maxTrueDistance` from the heard face, in
/// points at the freeze's zoom, joins no crown and stands by for none — its
/// way takes a nearer face that fits, else stays empty; a dense area keeps
/// its full crown.
struct MapSatellitesCapTests {
    private static let origin = CGPoint(x: 200, y: 400)
    private static let heard = MapSnappedPick.Candidate(id: "heard", centre: origin)
    private static let cap = MapSatellites.maxTrueDistance

    /// A face `distance` points from the heard one at a screen bearing of
    /// `degrees` (0 east, 90 south: y down).
    private static func face(_ id: String, _ distance: Double, at degrees: Double) -> MapSnappedPick.Candidate {
        let radians = degrees * Double.pi / 180
        let x = Double(origin.x) + distance * cos(radians)
        let y = Double(origin.y) + distance * sin(radians)
        return MapSnappedPick.Candidate(id: id, centre: CGPoint(x: x, y: y))
    }

    private static func freeze(_ faces: [MapSnappedPick.Candidate]) throws -> MapSatellites {
        try #require(MapSatellites.freeze(heard: "heard", among: [heard] + faces, zoom: 14))
    }

    private static func distance(of id: String, in faces: [MapSnappedPick.Candidate]) -> Double {
        guard let centre = faces.first(where: { $0.id == id })?.centre else { return .infinity }
        return hypot(Double(centre.x - origin.x), Double(centre.y - origin.y))
    }

    /// The tunable is one value, in points.
    @Test func theCapIsOneValueInPoints() {
        #expect(Self.cap == 220)
    }

    /// Sparse layouts — a lone far face, faces spread over the screen, a
    /// ring just past the cap, a mix either side of it: no satellite and no
    /// reserve lies past the cap, and every face within it that fits a free
    /// way is a satellite.
    @Test func noSatelliteLiesPastTheCapInASparseLayout() throws {
        let layouts: [[(id: String, distance: Double, degrees: Double)]] = [
            [("far", 400, 0)],
            [("a", 150, 10), ("b", 260, 100), ("c", 380, 200), ("d", 500, 300), ("e", 90, 250)],
            (0..<8).map { ("ring\($0)", 230.0, Double($0) * 45) },
            [("in1", 120, 0), ("out1", 221, 45), ("in2", 219, 90), ("out2", 600, 180), ("in3", 60, 270)],
        ]
        for layout in layouts {
            let faces = layout.map { Self.face($0.id, $0.distance, at: $0.degrees) }
            let crown = try Self.freeze(faces)
            for satellite in crown.satellites + crown.reserves {
                #expect(Self.distance(of: satellite.id, in: faces) <= Self.cap, "\(satellite.id) lies past the cap")
            }
            let within = faces.filter { Self.distance(of: $0.id, in: faces) <= Self.cap }.map(\.id)
            #expect(Set(crown.ids) == Set(within), "within the cap, each fitting a free way: \(within)")
        }
    }

    /// A far face's way takes a nearer face that fits it, else stays empty.
    @Test func aFarFacesWayTakesANearerFaceOrStaysEmpty() throws {
        let alone = try Self.freeze([Self.face("far", 400, at: 0)])
        #expect(alone.satellites.isEmpty && alone.reserves.isEmpty, "east stays empty")
        let nearer = try Self.freeze([Self.face("far", 300, at: 0), Self.face("near", 150, at: 30)])
        #expect(nearer.ids == ["near"])
        #expect(nearer.satellites.first.map { MapSatellites.ways[$0.way].name } == "SE")
    }

    /// A dense area keeps its full crown: a face on each of the eight axes
    /// well within the cap, many more around them.
    @Test func aDenseAreaKeepsItsFullCrown() throws {
        let axes = (0..<8).map { Self.face("axis\($0)", 70 + Double($0) * 5, at: Double($0) * 45) }
        let crowd = (0..<30).map { Self.face("crowd\($0)", 130 + Double($0) * 3, at: Double($0) * 37) }
        let crown = try Self.freeze(axes + crowd)
        #expect(crown.satellites.count == 8)
        #expect(Set(crown.ids) == Set(axes.map(\.id)))
    }

    /// The cap is in points on the screen, so it follows the zoom: the same
    /// post 150 pt away joins the crown, and one level closer in (twice as
    /// far on the screen) it does not.
    @Test func theCapFollowsTheZoom() throws {
        #expect(try Self.freeze([Self.face("post", 150, at: 0)]).ids == ["post"])
        #expect(try Self.freeze([Self.face("post", 300, at: 0)]).ids.isEmpty)
    }
}
