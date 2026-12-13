import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The pushing lens (#2863, the owner's device 2026-12-13, "la loupe qui
/// pousse"): the focus grows to its full size where it stands, and the faces
/// in its way step straight away from it, just enough; one pushed onto
/// another pushes that one on; one the free map's edge stops slides along
/// it; one that cannot move at all shrinks in place, as little as clears it,
/// or, too small, is pushed at 60 %.
@MainActor
struct PlacementLensTests {
    private static let config = PlacementConfig.default
    /// The free map: a band from 105 to 290 pt.
    private static let band = CGRect(x: 0, y: 105, width: 1000, height: 185)
    /// The same, 52 pt wide round the focus: `d` and `e` cannot slide.
    private static let slot = CGRect(x: 174, y: 105, width: 52, height: 185)

    /// A row of faces round a focus at (200, 200), laid at a face's size:
    /// `a` and `b` to its right in a row, `c` far below, off the free map,
    /// `d` above, near the free map's top, `e` below, near its bottom.
    private static let points: [String: CGPoint] = [
        "f": CGPoint(x: 200, y: 200), "a": CGPoint(x: 260, y: 200), "b": CGPoint(x: 318, y: 200),
        "c": CGPoint(x: 200, y: 400), "d": CGPoint(x: 200, y: 130), "e": CGPoint(x: 200, y: 262),
    ]

    private static func lensed(freeArea: CGRect = band) -> PlacementLayout {
        let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            + ["a", "b", "c", "d", "e"].map { PlacementEntry(id: $0, tier: .large, offset: .zero) }
        let layout = PlacementLayout(
            entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: entries.count
        )
        let places = points.mapValues { PlacementLens.Place(point: $0, scale: 1, shape: .circle) }
        return PlacementLens.apply(layout, focus: "f", places: places, config: config, freeArea: freeArea)
    }

    private static func entry(_ id: String, in layout: PlacementLayout) throws -> PlacementEntry {
        try #require(layout.entries.first(where: { $0.id == id }))
    }

    @Test func theFocusGrowsToItsFullSizeInPlaceAndDrawsOnTop() throws {
        let layout = Self.lensed()
        let focus = try Self.entry("f", in: layout)
        #expect(focus.tier == .topFirst && focus.diameter == nil, "full size: \(focus)")
        #expect(focus.offset == .zero, "in place")
        #expect(layout.entries.first?.id == "f", "drawn on top")
        #expect(Set(layout.entries.map(\.id)) == ["f", "a", "b", "c", "d", "e"], "no face comes or goes")
    }

    @Test func aFaceInTheWayStepsStraightAwayJustEnoughAndPushesTheNext() throws {
        let layout = Self.lensed()
        let pushed = try Self.entry("a", in: layout)
        // 44 + 24 + 6 from the focus's centre.
        #expect(abs(pushed.offset.dx - 14) < 0.01 && abs(pushed.offset.dy) < 1e-9, "a: \(pushed.offset)")
        #expect(pushed.diameter == nil, "a keeps its size")
        let next = try Self.entry("b", in: layout)
        // 24 + 24 + 2 from a, where a stands now.
        #expect(abs(next.offset.dx - 6) < 0.01 && abs(next.offset.dy) < 1e-9, "b: \(next.offset)")
        #expect(try Self.entry("c", in: layout).offset == .zero, "c, out of the way, stays")
        #expect(layout.undisplaced["a"] == .zero && layout.undisplaced["b"] == .zero, "where they were laid")
        #expect(layout.undisplaced["c"] == nil && layout.undisplaced["f"] == nil, "only what moved")
    }

    @Test func aFaceThePushWouldTakeOffTheFreeMapSlidesAlongItsEdge() throws {
        let layout = Self.lensed()
        let slid = try Self.entry("d", in: layout)
        #expect(slid.diameter == nil, "d keeps its size")
        let centre = CGPoint(x: 200 + slid.offset.dx, y: 130 + slid.offset.dy)
        #expect(abs(slid.offset.dx) > 1 && centre.y - 24 >= Self.band.minY - 1e-9, "along the edge: \(centre)")
        let gap = PlacementSpread.gap(.circle(44), at: CGVector(dx: 200, dy: 200), .circle(24),
                                      at: CGVector(dx: centre.x, dy: centre.y))
        #expect(gap >= 6 - 1e-6 && gap < 6.5, "just clear of the focus: \(gap)")
    }

    @Test func aFaceThatCannotMoveShrinksInPlaceInstead() throws {
        let layout = Self.lensed(freeArea: Self.slot)
        let shrunk = try Self.entry("d", in: layout)
        #expect(shrunk.offset == .zero, "in place: \(shrunk.offset)")
        // 70 pt from the focus's centre: 70 − 44 − 6 = 20 pt of radius.
        let diameter = try #require(shrunk.diameter)
        #expect(abs(diameter - 40) < 0.02, "as little as clears it: \(diameter)")
    }

    @Test func aFaceTooNearToShrinkEnoughIsPushedAtItsSmallestSize() throws {
        let layout = Self.lensed(freeArea: Self.slot)
        let small = try Self.entry("e", in: layout)
        let diameter = try #require(small.diameter)
        #expect(abs(diameter - 48 * 0.6) < 1e-9, "at 60 %: \(diameter)")
        // 44 + 14.4 + 6 below the focus's centre, still on the free map.
        #expect(abs(small.offset.dy - 2.4) < 0.01 && abs(small.offset.dx) < 1e-9, "e: \(small.offset)")
    }
}
