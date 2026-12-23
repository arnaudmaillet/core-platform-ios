import CoreGraphics
import Testing
@testable import Maps

/// A flower holds its own place's posts (#3142): the ones truly round its
/// dot, never those of a city whose faces find no room.
struct PlacementFlowerPlaceTests {
    private static func city(_ name: String, at centre: CGPoint, count: Int, score: Double) -> [PlacementCandidate] {
        (0..<count).map { index in
            PlacementCandidate(
                id: "\(name)-\(index)", anchor: MapPoint(x: Double(centre.x) + Double(index % 3), y: Double(centre.y)),
                priority: PlacementPriority(rank: .rest, score: score - Double(index))
            )
        }
    }

    private static func layout(
        _ candidates: [PlacementCandidate], keepOut: [CGRect] = [], reach: Double? = nil
    ) -> PlacementLayout {
        var spread = PlacementSpread(allowance: 1)
        if let reach { spread.placeReach = reach }
        var projection = PlacementProjection.mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1)
        projection.keepOut = keepOut
        return PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: MapRect(x: -2000, y: -2000, width: 4000, height: 4000),
            projection: projection, spread: spread
        ))
    }

    private static func faces(_ layout: PlacementLayout, of city: String) -> Int {
        layout.entries.filter { $0.tier.isFace && $0.id.hasPrefix(city) }.count
    }

    /// Paris under the top bar, Lyon 250 points below it: Paris's posts go
    /// to Lyon's face for its tap, and none of them stands round Lyon.
    @Test func aCityUnderTheChromeFillsNoOtherCitysFlower() {
        let candidates = Self.city("paris", at: CGPoint(x: 200, y: 0), count: 12, score: 1_000)
            + Self.city("lyon", at: CGPoint(x: 200, y: 250), count: 3, score: 100)
        let bar = CGRect(x: -2000, y: -2000, width: 4000, height: 2150)
        let layout = Self.layout(candidates, keepOut: [bar])
        #expect(layout.groups.contains { face, posts in
            face.hasPrefix("lyon") && posts.contains { $0.hasPrefix("paris") }
        }, "guard: a post of Paris is given to Lyon's face")
        #expect(Self.faces(layout, of: "paris") == 0, "Paris's posts stand round Lyon's dot")
        #expect(Self.faces(layout, of: "lyon") == 3, "Lyon's own flower")
        // The bar gone, Paris has a flower of its own.
        #expect(Self.faces(Self.layout(candidates), of: "paris") > 1)
    }

    /// A dense city alone keeps the flowers it had with no limit, from a
    /// region's zoom, where it is a few points wide, to where flowers shut:
    /// 0.15 degrees round its centre, the mock's Paris, is 14 points at zoom
    /// 6 and 109 at zoom 9.
    @Test(arguments: [3.0, 14, 27, 54, 80, 109]) func aDenseCityKeepsItsFlowers(halfWidth: Double) {
        var seed: UInt64 = 7
        func next() -> Double {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(seed >> 40) / Double(1 << 24) * 2 - 1
        }
        let posts = (0..<60).map { index in
            PlacementCandidate(
                id: "paris-\(index)", anchor: MapPoint(x: next() * halfWidth, y: next() * halfWidth),
                priority: PlacementPriority(rank: .rest, score: 1_000 - Double(index))
            )
        }
        let today = Self.layout(posts, reach: .infinity)
        #expect(!today.flowers.isEmpty, "guard: the city has flowers")
        #expect(Self.layout(posts) == today)
    }
}
