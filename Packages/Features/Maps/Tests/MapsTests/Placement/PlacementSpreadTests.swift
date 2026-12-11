import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// A city's hidden posts spread around its face at region zoom (#2822,
/// `-map-spread-hidden`): hidden posts only, one size, on a honeycomb round
/// the face — the first ring closing on it, the most popular there, clockwise
/// from the top; never over another face, past the reach, nearer another
/// place, across the border or under the chrome; none at a city's zoom, where
/// the layout is the pass's exactly.
@MainActor
struct PlacementSpreadTests {
    private static let region = MapRect(x: -2000, y: -2000, width: 4000, height: 4000)
    private static let city = CGPoint(x: 400, y: 400)

    private static func candidate(_ id: String, x: Double, y: Double, score: Double) -> PlacementCandidate {
        PlacementCandidate(id: id, anchor: MapPoint(x: x, y: y), priority: PlacementPriority(rank: .rest, score: score))
    }

    /// A city: its top post and `count` more within 3 points of it, each
    /// less liked than the last.
    private static func pile(_ name: String, at centre: CGPoint, count: Int, top: Double = 1_000) -> [PlacementCandidate] {
        let x = Double(centre.x), y = Double(centre.y)
        var pile = [candidate("\(name)-top", x: x, y: y, score: top)]
        for index in 0..<count {
            let dx = Double(index % 3) - 1
            let dy = Double(index / 3 % 3) - 1
            let score = top - 1 - Double(index)
            pile.append(candidate("\(name)-\(index)", x: x + dx, y: y + dy, score: score))
        }
        return pile
    }

