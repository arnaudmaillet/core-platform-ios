import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A post that stands for a whole city or country in the placement (#3103):
/// at the place's centre or not at all, after every post at a point; and the
/// heard face's count, which the lens keeps the other faces off.
@MainActor
struct PlacementPlaceTests {
    private static func candidate(
        _ id: String, dx: Double = 0, dy: Double = 0, rank: PlacementClass = .rest, score: Double = 0
    ) -> PlacementCandidate {
        let camera = PlacementTestCamera(centre: PlacementFixtures.france, zoom: 5)
        return PlacementCandidate(
            id: id, anchor: MapPoint(
                x: PlacementFixtures.france.x + dx / camera.scale, y: PlacementFixtures.france.y + dy / camera.scale
            ), priority: PlacementPriority(rank: rank, score: score)
        )
    }

    private static func layout(_ candidates: [PlacementCandidate], previous: PlacementLayout? = nil) -> PlacementLayout {
        PlacementEngine.layout(
            PlacementTestCamera(centre: PlacementFixtures.france, zoom: 5)
                .snapshot(PlacementIndex(candidates), previous: previous)
        )
    }

    /// A post at a point wins the spot, however liked the City one is; the
    /// City post is never drawn elsewhere, not even a little aside.
    @Test func aPlacesPostNeverMovesOffItsCentre() throws {
        let alone = Self.layout([Self.candidate("city", rank: .place)])
        #expect(alone.entries.map(\.offset) == [.zero] && alone.entries[0].tier == .large)

        for dx in stride(from: 0.0, through: 60, by: 6) {
            let crowd = [Self.candidate("street", dx: dx), Self.candidate("city", rank: .place, score: 9_999)]
            var layout = Self.layout(crowd)
            for _ in 0..<3 {
                #expect(layout.entries.first?.id == "street", "at \(dx) pt")
                #expect(layout.entries.first { $0.id == "street" }?.offset == .zero)
                let city = layout.entries.first { $0.id == "city" }
                #expect(city?.offset ?? .zero == .zero, "moved aside at \(dx) pt")
                layout = Self.layout(crowd, previous: layout)
            }
        }
        // A street post in its place would have moved aside.
        let moved = stride(from: 0.0, through: 60, by: 6).contains { dx in
            Self.layout([Self.candidate("a", dx: dx), Self.candidate("b")]).entries.contains { $0.offset != .zero }
        }
        #expect(moved, "precondition")
    }

    private static func lensed(label: CGSize?, isPlace: Bool = false) throws -> (PlacementLayout, [String: CGPoint]) {
        let points = ["f": CGPoint(x: 200, y: 200), "s": CGPoint(x: 200, y: 275), "e": CGPoint(x: 270, y: 200)]
        let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            + ["s", "e"].map { PlacementEntry(id: $0, tier: .large, offset: .zero) }
        let layout = PlacementLayout(
            entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: entries.count
        )
        var config = PlacementConfig.default
        config.heardLabel = label
        let places = Dictionary(uniqueKeysWithValues: points.map { id, point in
            (id, PlacementLens.Place(point: point, scale: 1, shape: .circle, isPlace: isPlace && id == "s"))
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

    /// The heard face grows into a place's face: it shrinks where it stands.
    @Test func theLensNeverPushesAPlacesFace() throws {
        let (layout, _) = try Self.lensed(label: CGSize(width: 110, height: 28), isPlace: true)
        let entry = try #require(layout.entries.first { $0.id == "s" })
        #expect(entry.offset == .zero && (entry.diameter ?? 48) < 48)
    }
}
