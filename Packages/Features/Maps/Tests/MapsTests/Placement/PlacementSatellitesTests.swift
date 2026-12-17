import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

/// The crown round the heard face (#2982, the owner 2026-12-16): each
/// satellite seated on its way's axis just outside the heard face, wholly
/// inside its way's 45° sector; slid out along its axis when its seat is
/// taken; no satellite when no seat on its axis will do, its way's next
/// candidate trying; the heard pill over the heard face, never wider than it.
@MainActor
struct PlacementSatellitesTests {
    // MARK: - The seat

    /// Half a way's sector, 22.5°.
    static let halfSector = 22.5 * Double.pi / 180

    /// Whether `own` at `distance` along the unit `way` lies wholly inside
    /// the way's 45° sector, `slack` points aside: each corner disc inside
    /// both edges. An independent check of `sectorDistance`.
    static func isInsideSector(
        _ own: PlacementSpread.Outline, at distance: Double, along way: (x: Double, y: Double), slack: Double = 1e-6
    ) -> Bool {
        let corner = min(own.corner, own.halfWidth, own.halfHeight)
        let insideX = own.halfWidth - corner, insideY = own.halfHeight - corner
        let edges = [-halfSector, halfSector].map { turn in
            (x: way.x * cos(turn) - way.y * sin(turn), y: way.x * sin(turn) + way.y * cos(turn))
        }
        for edge in edges {
            // The edge's normal toward the axis.
            let turned = (x: edge.y, y: -edge.x)
            let toward = turned.x * way.x + turned.y * way.y > 0
            let normal = toward ? turned : (x: -turned.x, y: -turned.y)
            for signX in [-1.0, 1.0] {
                for signY in [-1.0, 1.0] {
                    let x = way.x * distance + signX * insideX, y = way.y * distance + signY * insideY
                    if x * normal.x + y * normal.y < corner - slack { return false }
                }
            }
        }
        return true
    }

    /// A circle's least distance in its sector: its radius over the sine of
    /// 22.5°; a wide tile's, found exactly — inside there, not half a point
    /// nearer.
    @Test func theSectorDistanceIsTheLeastThatKeepsTheOutlineInsideItsSector() {
        let east = (x: 1.0, y: 0.0)
        let circle = PlacementSatellites.sectorDistance(along: east, own: .circle(30))
        #expect(abs(circle - 30 / sin(Self.halfSector)) < 1e-9, "\(circle)")
        let diagonal = 0.5.squareRoot()
        let tile = PlacementSpread.Outline(halfWidth: 50, halfHeight: 20, corner: 10)
        for way in [(x: 0.0, y: -1.0), (x: diagonal, y: -diagonal), (x: -1.0, y: 0.0)] {
            let least = PlacementSatellites.sectorDistance(along: way, own: tile)
            #expect(Self.isInsideSector(tile, at: least, along: way), "\(way)")
            #expect(Self.isInsideSector(tile, at: least + 40, along: way), "farther out stays inside: \(way)")
            #expect(!Self.isInsideSector(tile, at: least - 0.5, along: way), "\(way)")
        }
    }