    private static func layout(
        _ candidates: [PlacementCandidate], spread: PlacementSpread?, topIDs: [String] = []
    ) -> PlacementLayout {
        PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1), topIDs: topIDs, spread: spread
        ))
    }

    private static func point(of id: String, in candidates: [PlacementCandidate], layout: PlacementLayout) -> CGPoint? {
        guard let entry = layout.entries.first(where: { $0.id == id }),
              let anchor = candidates.first(where: { $0.id == id })?.anchor else { return nil }
        return CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy)
    }

    // MARK: - The allowance

    @Test func theAllowanceIsWholeAtARegionAndNoneAtACity() {
        #expect(PlacementSpread.allowance(zoom: 4) == 1)
        #expect(PlacementSpread.allowance(zoom: 6) == 1)
        #expect(PlacementSpread.allowance(zoom: 8) == 0.5)
        #expect(PlacementSpread.allowance(zoom: 10) == 0)
        #expect(PlacementSpread.allowance(zoom: 14) == 0)
        #expect(PlacementSpread.allowance(zoom: .nan) == 0)
    }

    // MARK: - The honeycomb

    private static func circle(_ radius: Double) -> PlacementSpread.Outline {
        PlacementSpread.Outline(halfWidth: radius, halfHeight: radius, corner: radius)
    }

    private static func length(_ vector: CGVector) -> Double {
        (vector.dx * vector.dx + vector.dy * vector.dy).squareRoot()
    }

    @Test func aRingHasSixCellsPerStep() {
        #expect(PlacementSpread.ringCells(0).count == 1)
        #expect((1...4).map { PlacementSpread.ringCells($0).count } == [6, 12, 18, 24])
    }

    /// A 72 pt face takes the seven-cell core: twelve satellites of about
    /// 26 pt close on it, every one the same gap from it, neighbours the same
    /// gap apart.
    @Test func theFirstRingClosesOnTheFaceAtOneGap() throws {
        let face = Self.circle(36)
        let comb = try #require(PlacementSpread.honeycomb(around: face, gap: 3, satellite: 26))
        #expect(comb.core == 1)
        #expect(abs(2 * comb.radius - 26) < 3, "about 26 pt: \(2 * comb.radius)")
        let cells = PlacementSpread.cells(of: comb, around: face, rings: 1)
        #expect(cells.count == 12)
        let clearances = cells.map { face.clearance(of: $0, radius: comb.radius) }
        #expect(clearances.allSatisfy { $0 >= 3 - 1e-6 }, "never nearer the face than the gap")
        #expect((clearances.min() ?? 0) < 3.01, "the ring touches the face at the gap")
        for (index, one) in cells.enumerated() {
            for other in cells.dropFirst(index + 1) {
                let apart = Self.length(CGVector(dx: one.dx - other.dx, dy: one.dy - other.dy)) - 2 * comb.radius
                #expect(apart >= 3 - 1e-6, "two satellites nearer than the gap")
            }
        }
    }

    /// Cells fill a circle at a time, nearest first, each clockwise from the
    /// top; the outer ring loses its corners, so the honeycomb grows round.
    @Test func cellsFillCircleByCircleAndTheOuterRingLosesItsCorners() throws {
        let face = Self.circle(36)
        let comb = try #require(PlacementSpread.honeycomb(around: face, gap: 3, satellite: 26))
        let cells = PlacementSpread.cells(of: comb, around: face, rings: 2)
        #expect(cells.count == 12 + 12, "the second ring's six corners gone")
        let distances = cells.map(Self.length)
        #expect(zip(distances, distances.dropFirst()).allSatisfy { $0 <= $1 + 1e-6 }, "nearest first")
        #expect((distances.max() ?? 0) < 3 * comb.pitch - 1e-6, "no hex corner")
        let shell = Array(cells.prefix(6))
        let top = try #require(shell.first)
        #expect(top.dy < 0 && abs(top.dx) < 1e-9, "the first cell straight above the face")
        let turns = shell.map(PlacementSpread.clockwise)
        #expect(turns == turns.sorted(), "clockwise")
        #expect(shell[1].dx > 0, "turning right first")
        // One ring round the core keeps its corners: a full ring of twelve.
        #expect(PlacementSpread.cells(of: comb, around: face, rings: 1).count == 12)
    }

    /// The face keeps its size; the core follows it, so satellites stay
    /// about the size asked.
    @Test func aBiggerFaceTakesABiggerCore() throws {
        let small = try #require(PlacementSpread.honeycomb(around: Self.circle(12), gap: 3, satellite: 26))
        let big = try #require(PlacementSpread.honeycomb(around: Self.circle(84), gap: 3, satellite: 26))
        #expect(small.core < big.core)
        #expect(abs(2 * big.radius - 26) < 8)
        #expect(PlacementSpread.honeycomb(around: Self.circle(0), gap: 3, satellite: 26) == nil, "a face of no size")
    }

    /// Laid on the ground (the owner 2026-12-10: curved on the globe): on a
    /// flat map the lattice is the same; past the horizon a cell goes; where
    /// the ground crowds, satellites shrink to keep the gap, and a cell too
    /// crowded goes.
    @Test func theLatticeIsLaidOnTheGround() throws {
        let face = Self.circle(36)
        let comb = try #require(PlacementSpread.honeycomb(around: face, gap: 3, satellite: 26))
        let offsets = PlacementSpread.cells(of: comb, around: face, rings: 2)
        let identity = try #require(PlacementSpread.LocalInverse(
            at: .zero, east: CGPoint(x: 1_024, y: 0), south: CGPoint(x: 0, y: 1_024), step: 1_024
        ))
        func curve(_ project: @escaping (MapPoint) -> CGPoint?) -> PlacementSpread.Cells {
            PlacementSpread.curve(
                offsets, inner: 12, centre: .zero, truePoint: .zero, mapAnchor: MapPoint(x: 0, y: 0), comb: comb,
                inverse: identity, project: project
            )
        }
        let flat = curve { CGPoint(x: $0.x, y: $0.y) }
        #expect(flat.points.count == offsets.count && flat.inner == 12)
        for (point, offset) in zip(flat.points, offsets) {
            #expect(abs(point.x - offset.dx) < 1e-6 && abs(point.y - offset.dy) < 1e-6)
        }
        #expect(flat.radii.allSatisfy { abs($0 - comb.radius) < 1e-9 }, "one size on a flat map")
        let horizon = curve { $0.x > 40 ? nil : CGPoint(x: $0.x, y: $0.y) }
        #expect(horizon.points.count < offsets.count && horizon.points.allSatisfy { $0.x <= 40 })
        let crowded = curve { CGPoint(x: $0.x * 0.8, y: $0.y) }
        #expect(crowded.radii.allSatisfy { $0 < comb.radius + 1e-9 } && crowded.radii.contains { $0 < comb.radius - 1 })
        for (index, one) in crowded.points.enumerated() {
            for (other, there) in crowded.points.enumerated() where other > index {
                #expect(hypot(one.x - there.x, one.y - there.y) + 1e-6 >= crowded.radii[index] + crowded.radii[other],
                        "two satellites overlap where the ground crowds")
            }
        }
    }

    @Test func theClockwiseTurnStartsUpAndGoesRight() {
        let turns = [CGVector(dx: 0, dy: -1), CGVector(dx: 1, dy: -1), CGVector(dx: 1, dy: 0), CGVector(dx: 0, dy: 1),
                     CGVector(dx: -1, dy: 0), CGVector(dx: -1, dy: -1)].map(PlacementSpread.clockwise)
        #expect(turns == turns.sorted())
        #expect(turns.first == 0)
    }

    // MARK: - The spread

    /// Before: one face for the city. With the spread: its hidden posts round
    /// it, all one size, the most liked on the first ring, no overlap, none
    /// past the reach.
    @Test func aCityShowsItsHiddenPostsAroundItsFace() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: nil)
        #expect(before.entries.filter(\.tier.isFace).map(\.id) == ["paris-top"], "one face for the city")
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let shownBefore = Set(before.entries.map(\.id))
        let spread = after.entries.filter { !shownBefore.contains($0.id) }
        #expect(spread.count == 14, "every hidden post finds a cell")
        #expect(after.entries.first?.id == "paris-top" && after.entries.first == before.entries.first,
                "the city's face keeps its place and size")
        #expect(spread.map(\.id) == (0..<14).map { "paris-\($0)" }, "the most liked first")
        let diameter = try #require(spread.first?.diameter)
        #expect(spread.allSatisfy { $0.diameter == diameter }, "one size")
        let config = PlacementConfig.default
        let reach = 2.5 * config.largeDiameter
        func radius(_ entry: PlacementEntry) -> Double { (entry.diameter ?? 2 * config.radius(of: entry.tier)) / 2 }
        let placed = try after.entries.map { entry in
            (entry, try #require(Self.point(of: entry.id, in: candidates, layout: after)))
        }
        for (entry, point) in placed where entry.id != "paris-top" {
            #expect(hypot(point.x - Self.city.x, point.y - Self.city.y) <= reach + 0.001, "\(entry.id) past the reach")
        }
        for (index, (one, at)) in placed.enumerated() {
            for (other, there) in placed.dropFirst(index + 1) {
                let gap = hypot(at.x - there.x, at.y - there.y)
                #expect(gap + 0.001 >= radius(one) + radius(other), "\(one.id) overlaps \(other.id)")
            }
        }
        // Satellites the size of a face shown by default: round a large face,
        // the one-cell core, six on the first ring, nearer than the rest.
        #expect(abs(diameter - config.largeDiameter) < 0.01)
        let distances = placed.dropFirst().map { hypot($0.1.x - Self.city.x, $0.1.y - Self.city.y) }
        #expect((distances.prefix(6).max() ?? 0) < (distances.dropFirst(6).min() ?? .infinity))
    }

    // MARK: - Snapped steps through the honeycomb

    /// A step onto a satellite (the owner 2026-12-10): it grows where it
    /// stood — not to the city's point — the city's face shrinks to a face's
    /// size in place, and the other satellites move as little as they can:
    /// most keep their cell, the ones it covers push outward; none vanishes.
    @Test func aFocusedSatelliteGrowsWhereItStoodAndTheRestBarelyMove() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let focus = "paris-4"
        // Its home: where it stands when the city's big face does not push it.
        let home = try #require(before.spreadMemory.offsets[focus], "remembered")
        let anchor = try #require(candidates.first { $0.id == focus }?.anchor)
        let stood = CGPoint(x: anchor.x + home.dx, y: anchor.y + home.dy)
        let after = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: before.spreadMemory),
            topIDs: [focus, "paris-top"]
        )
        let entry = try #require(after.entries.first { $0.id == focus })
        #expect(entry.tier == .topFirst && entry.diameter == nil, "it grows to the focus's size")
        let now = try #require(Self.point(of: focus, in: candidates, layout: after))
        let moved = hypot(now.x - stood.x, now.y - stood.y)
        let cityBefore = hypot(stood.x - Self.city.x, stood.y - Self.city.y)
        #expect(hypot(now.x - Self.city.x, now.y - Self.city.y) >= cityBefore - 0.001, "never towards the city")
        #expect(moved < 40, "pushed out just enough: \(moved)")
        let face = try #require(after.entries.first { $0.id == "paris-top" })
        #expect(face.tier == .large && face.offset == .zero, "the city's face shrinks to a face's size in place")
        #expect(after.entries.count == before.entries.count, "no satellite vanishes")
        // Every home stays: only the display moves round the focus.
        #expect(Self.sameHomes(after.spreadMemory, before.spreadMemory), "a focus never moves a home")
        // Nothing overlaps.
        let config = PlacementConfig.default
        func radius(_ entry: PlacementEntry) -> Double { (entry.diameter ?? 2 * config.radius(of: entry.tier)) / 2 }
        let placed = try after.entries.map { ($0, try #require(Self.point(of: $0.id, in: candidates, layout: after))) }
        for (index, (one, at)) in placed.enumerated() {
            for (other, there) in placed.dropFirst(index + 1) {
                #expect(hypot(at.x - there.x, at.y - there.y) + 0.001 >= radius(one) + radius(other),
                        "\(one.id) overlaps \(other.id)")
            }
        }
        // The next step: the old focus goes back to a satellite near where
        // it was, the new one grows.
        let next = "paris-5"
        let third = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: after.spreadMemory),
            topIDs: [next, focus, "paris-top"]
        )
        let old = try #require(third.entries.first { $0.id == focus })
        #expect(old.diameter != nil, "the old focus shrinks back to a satellite")
        #expect(third.entries.first { $0.id == next }?.tier == .topFirst)
        let back = try #require(Self.point(of: focus, in: candidates, layout: third))
        #expect(hypot(back.x - stood.x, back.y - stood.y) < 60, "back near its cell")
    }

    /// Without the memory, the focus would leave its cell for the city's
    /// point: the memory is what keeps it.
    @Test func withoutMemoryTheFocusGoesToItsTruePoint() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-4", "paris-top"])
        let point = try #require(Self.point(of: "paris-4", in: candidates, layout: layout))
        #expect(hypot(point.x - Self.city.x, point.y - Self.city.y) < 5)
    }

    /// A dense city, its cells full: the focus pushes the satellites it covers
    /// outward, past the fill's rings, and none vanishes.
    @Test func aDenseHoneycombPushesOutwardAndKeepsEverySatellite() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 45)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let focus = try #require(before.entries.first { $0.diameter != nil }?.id)
        let after = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: before.spreadMemory),
            topIDs: [focus, "paris-top"]
        )
        #expect(after.entries.count == before.entries.count, "\(before.entries.count) → \(after.entries.count)")
        #expect(after.entries.first { $0.id == focus }?.tier == .topFirst)
        // The focus back on the city's face: every satellite where it stood
        // the last time the face was the focus — a push never moves a home.
        let held = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: before.spreadMemory), topIDs: ["paris-top"]
        )
        let back = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: after.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(back.entries == held.entries)
        #expect(held.entries.count == before.entries.count)
    }

    /// Whether two memories hold the same homes, to a millionth of a point:
    /// a home pinned to the map comes back through the projection.
    private static func sameHomes(_ one: PlacementSpread.Memory, _ other: PlacementSpread.Memory) -> Bool {
        one.offsets.keys.sorted() == other.offsets.keys.sorted() && one.offsets.allSatisfy { id, offset in
            other.offsets[id].map { abs($0.dx - offset.dx) < 1e-6 && abs($0.dy - offset.dy) < 1e-6 } ?? false
        }
    }

    /// The selected honeycomb holds (the owner 2026-12-11: steps through it
    /// must be predictable): what stands where depends on the focus only —
    /// the same step, the same layout; no satellite comes or goes.
    @Test func theSelectedHoneycombHoldsStepAfterStep() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        var memory = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"]).spreadMemory
        let laid = try #require(memory.combs["paris-top"], "the honeycomb is kept as laid")
        var seen: [String: PlacementLayout] = [:]
        var counts: Set<Int> = []
        for focus in ["paris-top", "paris-2", "paris-3", "paris-9", "paris-2", "paris-top", "paris-9"] {
            let layout = Self.layout(
                candidates, spread: PlacementSpread(allowance: 1, memory: memory), topIDs: [focus]
            )
            #expect(layout.entries.first { $0.id == focus }?.tier == .topFirst, "\(focus) grows")
            if let earlier = seen[focus] { #expect(layout.entries == earlier.entries, "\(focus): the same layout") }
            seen[focus] = layout
            counts.insert(layout.entries.count)
            #expect(layout.spreadMemory.combs["paris-top"] == laid, "the honeycomb never changes")
            memory = layout.spreadMemory
        }
        #expect(counts.count == 1, "no satellite comes or goes: \(counts)")
    }

    /// The selected honeycomb comes first: a post that turns up on one of
    /// its cells makes room for it, never the reverse.
    @Test func theRestOfTheMapMakesRoomForTheSelectedHoneycomb() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let spread = PlacementSpread(allowance: 1, memory: before.spreadMemory)
        let held = Self.layout(candidates, spread: spread, topIDs: ["paris-top"])
        let satellite = try #require(held.entries.last { $0.diameter != nil })
        let spot = try #require(Self.point(of: satellite.id, in: candidates, layout: held))
        let late = Self.candidate("late", x: spot.x, y: spot.y, score: 5_000)
        let after = Self.layout(candidates + [late], spread: spread, topIDs: ["paris-top"])
        for entry in held.entries {
            #expect(after.entries.contains(entry), "\(entry.id) holds its place")
        }
        if let moved = Self.point(of: "late", in: candidates + [late], layout: after) {
            #expect(hypot(moved.x - spot.x, moved.y - spot.y) > 1, "the late post makes room")
        }
    }

    /// Through a little zoom the selected honeycomb keeps its size on the
    /// screen (#2829): no re-lay, every satellite the same offset from its
    /// face.
    @Test func aZoomHoldsTheHoneycombsSizeOnTheScreen() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let spread = PlacementSpread(allowance: 1, memory: before.spreadMemory)
        let held = Self.layout(candidates, spread: spread, topIDs: ["paris-top"])
        let zoomed = PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: Self.region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 0.75), topIDs: ["paris-top"],
            spread: spread
        ))
        #expect(zoomed.spreadMemory.combs["paris-top"] == before.spreadMemory.combs["paris-top"], "not laid again")
        func offsets(_ layout: PlacementLayout, scale: Double) throws -> [String: CGVector] {
            let face = try #require(layout.entries.first { $0.id == "paris-top" })
            var result: [String: CGVector] = [:]
            for entry in layout.entries where entry.diameter != nil {
                let anchor = try #require(candidates.first { $0.id == entry.id }?.anchor)
                let faceAnchor = try #require(candidates.first { $0.id == "paris-top" }?.anchor)
                result[entry.id] = CGVector(
                    dx: (anchor.x - faceAnchor.x) * scale + entry.offset.dx - face.offset.dx,
                    dy: (anchor.y - faceAnchor.y) * scale + entry.offset.dy - face.offset.dy
                )
            }
            return result
        }
        let near = try offsets(held, scale: 1)
        let far = try offsets(zoomed, scale: 0.75)
        #expect(near.keys.sorted() == far.keys.sorted(), "no satellite comes or goes")
        for (id, offset) in near {
            let other = try #require(far[id])
            #expect(abs(other.dx - offset.dx) < 1e-6 && abs(other.dy - offset.dy) < 1e-6, "\(id) moved on the screen")
        }
    }

    /// Zoomed out past half a zoom level, the honeycomb is laid again (the
    /// owner 2026-12-11: held, places coming together piled up).
    @Test func zoomingOutFarLaysTheHoneycombAgain() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let zoomed = PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: Self.region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 0.5), topIDs: ["paris-top"],
            spread: PlacementSpread(allowance: 1, memory: before.spreadMemory)
        ))
        let comb = try #require(zoomed.spreadMemory.combs["paris-top"])
        #expect(abs(comb.scale - 0.5) < 1e-9, "laid again at the new scale")
    }

    /// Zooming in by a zoom level's allowance, the honeycomb is laid again
    /// (#2829): the reach stays honest down to the city.
    @Test func zoomingInPastTheAllowanceLaysTheHoneycombAgain() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let near = Self.layout(
            candidates, spread: PlacementSpread(allowance: 0.8, memory: before.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(near.spreadMemory.combs["paris-top"]?.allowance == 1, "a little zoom holds it")
        let far = Self.layout(
            candidates, spread: PlacementSpread(allowance: 0.7, memory: before.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(far.spreadMemory.combs["paris-top"]?.allowance == 0.7, "laid again")
    }

    /// A big face is hugged, not pushed into (#2829, the owner 2026-12-11:
    /// the heard media covered both rings): the first layer closes on the
    /// face at the gap, the satellites keep their size, none overlaps it.
    @Test func aBigFaceIsHuggedByItsHoneycomb() throws {
        let base = Self.circle(24)
        let comb = try #require(PlacementSpread.honeycomb(around: base, gap: 4, satellite: 48))
        #expect(PlacementSpread.cells(of: comb, hugging: base, rings: 2)
            == PlacementSpread.cells(of: comb, around: base, rings: 2), "round a default face: today's honeycomb")
        let media = PlacementSpread.Outline(halfWidth: 67, halfHeight: 84, corner: 16)
        let cells = PlacementSpread.cells(of: comb, hugging: media, rings: 2)
        let clearances = cells.map { media.clearance(of: $0, radius: comb.radius) }
        #expect(clearances.allSatisfy { $0 >= 4 - 1e-6 }, "none over the face")
        #expect(cells.count >= 24, "a bigger face, a longer honeycomb: \(cells.count)")
        let firstLayer = clearances.filter { $0 < comb.pitch - comb.gap }
        #expect(firstLayer.count >= 8, "a first layer round the face: \(firstLayer.count)")
        let distances = cells.map { media.clearance(of: $0, radius: 0) }
        // A circle's cells share a shell to a thousandth of a pitch.
        #expect(zip(distances, distances.dropFirst()).allSatisfy { $0 <= $1 + comb.pitch / 1_000 },
                "nearest the outline first")
    }

    /// Where each placed marker stands on the screen, by id.
    private static func spots(_ layout: PlacementLayout, in candidates: [PlacementCandidate]) -> [String: CGPoint] {
        var result: [String: CGPoint] = [:]
        for entry in layout.entries {
            result[entry.id] = point(of: entry.id, in: candidates, layout: layout)
        }
        return result
    }

    /// Entering a honeycomb on its face, nothing is laid again (#2829, the
    /// owner 2026-12-11: no satellite comes or goes): the face grows, and
    /// each satellite moves straight out from it, clear of it.
    @Test func enteringOnTheFaceMovesItsSatellitesOutAndLaysNothingAgain() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let laid = try #require(resting.spreadMemory.combs["paris-top"])
        let entered = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: resting.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(entered.spreadMemory.combs["paris-top"] == laid, "not laid again")
        let before = Self.spots(resting, in: candidates)
        let after = Self.spots(entered, in: candidates)
        #expect(Set(before.keys) == Set(after.keys), "no satellite comes or goes")
        let face = try #require(entered.entries.first { $0.id == "paris-top" })
        #expect(face.tier == .topFirst)
        let faceRadius = PlacementConfig.default.radius(of: .topFirst)
        for (id, was) in before where id != "paris-top" {
            let now = try #require(after[id])
            let out = CGVector(dx: was.x - Self.city.x, dy: was.y - Self.city.y)
            let moved = CGVector(dx: now.x - Self.city.x, dy: now.y - Self.city.y)
            // The same direction from the face, never nearer it.
            #expect(abs(out.dx * moved.dy - out.dy * moved.dx) < 1e-6 * max(1, Self.length(out) * Self.length(moved)))
            #expect(Self.length(moved) >= Self.length(out) - 1e-6)
            #expect(Self.length(moved) - 24 >= faceRadius - 0.001, "\(id) under the face")
        }
    }

    /// Close cities, steps from face to face and satellite to satellite,
    /// little zooms, media heard large (the owner 2026-12-11: faces piled on
    /// each other): no two placed markers ever overlap.
    @Test(arguments: 0..<6) func closeHoneycombsNeverOverlapThroughStepsAndZooms(seed: Int) throws {
        var random = UInt64(seed + 1) &* 0x9E37_79B9_7F4A_7C15
        func next() -> Double {
            random = random &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Double(random >> 11) / Double(1 << 53)
        }
        let names = ["paris", "cergy", "evry", "versailles", "meaux"]
        var candidates: [PlacementCandidate] = []
        var media: Set<String> = []
        for (index, name) in names.enumerated() {
            let centre = CGPoint(x: Self.city.x + (next() - 0.5) * 220, y: Self.city.y + (next() - 0.5) * 220)
            for candidate in Self.pile(name, at: centre, count: 6 + Int(next() * 10), top: 1_000 - 40 * Double(index)) {
                guard next() < 0.4 else { candidates.append(candidate); continue }
                var shaped = candidate
                shaped.shape = PlacementShape(corner: 0.25, aspect: 0.8)
                media.insert(candidate.id)
                candidates.append(shaped)
            }
        }
        var config = PlacementConfig.default
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 402)
        // The circle inside each marker: a lower bound on its footprint.
        func radius(_ entry: PlacementEntry) -> Double {
            if let diameter = entry.diameter { return diameter / 2 }
            let side = config.radius(of: entry.tier, media: media.contains(entry.id))
            guard media.contains(entry.id), entry.tier.isTop else { return side }
            let halves = PlacementShape.halves(radius: side, aspect: 0.8)
            return min(halves.width, halves.height)
        }
        var memory = PlacementSpread.Memory.empty
        let ids = candidates.map(\.id)
        for step in 0..<24 {
            let focus = ids[Int(next() * Double(ids.count))]
            let zoom = step % 5 == 4 ? 0.85 + next() * 0.4 : 1
            let layout = PlacementEngine.layout(PlacementSnapshot(
                index: PlacementIndex(candidates), region: Self.region,
                projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: zoom), topIDs: [focus],
                config: config, spread: PlacementSpread(allowance: 1, memory: memory)
            ))
            memory = layout.spreadMemory
            let placed = layout.entries.compactMap { entry -> (PlacementEntry, CGPoint)? in
                guard let anchor = candidates.first(where: { $0.id == entry.id })?.anchor else { return nil }
                return (entry, CGPoint(x: anchor.x * zoom + entry.offset.dx, y: anchor.y * zoom + entry.offset.dy))
            }
            for (index, (one, at)) in placed.enumerated() {
                for (other, there) in placed.dropFirst(index + 1) {
                    #expect(hypot(at.x - there.x, at.y - there.y) + 0.5 >= radius(one) + radius(other),
                            "seed \(seed) step \(step) focus \(focus): \(one.id) overlaps \(other.id)")
                }
            }
        }
    }

    /// A change of selection moves no other honeycomb (the owner
    /// 2026-12-11): Lyon's satellites stand still while Paris is focused,
    /// and Paris's go home when Lyon is.
    @Test func anotherHoneycombHoldsWhenTheSelectionMoves() throws {
        let lyon = CGPoint(x: Self.city.x + 500, y: Self.city.y)
        let candidates = Self.pile("paris", at: Self.city, count: 14) + Self.pile("lyon", at: lyon, count: 10, top: 900)
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let paris = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: resting.spreadMemory), topIDs: ["paris-top"]
        )
        let lyonFocused = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: paris.spreadMemory), topIDs: ["lyon-top"]
        )
        let rest = Self.spots(resting, in: candidates)
        let one = Self.spots(paris, in: candidates)
        let other = Self.spots(lyonFocused, in: candidates)
        func close(_ lhs: CGPoint?, _ rhs: CGPoint?) -> Bool {
            guard let lhs, let rhs else { return false }
            return hypot(lhs.x - rhs.x, lhs.y - rhs.y) < 1e-6
        }
        for (id, was) in rest {
            if id.hasPrefix("lyon") { #expect(close(one[id], was), "\(id) moved while Paris was focused") }
            if id.hasPrefix("paris"), id != "paris-top" {
                #expect(close(other[id], was), "\(id) not home once Lyon was focused")
            }
        }
        #expect(Set(one.keys) == Set(rest.keys) && Set(other.keys) == Set(rest.keys), "no satellite comes or goes")
    }

    /// The lattice's push: a satellite that lost its cell takes the next one
    /// outward, and the one there the next, to a free cell.
    @Test func thePushRunsOutwardToAFreeCell() {
        // A row of cells along x, a pitch apart: 0 1 2 3.
        let cells = (0..<4).map { CGPoint(x: Double($0) * 10, y: 0) }
        var lattice = PlacementSpreadLattice(cells: cells, pitch: 10, room: [false, true, true, true])
        let tookA = lattice.take(1, for: "a")
        let tookB = lattice.take(2, for: "b")
        let tookC = lattice.take(0, for: "c")
        #expect(tookA && tookB)
        #expect(!tookC, "no room on cell 0")
        lattice.push("c", from: 0, away: CGPoint(x: -10, y: 0))
        #expect(lattice.cell(of: "c") == 1)
        #expect(lattice.cell(of: "a") == 2)
        #expect(lattice.cell(of: "b") == 3)
    }

    /// A spread face's tap opens its post, then its face and the rest of the
    /// face's group; the face's own group stays whole.
    @Test func aSpreadFaceOpensItsPostThenItsFacesGroup() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: nil)
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let whole = try #require(before.groups["paris-top"])
        #expect(after.groups["paris-top"] == whole, "the face's group stays the anchor's")
        let group = try #require(after.groups["paris-0"])
        #expect(group.first == "paris-top")
        let rest: [String] = whole.filter { $0 != "paris-0" }
        #expect(Array(group.dropFirst()) == rest)
    }

    /// At a city's zoom (no allowance), or where nothing collapses, the
    /// layout is the pass's exactly.
    @Test func noRoomOrNothingHiddenIsTodaysLayout() {
        let pile = Self.pile("paris", at: Self.city, count: 14)
        #expect(Self.layout(pile, spread: PlacementSpread(allowance: 0)) == Self.layout(pile, spread: nil))
        let apart = (0..<6).map { Self.candidate("p\($0)", x: Double($0) * 120, y: 0, score: Double($0)) }
        #expect(Self.layout(apart, spread: PlacementSpread(allowance: 1)) == Self.layout(apart, spread: nil))
    }

    /// Half the room, half the reach.
    @Test func theReachShrinksWithTheAllowance() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let half = Self.layout(candidates, spread: PlacementSpread(allowance: 0.5))
        let reach = 0.5 * 2.5 * PlacementConfig.default.largeDiameter
        for entry in half.entries where entry.id != "paris-top" {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: half))
            #expect(hypot(point.x - Self.city.x, point.y - Self.city.y) <= reach + 0.001)
        }
    }

    /// Two cities side by side: none of one's spread posts stands nearer
    /// the other's posts than its own city's point.
    @Test func noSpreadPostStandsNearerAnotherPlace() throws {
        let paris = Self.pile("paris", at: Self.city, count: 14)
        let lille = Self.pile("lille", at: CGPoint(x: 400 + 150, y: 400), count: 14, top: 900)
        let candidates = paris + lille
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let lillePoints = lille.map { CGPoint(x: $0.anchor.x, y: $0.anchor.y) }
        for entry in layout.entries where entry.id.hasPrefix("paris-") && entry.id != "paris-top" {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            let own = hypot(point.x - Self.city.x, point.y - Self.city.y)
            #expect(lillePoints.allSatisfy { hypot(point.x - $0.x, point.y - $0.y) >= own },
                    "\(entry.id) stands nearer Lille than Paris")
        }
    }

    /// The border: a land that ends at the city's meridian keeps every
    /// spread post west of it; a city on the sea spreads nothing.
    @Test func theSpreadStaysInTheCitysCountryAndOffTheSea() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let west = PlacementSpread(allowance: 1, land: { anchor in
            let border = anchor.longitude
            return { $0.longitude <= border + 1e-9 }
        })
        let layout = Self.layout(candidates, spread: west)
        let spread = layout.entries.filter { $0.id != "paris-top" }
        #expect(!spread.isEmpty)
        for entry in spread {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            #expect(point.x <= Self.city.x + 0.001, "\(entry.id) crossed the border")
        }
        let sea = PlacementSpread(allowance: 1, land: { _ in nil })
        #expect(Self.layout(candidates, spread: sea) == Self.layout(candidates, spread: nil), "a face on the sea")
    }

    /// The chrome: nothing spreads outside the free map.
    @Test func theSpreadStaysOffTheChrome() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let free = CGRect(x: 0, y: 390, width: 1000, height: 1000)
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: free))
        for entry in layout.entries where entry.id != "paris-top" {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            let radius = (entry.diameter ?? 2 * PlacementConfig.default.radius(of: entry.tier)) / 2
            #expect(point.y - radius >= free.minY - 0.001, "\(entry.id) under the bar")
        }
    }

    /// The resting layout never holds the spread: the neighbours come back
    /// to where the pass alone puts them.
    @Test func theRestingLayoutHoldsNoSpread() {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let snapshot = PlacementSnapshot(
            index: PlacementIndex(candidates), region: Self.region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: 1),
            spread: PlacementSpread(allowance: 1)
        )
        let layouts = PlacementEngine.layouts(snapshot)
        #expect(layouts.resting == Self.layout(candidates, spread: nil))
        #expect(layouts.shown.entries.count > layouts.resting.entries.count)
    }
}
