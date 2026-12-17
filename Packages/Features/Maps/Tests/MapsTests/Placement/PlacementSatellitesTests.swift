import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import Maps

/// The crown round the heard face (#2982, the owner 2026-12-16): since
/// #2994 (the owner 2026-12-17: the same eight places for every heard post)
/// a fixed 3×3 grid round the heard face and its pill, one gap, one size;
/// a refused seat never moves — no satellite, its way's next candidate
/// trying; the heard pill over the heard face, never wider than it.
@MainActor
struct PlacementSatellitesTests {
    // MARK: - The grid

    /// The eight ways by name.
    static func axis(_ name: String) throws -> CGVector {
        try #require(MapSatellites.ways.first { $0.name == name }?.vector)
    }

    /// Every seat of `grid` as `expected` gives it, by way.
    static func expectSeats(_ grid: PlacementSatellites.Grid, _ expected: [String: CGPoint]) throws {
        for (name, point) in expected {
            let seat = try grid.seat(axis(name))
            #expect(abs(seat.x - point.x) < 1e-9 && abs(seat.y - point.y) < 1e-9, "\(name): \(seat) ≠ \(point)")
        }
    }

    /// The grid's shape, whatever the face's: N and S centred on its
    /// column, E and W on its row, each corner's cell `gap` off both of the
    /// middle key's sides, and every cell `gap` at least off the face and
    /// off its neighbours.
    static func expectKeypad(_ grid: PlacementSatellites.Grid, face: CGRect) throws {
        let gap = CGFloat(grid.gap)
        for (name, vector) in MapSatellites.ways {
            let cell = grid.frame(vector)
            #expect(abs(cell.width - CGFloat(grid.cell)) < 1e-9 && abs(cell.height - CGFloat(grid.cell)) < 1e-9)
            #expect(!cell.insetBy(dx: -gap + 1e-6, dy: -gap + 1e-6).intersects(face), "\(name) off the face")
            for (other, otherVector) in MapSatellites.ways where other != name {
                let there = grid.frame(otherVector)
                #expect(!cell.insetBy(dx: -gap + 1e-6, dy: -gap + 1e-6).intersects(there), "\(name) off \(other)")
            }
        }
        let core = grid.core
        let north = try grid.frame(axis("N")), east = try grid.frame(axis("E"))
        let corner = try grid.frame(axis("NE")), southWest = try grid.frame(axis("SW"))
        #expect(abs(north.midX - face.midX) < 1e-9 && abs(core.minY - north.maxY - gap) < 1e-9)
        #expect(abs(east.midY - face.midY) < 1e-9 && abs(east.minX - core.maxX - gap) < 1e-9)
        #expect(abs(corner.minX - core.maxX - gap) < 1e-9 && abs(core.minY - corner.maxY - gap) < 1e-9)
        #expect(abs(southWest.minY - core.maxY - gap) < 1e-9 && abs(core.minX - southWest.maxX - gap) < 1e-9)
        #expect(grid.room == core.insetBy(dx: -CGFloat(grid.gap + grid.cell), dy: -CGFloat(grid.gap + grid.cell)))
    }

    /// Round a round heard face (88 pt, no pill): a 3×3 keypad, 8 pt off.
    @Test func roundARoundFaceTheSeatsAreTheGridsEightPlaces() throws {
        let face = CGRect(x: 156, y: 156, width: 88, height: 88)
        let grid = PlacementSatellites.grid(face: face, pill: nil, cell: 60, gap: 8)
        try Self.expectSeats(grid, [
            "E": CGPoint(x: 282, y: 200), "W": CGPoint(x: 118, y: 200),
            "N": CGPoint(x: 200, y: 118), "S": CGPoint(x: 200, y: 282),
            "NE": CGPoint(x: 282, y: 118), "NW": CGPoint(x: 118, y: 118),
            "SE": CGPoint(x: 282, y: 282), "SW": CGPoint(x: 118, y: 282),
        ])
        try Self.expectKeypad(grid, face: face)
    }

