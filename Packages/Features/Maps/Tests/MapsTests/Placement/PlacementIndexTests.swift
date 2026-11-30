import Foundation
import Testing
@testable import Maps

/// The KD-tree answers exactly what a scan of every point would.
struct PlacementKDTreeTests {
    private static func points(_ count: Int, seed: UInt64, duplicates: Bool) -> [MapPoint] {
        var random = PlacementSeededGenerator(seed: seed)
        var points: [MapPoint] = []
        for _ in 0..<count {
            if duplicates, let repeated = points.last, random.next() % 4 == 0 {
                // A venue: many posts on one coordinate.
                points.append(repeated)
            } else {
                points.append(MapPoint(x: random.unit() * 10_000, y: random.unit() * 10_000))
            }
        }
        return points
    }

    @Test(arguments: [(0, false), (1, false), (63, false), (64, false), (65, false), (2_000, false), (5_000, true)])
    func aRangeQueryFindsExactlyThePointsInside(count: Int, duplicates: Bool) {
        let points = Self.points(count, seed: UInt64(count) + 1, duplicates: duplicates)
        let tree = PlacementKDTree(points: points)
        var random = PlacementSeededGenerator(seed: 77)
        for _ in 0..<40 {
            let rect = MapRect(
                x: random.unit() * 9_000, y: random.unit() * 9_000,
                width: random.unit() * 3_000, height: random.unit() * 3_000
            )
            let expected = points.indices.filter { rect.contains(points[$0]) }.map { Int32($0) }
            #expect(tree.items(in: rect).sorted() == expected, "\(count) points, \(rect)")
        }
        #expect(tree.items(in: MapRect(x: -1, y: -1, width: 10_002, height: 10_002)).count == count)
    }

    @Test func theIndexAnswersTheSlotsInARegionInPriorityOrder() {
        let index = PlacementIndex([
            PlacementCandidate(id: "far", anchor: MapPoint(x: 900, y: 900), priority: PlacementPriority(rank: .friend)),
            PlacementCandidate(id: "rest", anchor: MapPoint(x: 10, y: 10), priority: PlacementPriority(rank: .rest)),
            PlacementCandidate(
                id: "recent", anchor: MapPoint(x: 20, y: 20), priority: PlacementPriority(rank: .recent)
            ),
        ])
        let slots = index.slots(in: MapRect(x: 0, y: 0, width: 100, height: 100))
        #expect(slots.map { index.candidates[$0].id } == ["recent", "rest"])
        #expect(index.slot(of: "far") == 0)
        #expect(index.slot(of: "nobody") == nil)
    }
}

/// When a pass runs: data, the featured post, zoom bands, the globe's 10 Hz
/// and rest — never on a pan of the flat map.
struct PlacementScheduleTests {
    private static let visible = MapRect(x: 1_000, y: 1_000, width: 100, height: 200)
    private static let region = PlacementRegion.covering(visible: visible, overscan: 0.25)

    private static func camera(
        zoom: Double = 13.04, visible: MapRect = visible, globe: Bool = false, moving: Bool = false, time: Double = 0
    ) -> PlacementCamera {
        PlacementCamera(zoom: zoom, visible: visible, isGlobe: globe, isMoving: moving, time: time)
    }

    private static func run(_ camera: PlacementCamera) -> PlacementRun {
        PlacementRun(camera: camera, region: region, dataVersion: 3, featuredID: "f")
    }

    private static func decide(_ last: PlacementRun?, _ camera: PlacementCamera, data: Int = 3,
                               featured: String? = "f") -> PlacementDecision {
        PlacementSchedule.decide(last: last, camera: camera, dataVersion: data, featuredID: featured)
    }

    @Test func theFirstPassAndEveryChangeOfInputRuns() {
        let last = Self.run(Self.camera())
        #expect(Self.decide(nil, Self.camera()) == .run(.firstPass))
        #expect(Self.decide(last, Self.camera(), data: 4) == .run(.dataChanged))
        #expect(Self.decide(last, Self.camera(), featured: "g") == .run(.featuredChanged))
        #expect(Self.decide(last, Self.camera(globe: true)) == .run(.projectionChanged))
        #expect(Self.decide(last, Self.camera()) == .reuse)
    }

    @Test func aZoomRunsOnceItCrossesABandOfATenth() {
        let last = Self.run(Self.camera(zoom: 13.04, moving: true))
        #expect(Self.decide(last, Self.camera(zoom: 13.09, moving: true)) == .reuse)
        #expect(Self.decide(last, Self.camera(zoom: 13.11, moving: true)) == .run(.zoomBandCrossed))
        #expect(Self.decide(last, Self.camera(zoom: 12.99, moving: true)) == .run(.zoomBandCrossed))
        #expect(PlacementSchedule.zoomBand(13.04, step: 0.1) == 130)
        #expect(PlacementSchedule.zoomBand(-0.05, step: 0.1) == -1)
    }

    @Test func atRestAPassMadeWhileZoomingRunsOnceMore() {
        let last = Self.run(Self.camera(zoom: 13.04, moving: true))
        #expect(Self.decide(last, Self.camera(zoom: 13.07, moving: false)) == .run(.atRest))
        // A pan alone, at the same zoom, needs nothing at rest.
        #expect(Self.decide(last, Self.camera(zoom: 13.04, moving: false)) == .reuse)
    }

    @Test func theGlobeRunsAtMostTenTimesASecondWhileItTurns() {
        let last = Self.run(Self.camera(globe: true, moving: true, time: 10))
        #expect(Self.decide(last, Self.camera(globe: true, moving: true, time: 10.05)) == .reuse)
        #expect(Self.decide(last, Self.camera(globe: true, moving: true, time: 10.1)) == .run(.globeTick))
        #expect(Self.decide(last, Self.camera(globe: true, moving: false, time: 10.02)) == .run(.atRest))
        let still = Self.run(Self.camera(globe: true, moving: false, time: 10))
        #expect(Self.decide(still, Self.camera(globe: true, moving: false, time: 20)) == .reuse)
    }

    @Test func theFlatMapRunsWhenTheScreenLeavesTheRegion() {
        let last = Self.run(Self.camera(moving: true))
        let inside = MapRect(x: 1_010, y: 1_020, width: 100, height: 200)
        #expect(Self.decide(last, Self.camera(visible: inside, moving: true)) == .reuse)
        let outside = MapRect(x: 1_400, y: 1_000, width: 100, height: 200)
        #expect(Self.decide(last, Self.camera(visible: outside, moving: true)) == .run(.leftRegion))
    }
}
