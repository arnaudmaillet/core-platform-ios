import CoreGraphics
import Foundation
import Testing
@testable import Maps

/// A candidate standing at `point` on `camera`'s screen.
private func candidate(
    _ id: String, at point: CGPoint, on camera: PlacementTestCamera, score: Double = 0
) -> PlacementCandidate {
    let visible = camera.visible
    let anchor = MapPoint(x: visible.minX + point.x / camera.scale, y: visible.minY + point.y / camera.scale)
    return PlacementCandidate(id: id, anchor: anchor, priority: PlacementPriority(rank: .rest, score: score))
}

/// The room `size` big centred on `entry`'s face, on `camera`'s screen.
private func room(
    _ size: CGSize, around entry: PlacementEntry, index: PlacementIndex, camera: PlacementTestCamera
) -> CGRect? {
    guard let slot = index.slot(of: entry.id),
          let point = camera.projection.screenPoint(index.candidates[slot].anchor) else { return nil }
    let centre = CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy)
    return CGRect(
        x: centre.x - size.width / 2, y: centre.y - size.height / 2, width: size.width, height: size.height
    )
}

/// The placement's room (#2629): the featured face keeps its slot, no other
/// centre lies in the room round it, and the neighbours that made room go
/// back to their slots once it goes. The featured view over the faces is
/// gone (#2645); the room and its resting chain stay in the placement, which
/// the top three's tiers ride (`PlacementEngine.layouts`).
struct PlacementRoomTests {
    let camera = PlacementTestCamera(centre: PlacementFixtures.paris, zoom: 14)
    let grown = CGSize(width: 168, height: 168)

    var field: [PlacementCandidate] {
        PlacementFixtures.field(count: 600, centre: camera.centre, spread: camera.visible.width * 0.5, seed: 2629)
    }

    /// The face placed nearest the screen's centre in `layout`.
    func central(_ layout: PlacementLayout, index: PlacementIndex) -> PlacementEntry? {
        let centre = CGPoint(x: PlacementTestCamera.screen.width / 2, y: PlacementTestCamera.screen.height / 2)
        let circles = PlacementFixtures.circles(layout, index: index, projection: camera.projection)
        let faces = Dictionary(uniqueKeysWithValues: layout.entries.filter { $0.tier.isFace }.map { ($0.id, $0) })
        let nearest = circles.filter { faces[$0.id] != nil }.min {
            hypot($0.x - centre.x, $0.y - centre.y) < hypot($1.x - centre.x, $1.y - centre.y)
        }
        return nearest.flatMap { faces[$0.id] }
    }

    @Test func theFeaturedFaceKeepsItsSlotAndIsLarge() {
        let index = PlacementIndex([
            candidate("f", at: CGPoint(x: 200, y: 400), on: camera),
            candidate("o", at: CGPoint(x: 320, y: 600), on: camera, score: 9),
        ])
        let previous = PlacementLayout(entries: [
            PlacementEntry(id: "o", tier: .large, offset: .zero),
            PlacementEntry(id: "f", tier: .medium, offset: CGVector(dx: 10, dy: -6)),
        ], region: camera.region(), considered: 2)
        let layouts = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: "f", previous: previous).with(room: grown, previous: previous)
        )
        for layout in [layouts.shown, layouts.resting] {
            #expect(layout.entries.first == PlacementEntry(id: "f", tier: .large, offset: CGVector(dx: 10, dy: -6)))
        }
    }

    @Test func noOtherCentreLiesInTheGrownViewsRoomAndNeighboursAreNudgedRatherThanHidden() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let featured = try #require(central(first, index: index))
        let layouts = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: featured.id, previous: first).with(room: grown, previous: first)
        )
        let shown = layouts.shown
        let kept = try #require(shown.entries.first)
        #expect(kept.id == featured.id && kept.offset == featured.offset)
        let area = try #require(room(grown, around: kept, index: index, camera: camera))
        let circles = PlacementFixtures.circles(shown, index: index, projection: camera.projection)
        let inside = circles.filter { $0.id != featured.id && area.contains(CGPoint(x: $0.x, y: $0.y)) }
        #expect(inside.isEmpty, "\(inside.count) centres under the view: \(inside.prefix(3).map(\.id))")
        #expect(PlacementFixtures.worstOverlap(circles).depth < 1e-6)
        // Faces standing just inside the room's edge were moved out of it,
        // not hidden: the neighbours make room.
        let resting = Dictionary(uniqueKeysWithValues: layouts.resting.entries.map { ($0.id, $0) })
        let nudged = shown.entries.filter { entry in
            guard let before = resting[entry.id], entry.id != featured.id else { return false }
            return before.offset != entry.offset
        }
        #expect(!nudged.isEmpty, "no neighbour moved out of the room")
        // The resting layout is the pass without the room.
        let plain = PlacementEngine.layout(camera.snapshot(index, featuredID: featured.id, previous: first))
        #expect(layouts.resting == plain)
    }

    @Test func theNeighboursGoBackToTheirSlotsOnceTheRoomGoes() throws {
        let index = PlacementIndex(field)
        let first = PlacementEngine.layout(camera.snapshot(index))
        let featured = try #require(central(first, index: index))
        let made = PlacementEngine.layouts(
            camera.snapshot(index, featuredID: featured.id, previous: first).with(room: grown, previous: first)
        )
        let moved = made.shown.entries.filter { made.resting.entries.contains($0) == false }.map(\.id)
            + made.resting.entries.filter { entry in !made.shown.entries.contains { $0.id == entry.id } }.map(\.id)
        #expect(!moved.isEmpty)
        // The fold is over: no featured post, no room, from the resting layout.
        let back = PlacementEngine.layouts(camera.snapshot(index, previous: made.resting)).shown
        let resting = Dictionary(uniqueKeysWithValues: made.resting.entries.map { ($0.id, $0) })
        let now = Dictionary(uniqueKeysWithValues: back.entries.map { ($0.id, $0) })
        for id in Set(moved) where id != featured.id {
            #expect(now[id] == resting[id], "\(id) did not go back to its slot")
        }
    }

    @Test func aNewRoomOrANewShapeRerunsThePassAndTheSameRoomDoesNot() {
        let camera = PlacementCamera(
            zoom: 14, visible: self.camera.visible, isGlobe: false, isMoving: false, time: 10
        )
        let last = PlacementRun(
            camera: camera, region: self.camera.region(), dataVersion: 1, featuredID: "f", featuredRoom: grown
        )
        func decide(_ room: CGSize?) -> PlacementDecision {
            PlacementSchedule.decide(last: last, camera: camera, dataVersion: 1, featuredID: "f", featuredRoom: room)
        }
        #expect(decide(grown) == .reuse)
        #expect(decide(CGSize(width: 126, height: 224)) == .run(.featuredChanged))
        #expect(decide(nil) == .run(.featuredChanged))
    }
}