    /// Round a 134 × 168 heard media with the pill over it: the top row
    /// stands above the pill, the same gap off it.
    @Test func roundAMediaFaceTheTopRowStandsAboveThePill() throws {
        let face = CGRect(x: 133, y: 116, width: 134, height: 168)
        let pill = CGRect(x: 133, y: 116 - 8 - 32, width: 134, height: 32)
        let grid = PlacementSatellites.grid(face: face, pill: pill, cell: 60, gap: 8)
        try Self.expectSeats(grid, [
            "E": CGPoint(x: 305, y: 200), "W": CGPoint(x: 95, y: 200),
            "N": CGPoint(x: 200, y: 38), "S": CGPoint(x: 200, y: 322),
            "NE": CGPoint(x: 305, y: 38), "NW": CGPoint(x: 95, y: 38),
            "SE": CGPoint(x: 305, y: 322), "SW": CGPoint(x: 95, y: 322),
        ])
        try Self.expectKeypad(grid, face: face.union(pill))
    }

    /// Round a wide text tile (300 × 80): the same eight places, the same
    /// gap — not the axis's distance to its edge, which differed by way.
    @Test func roundAWideTextTileTheSeatsAreTheGridsEightPlaces() throws {
        let face = CGRect(x: 50, y: 160, width: 300, height: 80)
        let grid = PlacementSatellites.grid(face: face, pill: nil, cell: 60, gap: 8)
        try Self.expectSeats(grid, [
            "E": CGPoint(x: 388, y: 200), "W": CGPoint(x: 12, y: 200),
            "N": CGPoint(x: 200, y: 122), "S": CGPoint(x: 200, y: 278),
            "NE": CGPoint(x: 388, y: 122), "NW": CGPoint(x: 12, y: 122),
            "SE": CGPoint(x: 388, y: 278), "SW": CGPoint(x: 12, y: 278),
        ])
        try Self.expectKeypad(grid, face: face)
    }

    /// Round a face smaller than a cell, the middle key is widened so the
    /// cells keep their gap and no corner's path grazes E's or N's.
    @Test func roundASmallFaceTheMiddleKeyIsWidened() throws {
        let face = CGRect(x: 190, y: 190, width: 20, height: 20)
        let grid = PlacementSatellites.grid(face: face, pill: nil, cell: 60, gap: 8)
        #expect(grid.core == CGRect(x: 166, y: 166, width: 68, height: 68))
        try Self.expectKeypad(grid, face: face)
        let start = CGPoint(x: 200, y: 200), corner = try grid.seat(Self.axis("NE"))
        for name in ["N", "E"] {
            let seat = try grid.seat(Self.axis(name))
            let path = PlacementSatellites.distance(of: .circle(30), at: seat, toSegment: start, corner)
            #expect(path >= 8, "\(name) off NE's path: \(path)")
        }
    }

    // MARK: - In the lens

    /// The heard face `f` at (200, 200), grown to 88 pt; `s` and `r` laid
    /// far to the east, `r` at half scale; `p` a plain face laid in the NE
    /// cell. `candidates`: the east way's; `north`: the north way's.
    static func lensed(
        chrome: [CGRect], candidates: [String] = ["s"], north: [String] = []
    ) -> PlacementLayout {
        let entries = [PlacementEntry(id: "f", tier: .topFirst, offset: .zero, diameter: 48)]
            + ["s", "r", "p"].map { PlacementEntry(id: $0, tier: .large, offset: .zero) }
        let layout = PlacementLayout(
            entries: entries, region: MapRect(x: 0, y: 0, width: 1000, height: 1000), considered: entries.count
        )
        let places: [String: PlacementLens.Place] = [
            "f": .init(point: CGPoint(x: 200, y: 200), scale: 1, shape: .circle),
            "s": .init(point: CGPoint(x: 400, y: 200), scale: 1, shape: .circle),
            "r": .init(point: CGPoint(x: 430, y: 260), scale: 0.5, shape: .circle),
            "p": .init(point: CGPoint(x: 282, y: 118), scale: 1, shape: .circle),
        ]
        let ways = [PlacementSatellites.Way(axis: CGVector(dx: 1, dy: 0), candidates: candidates)]
            + (north.isEmpty ? [] : [PlacementSatellites.Way(axis: CGVector(dx: 0, dy: -1), candidates: north)])
        let crown = PlacementSatellites(heard: "f", ways: ways)
        let free = CGRect(x: 0, y: 0, width: 1000, height: 1000)
        return PlacementLens.apply(
            layout, focus: "f", places: places, config: .default, freeArea: free, satellites: crown, chrome: chrome
        )
    }

