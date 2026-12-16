#if DEBUG
import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The map's debug overlay (#2981), the face changes: classified from the
/// layouts alone, and the placement lays the same faces with them read.
struct MapDebugFaceChangesTests {
    // MARK: - The face changes

    private func entry(_ id: String, _ tier: PlacementTier, _ dx: CGFloat = 0) -> PlacementEntry {
        PlacementEntry(id: id, tier: tier, offset: CGVector(dx: dx, dy: 0))
    }

    /// Grew into the three, down a rank of the three, shrank for room,
    /// appeared, appeared as a petal, left into a city's face, left for
    /// room; a face laid elsewhere at its size is a move, not a change.
    @Test func eachFaceChangeIsClassifiedWithItsReason() {
        let region = MapRect(x: 0, y: 0, width: 1, height: 1)
        let old = PlacementLayout(
            entries: [entry("a", .large), entry("b", .medium), entry("c", .large), entry("d", .small),
                      entry("g", .large), entry("h", .medium), entry("r", .topFirst)],
            region: region, considered: 7
        )
        var new = PlacementLayout(
            entries: [entry("a", .topFirst), entry("b", .small), entry("e", .medium), entry("f", .medium),
                      entry("g", .large, 10), entry("h", .medium, 1), entry("r", .topThird)],
            region: region, considered: 8, groups: ["a": ["c"]]
        )
        new.flowers = ["e": ["e", "f"]]
        let (changes, churn) = MapDebugFaceChanges.diff(from: old, to: new)
        let byID = Dictionary(uniqueKeysWithValues: changes.map { ($0.id, $0) })
        #expect(byID["a"]?.kind == .grew && byID["a"]?.reason == .topThree)
        #expect(byID["r"]?.kind == .shrank && byID["r"]?.reason == .topThree, "a rank of the three is the three's")
        #expect(byID["b"]?.kind == .shrank && byID["b"]?.reason == .room)
        #expect(byID["e"]?.kind == .appeared && byID["e"]?.reason == .room)
        #expect(byID["f"]?.kind == .appeared && byID["f"]?.reason == .petal)
        #expect(byID["c"]?.kind == .left && byID["c"]?.reason == .collapsed(into: "a", flower: false))
        #expect(byID["d"]?.kind == .left && byID["d"]?.reason == .room)
        #expect(byID["g"] == nil && byID["h"] == nil, "a move or a nudge counted as a change")
        #expect(churn == MapDebugFaceChanges.Churn(grew: 1, shrank: 2, appeared: 2, left: 2, moved: 1))
        #expect(changes.map(\.id) == ["a", "b", "e", "f", "r", "c", "d"], "not in the layouts' order")
    }

    /// A face that left into a flower's anchor says so; a petal grown back
    /// to a face's size grew because it is no petal any more.
    @Test func aFlowerCollapseAndAPetalsReturnAreNamed() {
        let region = MapRect(x: 0, y: 0, width: 1, height: 1)
        var petal = entry("p", .large)
        petal.diameter = 20
        var old = PlacementLayout(entries: [entry("k", .large), petal, entry("q", .large)], region: region, considered: 3)
        old.flowers = ["k": ["k", "p"]]
        var new = PlacementLayout(entries: [entry("k", .large), entry("p", .large)], region: region, considered: 3,
                                  groups: ["k": ["q"]])
        new.flowers = ["k": ["k"]]
        let changes = MapDebugFaceChanges.diff(from: old, to: new).changes
        #expect(changes.first { $0.id == "p" }?.kind == .grew)
        #expect(changes.first { $0.id == "p" }?.reason == .petal)
        #expect(changes.first { $0.id == "q" }?.reason == .collapsed(into: "k", flower: true))
    }

    /// The face changes are read from the layouts the pass gives, which
    /// they never touch: the same passes, chained, with the overlay reading
    /// each or not.
    @Test func everyLayerOnThePlacementLaysTheSameFaces() {
        let index = PlacementIndex(PlacementFixtures.Scene.denseCity.candidates)
        var camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 13)
        var plain: PlacementLayout?
        var read: PlacementLayout?
        var churn = 0
        for _ in 0..<4 {
            let next = PlacementEngine.layouts(camera.snapshot(index, previous: plain))
            let observed = PlacementEngine.layouts(camera.snapshot(index, previous: read))
            churn += MapDebugFaceChanges.diff(from: read, to: observed.shown).churn.total
            #expect(observed == next)
            plain = next.resting
            read = observed.resting
            camera = camera.zoomed(by: 0.4)
        }
        #expect(churn > 0, "the overlay read no change over four zooms")
    }
}
#endif
