import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// The heard face's count (#3103), which the lens keeps the other faces off.
@MainActor
struct PlacementPlaceTests {
    private static func lensed(label: CGSize?) throws -> (PlacementLayout, [String: CGPoint]) {
        let points = ["f": CGPoint(x: 200, y: 200), "s": CGPoint(x: 200, y: 275), "e": CGPoint(x: 270, y: 200)]
        let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            + ["s", "e"].map { PlacementEntry(id: $0, tier: .large, offset: .zero) }
        let layout = PlacementLayout(
            entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: entries.count
        )
        var config = PlacementConfig.default
        config.heardLabel = label
        let places = Dictionary(uniqueKeysWithValues: points.map { id, point in
            (id, PlacementLens.Place(point: point, scale: 1, shape: .circle))
        })
        return (PlacementLens.apply(layout, focus: "f", places: places, config: config, freeArea: nil), points)
    }

    /// The face under the heard one steps off its count; without a count it
    /// stays a face's gap away.
    @Test func theFacesMakeRoomForTheCount() throws {
        func bottomGap(_ label: CGSize?) throws -> Double {
            let (layout, points) = try Self.lensed(label: label)
            let entry = try #require(layout.entries.first { $0.id == "s" })
            let at = try #require(points["s"])
            // The heard face's bottom to the other's top.
            return Double(at.y + entry.offset.dy) - 24 - (200 + 44)
        }
        let size = CGSize(width: 110, height: 28)
        #expect(try bottomGap(nil) < 10)
        #expect(try bottomGap(size) >= Double(MapPlaceLabelPlan.countGap + size.height), "the count is laid over it")
        // Beside the heard face, nothing changes.
        let (with, _) = try Self.lensed(label: size), (without, _) = try Self.lensed(label: nil)
        #expect(with.entries.first { $0.id == "e" } == without.entries.first { $0.id == "e" })
    }
}
