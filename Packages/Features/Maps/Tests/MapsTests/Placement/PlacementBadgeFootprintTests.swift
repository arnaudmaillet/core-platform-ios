import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A badged face's footprint counts its round badge, which hangs below it
/// (#3046): no face is laid over a neighbour's badge — in the pass, and the
/// numbers it costs the layout, printed for the issue.
struct PlacementBadgeFootprintTests {
    /// A 48-pt face's 18-pt badge: its centre 24 - 3.6 pt below the face's
    /// (#3071).
    private static let skirt = PlacementCollisionGrid.Skirt(dy: 24 - 3.6, radius: 9)

    /// A face just under a badged one — clear of the face, on its badge — is
    /// refused; beside it, it is not. Either way round.
    @Test func theGridCountsABadgeBelowItsFace() {
        var grid = PlacementCollisionGrid(minX: -200, minY: -200, maxX: 200, maxY: 200, cell: 32)
        grid.insert(x: 0, y: 0, radius: 24, skirt: Self.skirt)
        // A 24-pt face whose top is 2 pt under the face's bottom: on the badge.
        #expect(!grid.isFree(x: 0, y: 24 + 2 + 12, radius: 12, clearance: 0), "laid over the badge")
        // Off to the side, clear of both.
        #expect(grid.isFree(x: 40, y: 24 + 2 + 12, radius: 12, clearance: 0))
        // Without the badge, it fits.
        var bare = PlacementCollisionGrid(minX: -200, minY: -200, maxX: 200, maxY: 200, cell: 32)
        bare.insert(x: 0, y: 0, radius: 24)
        #expect(bare.isFree(x: 0, y: 24 + 2 + 12, radius: 12, clearance: 0))
        // The candidate's own badge counts too: a badged face just above a
        // placed one.
        var below = PlacementCollisionGrid(minX: -200, minY: -200, maxX: 200, maxY: 200, cell: 32)
        below.insert(x: 0, y: 24 + 2 + 12, radius: 12)
        #expect(!below.isFree(x: 0, y: 0, radius: 24, clearance: 0, skirt: Self.skirt))
        #expect(below.isFree(x: 0, y: 0, radius: 24, clearance: 0))
    }

    /// The chrome keeps clear of a badge as of its face.
    @Test func theKeepOutCountsTheBadge() {
        let bar = [CGRect(x: -100, y: 27, width: 200, height: 40)]
        let outline = PlacementFlower.Outline.circle(24)
        #expect(PlacementProjection.clears(bar, outline, at: .zero))
        #expect(!PlacementProjection.clears(bar, outline, at: .zero, skirt: Self.skirt))
    }

    /// Every face badged: no placed face covers another's badge, on the
    /// churn suites' fields — and what it costs, against the same fields
    /// unbadged (printed: the issue asks for the numbers).
    @Test(arguments: PlacementFixtures.Scene.allCases)
    func noFaceCoversANeighboursBadge(scene: PlacementFixtures.Scene) {
        let camera = scene.camera
        let plain = scene.candidates
        let badged = plain.map { candidate -> PlacementCandidate in
            var shape = candidate.shape
            shape.isBadged = true
            return PlacementCandidate(id: candidate.id, anchor: candidate.anchor, priority: candidate.priority,
                                      shape: shape)
        }
        let before = PlacementEngine.layout(camera.snapshot(PlacementIndex(plain)))
        let index = PlacementIndex(badged)
        let after = PlacementEngine.layout(camera.snapshot(index))
        let config = PlacementConfig.default
        let faces = after.entries.compactMap { entry -> (id: String, centre: CGPoint, radius: Double)? in
            guard entry.tier.isFace, let slot = index.slot(of: entry.id),
                  let point = camera.projection.screenPoint(index.candidates[slot].anchor) else { return nil }
            let radius = entry.diameter.map { $0 / 2 } ?? config.radius(of: entry.tier)
            return (entry.id, CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy), radius)
        }
        var covered: [String] = []
        for face in faces {
            let diameter = MapFaceMark.diameter(faceDiameter: face.radius * 2)
            guard face.radius * 2 >= MapFaceMark.minimumFaceDiameter else { continue }
            let badge = CGPoint(x: face.centre.x,
                                y: face.centre.y + MapFaceMark.centreOffset(halfHeight: face.radius, diameter: diameter))
            for other in faces where other.id != face.id {
                let gap = Double(hypot(other.centre.x - badge.x, other.centre.y - badge.y)) - other.radius - diameter / 2
                if gap < -1e-6 { covered.append("\(face.id) under \(other.id) by \(-gap)") }
            }
        }
        #expect(covered.isEmpty, "\(scene): \(covered.count) badges covered: \(covered.prefix(3))")
        let count = { (layout: PlacementLayout) in layout.entries.filter(\.tier.isFace).count }
        let kept = Set(before.entries.filter(\.tier.isFace).map(\.id))
            .intersection(after.entries.filter(\.tier.isFace).map(\.id)).count
        print("[3046] \(scene): faces \(count(before)) → \(count(after)), \(kept) kept as faces, dots "
            + "\(before.entries.count - count(before)) → \(after.entries.count - count(after))")
    }
}