    /// The seat is on the axis, the satellite's outline the crown's gap off
    /// the heard face's — or farther, where its sector holds it out.
    @Test func aSatelliteIsSeatedOnItsAxisJustOutsideTheHeardFaceInsideItsSector() {
        let east = CGVector(dx: 1, dy: 0)
        let seat = PlacementSatellites.seat(round: .zero, axis: east, own: .circle(30), heard: .circle(44), gap: 8)
        #expect(abs(seat.x - 82) < 1e-6 && seat.y == 0, "44 + 8 + 30: \(seat)")
        // Round a small heard face, the gap would bring it into the
        // neighbours' sectors: the sector holds it out.
        let small = PlacementSatellites.seat(round: .zero, axis: east, own: .circle(30), heard: .circle(10), gap: 8)
        #expect(abs(small.x - 30 / sin(Self.halfSector)) < 1e-6 && small.y == 0)
        // On a diagonal, round a tall media: on the axis, the gap kept.
        let media = PlacementSpread.Outline(halfWidth: 67, halfHeight: 84, corner: 20)
        let axis = CGVector(dx: 1, dy: -1)
        let centre = CGPoint(x: 200, y: 400)
        let diagonal = PlacementSatellites.seat(round: centre, axis: axis, own: .circle(30), heard: media, gap: 8)
        #expect(abs((diagonal.x - centre.x) + (diagonal.y - centre.y)) < 1e-6, "on the axis: \(diagonal)")
        let gap = PlacementSpread.gap(
            .circle(30), at: CGVector(dx: diagonal.x, dy: diagonal.y), media, at: CGVector(dx: centre.x, dy: centre.y)
        )
        #expect(gap >= 8 - 1e-6 && gap < 8.01, "\(gap)")
    }

    // MARK: - In the lens

    /// The heard face `f` at (200, 200), grown to 88 pt; `s` and `r` laid
    /// far to the east, its candidates on the east axis, `r` at half scale.
    static func lensed(chrome: [CGRect], candidates: [String] = ["s"]) -> PlacementLayout {
        let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            + ["s", "r"].map { PlacementEntry(id: $0, tier: .large, offset: .zero) }
        let layout = PlacementLayout(
            entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: entries.count
        )
        let places: [String: PlacementLens.Place] = [
            "f": .init(point: CGPoint(x: 200, y: 200), scale: 1, shape: .circle),
            "s": .init(point: CGPoint(x: 400, y: 200), scale: 1, shape: .circle),
            "r": .init(point: CGPoint(x: 430, y: 260), scale: 0.5, shape: .circle),
        ]
        let crown = PlacementSatellites(
            heard: "f", ways: [.init(axis: CGVector(dx: 1, dy: 0), candidates: candidates)]
        )
        let free = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        return PlacementLens.apply(
            layout, focus: "f", places: places, config: .default, freeArea: free, satellites: crown, chrome: chrome
        )
    }

