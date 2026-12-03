import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// **NO TWO PLACED MARKERS OVERLAP, EVER** (#2627's first criterion).
///
/// A property test: seeded random fields of 50 to 5,000 markers at random
/// zooms, from scratch and from a previous layout (the hysteresis keeps
/// slots with no gap, so it is the path most likely to let one slip).
struct PlacementNoOverlapTests {
    /// Overlap below this is floating-point noise, not a drawn overlap.
    private static let tolerance = 1e-6

    private struct Trial {
        let index: PlacementIndex
        let camera: PlacementTestCamera
    }

    private static func trial(seed: UInt64) -> Trial {
        var random = PlacementSeededGenerator(seed: seed)
        let count = 50 + Int(random.next() % 4951)
        let zoom = 1 + random.unit() * 16
        let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: zoom)
        // The field spans one to six screens, so it is sometimes sparse and
        // sometimes packed far past what fits.
        let spread = camera.visible.width * (0.5 + random.unit() * 2.5)
        let candidates = PlacementFixtures.field(
            count: count, centre: camera.centre, spread: spread, hotspots: 1 + Int(random.next() % 20), seed: seed
        )
        return Trial(index: PlacementIndex(candidates), camera: camera)
    }

    private static func check(_ layout: PlacementLayout, _ trial: Trial, camera: PlacementTestCamera, seed: UInt64) {
        let circles = PlacementFixtures.circles(layout, index: trial.index, projection: camera.projection)
        let worst = PlacementFixtures.worstOverlap(circles)
        #expect(worst.depth <= tolerance, "seed \(seed): \(worst.pair) overlap by \(worst.depth) pt")
        #expect(Set(layout.entries.map(\.id)).count == layout.entries.count, "seed \(seed): an id placed twice")
        let config = PlacementConfig.default
        #expect(layout.entries.filter(\.tier.isFace).count <= config.maxFaces, "seed \(seed): faces past the cap")
        #expect(layout.entries.filter { $0.tier == .dot }.count <= config.maxDots, "seed \(seed): dots past the cap")
        for entry in layout.entries {
            let reach = config.radius(of: entry.tier) * config.maxDisplacement + 0.5
            #expect(hypot(entry.offset.dx, entry.offset.dy) <= reach, "seed \(seed): \(entry.id) displaced too far")
        }
    }

    @Test(arguments: Array(UInt64(1)...UInt64(24)))
    func noTwoPlacedMarkersOverlapOnARandomFieldFromScratch(seed: UInt64) {
        let trial = Self.trial(seed: seed)
        let layout = PlacementEngine.layout(trial.camera.snapshot(trial.index))
        #expect(!layout.entries.isEmpty, "seed \(seed): nothing placed")
        Self.check(layout, trial, camera: trial.camera, seed: seed)
    }

    @Test(arguments: Array(UInt64(101)...UInt64(116)))
    func noTwoPlacedMarkersOverlapWhenTheLastLayoutIsKeptAcrossAZoom(seed: UInt64) {
        let trial = Self.trial(seed: seed)
        var random = PlacementSeededGenerator(seed: seed &* 31)
        let first = PlacementEngine.layout(trial.camera.snapshot(trial.index))
        // Out or in by up to a whole zoom: kept slots now stand closer
        // together, or farther apart, than when they were placed.
        let step = (random.unit() * 2 - 1)
        let camera = trial.camera.zoomed(by: step)
        let second = PlacementEngine.layout(camera.snapshot(trial.index, previous: first))
        Self.check(second, trial, camera: camera, seed: seed)
    }

    @Test func nothingPastTheGlobesHorizonIsPlaced() {
        let globe = MapGlobeProjection(center: .init(latitude: 48.85, longitude: 2.35))
        let projection = PlacementProjection.globe(
            globe, screenCentre: CGPoint(x: 196, y: 426), pointsPerMapPoint: 512 * exp2(1.0) / WebMercator.worldSide
        )
        let near = PlacementCandidate(
            id: "paris", anchor: MapPoint(.init(latitude: 48.85, longitude: 2.35)),
            priority: PlacementPriority(rank: .rest)
        )
        let far = PlacementCandidate(
            id: "auckland", anchor: MapPoint(.init(latitude: -36.85, longitude: 174.76)),
            priority: PlacementPriority(rank: .friend)
        )
        let snapshot = PlacementSnapshot(
            index: PlacementIndex([near, far]), region: .world, projection: projection
        )
        let layout = PlacementEngine.layout(snapshot)
        #expect(layout.entries.map(\.id) == ["paris"])
        #expect(layout.considered == 1)
    }
}