    static func centre(_ id: String, in layout: PlacementLayout, from point: CGPoint) throws -> CGPoint {
        let entry = try #require(layout.entries.first { $0.id == id })
        return CGPoint(x: point.x + entry.offset.dx, y: point.y + entry.offset.dy)
    }

    /// Free, its seat: its grid cell, at the crown's size, its true point
    /// tethered.
    @Test func aFreeSeatTakesTheSatellite() throws {
        let layout = Self.lensed(chrome: [])
        let centre = try Self.centre("s", in: layout, from: CGPoint(x: 400, y: 200))
        #expect(abs(centre.x - 282) < 1e-9 && abs(centre.y - 200) < 1e-9, "44 + 8 + 30 east: \(centre)")
        #expect(layout.entries.first { $0.id == "s" }?.diameter == PlacementConfig.default.satelliteDiameter)
        #expect(layout.crown.seated == ["s": CGVector(dx: 1, dy: 0)] && layout.crown.heard == "f")
        #expect(layout.crown.grid?.seat(CGVector(dx: 1, dy: 0)) == CGPoint(x: 282, y: 200))
        #expect(layout.tethers.contains("s"))
    }

    /// One crown size (#2994): a satellite laid at half scale is drawn at
    /// the heard face's, the size of every other one.
    @Test func everySatelliteIsDrawnAtTheCrownsOneSize() throws {
        let layout = Self.lensed(chrome: [], north: ["r"])
        let sun = try #require(layout.entries.first { $0.id == "s" }?.diameter)
        let half = try #require(layout.entries.first { $0.id == "r" }?.diameter)
        #expect(sun * 1 == half * 0.5, "drawn: \(sun) and \(half) × 0.5")
        let seat = try Self.centre("r", in: layout, from: CGPoint(x: 430, y: 260))
        #expect(abs(seat.x - 200) < 1e-9 && abs(seat.y - 118) < 1e-9, "the N cell: \(seat)")
    }

    /// A seat never moves (#2994): the chrome over it, it is no satellite —
    /// laid as any face, its refusal noted — and its way's next candidate
    /// meets the same refusal: the way stays empty, a gap in the grid.
    @Test func aRefusedSeatLeavesItsWayEmpty() throws {
        let strip = [CGRect(x: 230, y: 150, width: 800, height: 30)]
        let alone = Self.lensed(chrome: strip)
        #expect(alone.crown.seated.isEmpty)
        #expect(alone.crown.unseated.map(\.id) == ["s"] && alone.crown.unseated.first?.by == "chrome")
        let laid = try #require(alone.entries.first { $0.id == "s" })
        #expect(laid.offset == .zero && laid.diameter == nil, "laid as any face: \(laid)")
        #expect(!alone.tethers.contains("s"))
        let next = Self.lensed(chrome: strip, candidates: ["s", "r"])
        #expect(next.crown.seated.isEmpty)
        #expect(next.crown.unseated.map(\.id) == ["s", "r"])
    }

    /// Every other face keeps out of the grid (#2994): `p`, laid in the
    /// empty NE cell, stands `crownClearance` off the grid's room, or is a
    /// dot.
    @Test func anotherFaceKeepsOutOfTheGrid() throws {
        let layout = Self.lensed(chrome: [])
        let room = try #require(layout.crown.grid?.room)
        let entry = try #require(layout.entries.first { $0.id == "p" })
        guard entry.tier.isFace else { return }
        let centre = try Self.centre("p", in: layout, from: CGPoint(x: 282, y: 118))
        let radius = (entry.diameter ?? PlacementConfig.default.largeDiameter) / 2
        let box = PlacementSpread.Outline(
            halfWidth: Double(room.width) / 2, halfHeight: Double(room.height) / 2, corner: 0
        )
        let gap = PlacementSpread.gap(
            .circle(radius), at: CGVector(dx: centre.x, dy: centre.y), box, at: CGVector(dx: room.midX, dy: room.midY)
        )
        #expect(gap >= PlacementConfig.default.crownClearance - 1e-6, "\(gap)")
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