    static func centre(_ id: String, in layout: PlacementLayout, from point: CGPoint) throws -> CGPoint {
        let entry = try #require(layout.entries.first { $0.id == id })
        return CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy)
    }

    /// Free, its seat: on the axis, at the satellites' size, its true point
    /// tethered.
    @Test func aFreeSeatTakesTheSatellite() throws {
        let layout = Self.lensed(chrome: [])
        let centre = try Self.centre("s", in: layout, from: CGPoint(x: 400, y: 200))
        #expect(abs(centre.x - 282) < 0.01 && abs(centre.y - 200) < 1e-9, "44 + 8 + 30 east: \(centre)")
        #expect(layout.entries.first { $0.id == "s" }?.diameter == PlacementConfig.default.satelliteDiameter)
        #expect(layout.crown.seated == ["s": CGVector(dx: 1, dy: 0)] && layout.crown.heard == "f")
        #expect(layout.tethers.contains("s"))
    }

    /// Its seat taken (the chrome): slid out along its axis, never off it,
    /// just clear.
    @Test func aTakenSeatSlidesTheSatelliteOutAlongItsAxis() throws {
        let layout = Self.lensed(chrome: [CGRect(x: 250, y: 150, width: 60, height: 100)])
        let centre = try Self.centre("s", in: layout, from: CGPoint(x: 400, y: 200))
        #expect(abs(centre.y - 200) < 1e-9, "on its axis: \(centre)")
        #expect(centre.x >= 340 - 1e-6 && centre.x < 341, "just clear of the chrome: \(centre)")
        #expect(layout.crown.seated["s"] == CGVector(dx: 1, dy: 0) && layout.crown.unseated.isEmpty)
    }

    /// No seat on its axis within reach: no satellite — laid as any face,
    /// its refusal noted — and its way takes its next candidate that can be
    /// seated (`r`, smaller at half scale, passes under the chrome).
    @Test func aSatelliteWithNoSeatOnItsAxisIsNoneAndItsWayTakesTheNext() throws {
        let strip = [CGRect(x: 230, y: 150, width: 800, height: 30)]
        let alone = Self.lensed(chrome: strip)
        #expect(alone.crown.seated.isEmpty)
        #expect(alone.crown.unseated.map(\.id) == ["s"] && alone.crown.unseated.first?.by == "chrome→chrome")
        let laid = try #require(alone.entries.first { $0.id == "s" })
        #expect(laid.offset == .zero && laid.diameter == nil, "laid as any face: \(laid)")
        #expect(!alone.tethers.contains("s"))
        let next = Self.lensed(chrome: strip, candidates: ["s", "r"])
        #expect(next.crown.seated == ["r": CGVector(dx: 1, dy: 0)])
        #expect(next.crown.unseated.map(\.id) == ["s"])
        let seated = try Self.centre("r", in: next, from: CGPoint(x: 430, y: 260))
        #expect(abs(seated.y - 200) < 1e-9 && seated.x > 244, "on the east axis, off the heard face: \(seated)")
    }

    /// A satellite another lies on the path to is dropped, the nearer kept
    /// (`dropBlocked`): its measure, the outline's distance to the segment
    /// from the heard face's centre — negative where it crosses it.
    @Test func anOutlineOnThePathMeasuresUnderTheGap() {
        let start = CGPoint.zero, end = CGPoint(x: 100, y: 0)
        let across = PlacementSatellites.distance(of: .circle(10), at: CGPoint(x: 50, y: 5), toSegment: start, end)
        #expect(abs(across + 5) < 1e-6, "crossing it: \(across)")
        let beside = PlacementSatellites.distance(of: .circle(10), at: CGPoint(x: 50, y: 30), toSegment: start, end)
        #expect(abs(beside - 20) < 1e-6, "\(beside)")
        let past = PlacementSatellites.distance(of: .circle(10), at: CGPoint(x: 130, y: 0), toSegment: start, end)
        #expect(abs(past - 20) < 1e-6, "past the end: \(past)")
    }

    // MARK: - The heard pill

    /// Over the heard face, 8 pt above, centred; under it only where it
    /// would pass the free map's top; inside the free map's sides.
    @Test func thePillStandsOverTheHeardFace() {
        let free = CGRect(x: 0, y: 100, width: 402, height: 600)
        let size = CGSize(width: 134, height: 32)
        let face = CGRect(x: 100, y: 300, width: 134, height: 168)
        #expect(PlacementSatellites.pillFrame(over: face, size: size, free: free) == CGRect(
            x: 100, y: 300 - 8 - 32, width: 134, height: 32
        ))
        let high = face.offsetBy(dx: 0, dy: -190)
        #expect(PlacementSatellites.pillFrame(over: high, size: size, free: free).minY == high.maxY + 8, "under it")
        let left = CGRect(x: -20, y: 300, width: 60, height: 80)
        #expect(PlacementSatellites.pillFrame(over: left, size: size, free: free).minX == 0)
        let right = CGRect(x: 380, y: 300, width: 60, height: 80)
        #expect(PlacementSatellites.pillFrame(over: right, size: size, free: free).maxX == 402)
    }

    /// Never wider than the heard face it names (r23: the NW and NE
    /// satellites keep their seats beside it); no face yet, the screen's.
    @Test func thePillIsNeverWiderThanItsFace() {
        #expect(MapsViewController.pillWidthLimit(screen: 370, face: 134) == 134)
        #expect(MapsViewController.pillWidthLimit(screen: 100, face: 134) == 100)
        #expect(MapsViewController.pillWidthLimit(screen: 370, face: nil) == 370)
        #expect(MapsViewController.pillWidthLimit(screen: 370, face: 0) == 370)
    }
}
