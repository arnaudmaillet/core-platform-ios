import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// A place's hidden posts spread round its true point as a flower (#2863,
/// `-map-spread-hidden`): a dot on the point, the anchor face and its first
/// hidden posts on one ring round it — ten at most, each its own shape, 6 pt
/// apart and 16 pt clear of the dot, the anchor facing the most room; never
/// over another face, nearer another place, across the border, on the sea or
/// under the chrome; closing as the map zooms in, the layout the pass's at a
/// city's zoom; held as laid (#2829).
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
        _ candidates: [PlacementCandidate], spread: PlacementSpread?, topIDs: [String] = [], scale: Double = 1
    ) -> PlacementLayout {
        PlacementEngine.layout(PlacementSnapshot(
            index: PlacementIndex(candidates), region: region,
            projection: .mercator(origin: MapPoint(x: 0, y: 0), pointsPerMapPoint: scale), topIDs: topIDs,
            spread: spread
        ))
    }

    private static func point(
        of id: String, in candidates: [PlacementCandidate], layout: PlacementLayout, scale: Double = 1
    ) -> CGPoint? {
        guard let entry = layout.entries.first(where: { $0.id == id }),
              let anchor = candidates.first(where: { $0.id == id })?.anchor else { return nil }
        return CGPoint(x: anchor.x * scale + entry.offset.dx, y: anchor.y * scale + entry.offset.dy)
    }

    private static func circle(_ radius: Double) -> PlacementSpread.Outline { .circle(radius) }

    private static func length(_ vector: CGVector) -> Double {
        (Double(vector.dx) * Double(vector.dx) + Double(vector.dy) * Double(vector.dy)).squareRoot()
    }

    // MARK: - The allowance and the bloom

    @Test func theAllowanceIsWholeAtARegionAndNoneAtACity() {
        #expect(PlacementSpread.allowance(zoom: 4) == 1)
        #expect(PlacementSpread.allowance(zoom: 6) == 1)
        #expect(PlacementSpread.allowance(zoom: 8) == 0.5)
        #expect(PlacementSpread.allowance(zoom: 10) == 0)
        #expect(PlacementSpread.allowance(zoom: 14) == 0)
        #expect(PlacementSpread.allowance(zoom: .nan) == 0)
    }

    /// Wide open from a region to zoom 8, shut near a city's zoom, gradual
    /// between.
    @Test func theFlowerOpensAtARegionAndShutsNearACity() {
        #expect(PlacementSpread.bloom(allowance: 1) == 1)
        #expect(PlacementSpread.bloom(allowance: PlacementSpread.openAllowance) == 1)
        #expect(PlacementSpread.bloom(allowance: PlacementSpread.shutAllowance) == 0)
        #expect(PlacementSpread.bloom(allowance: 0) == 0)
        let middle = PlacementSpread.bloom(allowance: 0.3)
        #expect(middle > 0.4 && middle < 0.6)
        #expect(PlacementSpread.bloom(allowance: .nan) == 0)
    }

    // MARK: - The ring

    /// Checks a ring's rules: every pair `gap` apart, every petal `clearance`
    /// from the dot's edge, and the radius the smallest that keeps them.
    private static func expectRing(
        _ ring: PlacementSpread.Ring, _ petals: [PlacementSpread.Outline], gap: Double = 6, clearance: Double = 16
    ) {
        let spots = ring.spots
        for index in petals.indices {
            #expect(PlacementSpread.dotGap(petals[index], at: spots[index]) >= clearance - 1e-6,
                    "petal \(index) nearer the dot than \(clearance)")
            for other in petals.indices where other > index {
                #expect(PlacementSpread.gap(petals[index], at: spots[index], petals[other], at: spots[other])
                    >= gap - 1e-6, "petals \(index) and \(other) nearer than \(gap)")
            }
        }
    }

    /// Ten default faces: one ring, 6 pt between neighbours, 16 pt from the
    /// dot, the smallest radius that keeps both — a point less breaks one.
    @Test func tenFacesCloseOnOneRingAtTheGap() throws {
        let petals = Array(repeating: Self.circle(24), count: 10)
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        Self.expectRing(ring, petals)
        #expect(ring.angles.first == 0, "the anchor at its heading")
        let spots = ring.spots
        let gaps = petals.indices.map { index in
            PlacementSpread.gap(petals[index], at: spots[index], petals[(index + 1) % 10], at: spots[(index + 1) % 10])
        }
        #expect((gaps.min() ?? 0) < 6.01, "packed at the gap: \(gaps)")
        let smaller = PlacementSpread.Ring(radius: ring.radius - 1, angles: ring.angles)
        let tight = smaller.spots
        #expect(petals.indices.contains { index in
            PlacementSpread.gap(petals[index], at: tight[index], petals[(index + 1) % 10], at: tight[(index + 1) % 10])
                < 6
        }, "a smaller ring breaks the gap")
        let turns = ring.angles
        #expect(zip(turns, turns.dropFirst()).allSatisfy { $0 < $1 }, "clockwise")
    }

    /// Two petals stand opposite, each 16 pt from the dot: the ring is as
    /// small as the dot's clearance allows.
    @Test func twoPetalsStandOppositeAtTheDotsClearance() throws {
        let petals = [Self.circle(24), Self.circle(24)]
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        Self.expectRing(ring, petals)
        #expect(abs(ring.radius - (24 + 16 + PlacementSpread.dotDiameter / 2)) < 0.01, "\(ring.radius)")
        #expect(abs(ring.angles[1] - Double.pi) < 1e-6, "opposite")
        #expect(PlacementSpread.ring([Self.circle(24)], start: 0, gap: 6, clearance: 16) == nil, "under two petals")
    }

    /// A large anchor (the heard media's 4:5) takes the room it needs: the
    /// ring keeps it 16 pt from the dot, and its neighbours stand farther
    /// round than two small petals stand from each other.
    @Test func aLargeAnchorTakesTheRoomItNeeds() throws {
        let media = PlacementSpread.Outline(halfWidth: 67, halfHeight: 84, corner: 16)
        let petals = [media] + Array(repeating: Self.circle(24), count: 7)
        let ring = try #require(PlacementSpread.ring(petals, start: Double.pi / 2, gap: 6, clearance: 16))
        Self.expectRing(ring, petals)
        let angles = ring.angles
        let afterAnchor = angles[1] - angles[0]
        let between = angles[3] - angles[2]
        #expect(afterAnchor > between + 0.05, "the anchor covers more of the turn: \(afterAnchor) vs \(between)")
        #expect(abs(angles[0] - Double.pi / 2) < 1e-12, "the anchor at its heading")
    }

    /// Petals keep their own shapes: a rounded square's corners, not its
    /// bounding circle, set its gap.
    @Test func roundedSquaresAreSpacedByTheirOwnOutline() throws {
        let square = PlacementSpread.Outline(halfWidth: 24, halfHeight: 24, corner: 6)
        let petals = [Self.circle(24), square, Self.circle(24), square]
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        Self.expectRing(ring, petals)
    }

    @Test func theAnchorFacesTheMostRoomAndTheFreeMapsCentreOnATie() {
        var room = Array(repeating: 40.0, count: 16)
        room[5] = 200
        #expect(abs(PlacementSpread.heading(room: room, towards: nil) - 5 * Double.pi / 8) < 1e-12)
        let even = Array(repeating: 100.0, count: 16)
        // Towards the right (east): heading a quarter turn clockwise.
        #expect(abs(PlacementSpread.heading(room: even, towards: CGVector(dx: 1, dy: 0)) - Double.pi / 2) < 1e-12)
        #expect(PlacementSpread.heading(room: even, towards: nil) == 0, "straight up by default")
    }

    /// A grown petal steps out from the dot, and pushes its neighbours
    /// straight out just enough; nothing else moves.
    @Test func aGrownPetalPushesItsNeighboursStraightOut() throws {
        let petals = Array(repeating: Self.circle(24), count: 8)
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        let ids = (0..<8).map { "p\($0)" }
        let spots = Dictionary(uniqueKeysWithValues: zip(ids, ring.spots))
        let laid = Dictionary(uniqueKeysWithValues: zip(ids, petals))
        var now = laid
        now["p0"] = Self.circle(40)
        let grown = PlacementSpread.grown(spots, petals: ids, now: now, laid: laid, gap: 6, clearance: 16)
        let big = try #require(grown["p0"])
        #expect(PlacementSpread.dotGap(Self.circle(40), at: big) >= 16 - 1e-6, "the grown petal keeps the dot clear")
        for id in ids.dropFirst() {
            let was = try #require(spots[id]), moved = try #require(grown[id])
            #expect(abs(was.dx * moved.dy - was.dy * moved.dx) < 1e-6 * max(1, Self.length(was) * Self.length(moved)),
                    "\(id) moved straight out")
            #expect(Self.length(moved) >= Self.length(was) - 1e-9)
            #expect(PlacementSpread.gap(Self.circle(24), at: moved, Self.circle(40), at: big) >= 6 - 1e-6)
        }
        #expect(grown["p4"] == spots["p4"], "the far side does not move")
        #expect(PlacementSpread.grown(spots, petals: ids, now: laid, laid: laid, gap: 6, clearance: 16) == spots)
    }

    // MARK: - The flower

    private struct Flower {
        let dot: CGPoint
        let petals: [(id: String, point: CGPoint, radius: Double)]
    }

    private static func flower(
        _ name: String, at dot: CGPoint, in candidates: [PlacementCandidate], layout: PlacementLayout
    ) throws -> Flower {
        let ids = try #require(layout.flowers["\(name)-top"])
        let config = PlacementConfig.default
        let petals = try ids.map { id in
            let entry = try #require(layout.entries.first { $0.id == id })
            let point = try #require(Self.point(of: id, in: candidates, layout: layout))
            return (id, point, (entry.diameter ?? 2 * config.radius(of: entry.tier)) / 2)
        }
        return Flower(dot: dot, petals: petals)
    }

    /// Before: one face for the city. With the spread: a flower — the face
    /// and nine of its hidden posts on one ring round the city's point, the
    /// most liked first, each a petal's size, 6 pt apart, 16 pt clear of the
    /// dot, the rest still reached through the group.
    @Test func aCityBecomesAFlowerOfTenAtMost() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: nil)
        #expect(before.entries.filter(\.tier.isFace).map(\.id) == ["paris-top"], "one face for the city")
        #expect(before.flowers.isEmpty)
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: after)
        #expect(flower.petals.count == 10, "ten petals, the anchor included")
        #expect(flower.petals.map(\.id) == ["paris-top"] + (0..<9).map { "paris-\($0)" }, "the most liked first")
        #expect(after.entries.count == 10, "the posts past ten stay hidden")
        let distances = flower.petals.map { hypot($0.point.x - Self.city.x, $0.point.y - Self.city.y) }
        let ring = try #require(distances.first)
        #expect(distances.allSatisfy { abs($0 - ring) < 1e-6 }, "one ring")
        for (index, one) in flower.petals.enumerated() {
            #expect(hypot(one.point.x - Self.city.x, one.point.y - Self.city.y) - one.radius
                    >= 16 + PlacementSpread.dotDiameter / 2 - 1e-6, "\(one.id) nearer the dot than 16 pt")
            for other in flower.petals.dropFirst(index + 1) {
                #expect(hypot(one.point.x - other.point.x, one.point.y - other.point.y) - one.radius - other.radius
                        >= 6 - 1e-6, "\(one.id) nearer \(other.id) than 6 pt")
            }
        }
        #expect(after.groups["paris-top"] == before.groups["paris-top"], "the group stays whole")
    }

    /// A petal's tap opens its post, then its anchor and the rest of the
    /// anchor's group; the anchor's own group stays whole.
    @Test func aPetalOpensItsPostThenItsAnchorsGroup() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: nil)
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let whole = try #require(before.groups["paris-top"])
        #expect(after.groups["paris-top"] == whole)
        let group = try #require(after.groups["paris-0"])
        #expect(group.first == "paris-top")
        #expect(Array(group.dropFirst()) == whole.filter { $0 != "paris-0" })
    }

    /// With something in the way above the city, the anchor does not face it.
    @Test func theAnchorFacesAwayFromWhatIsInTheWay() throws {
        let pile = Self.pile("paris", at: Self.city, count: 6)
        let wall = (0..<5).map { index in
            Self.candidate("wall-\(index)", x: Double(Self.city.x) - 120 + Double(index) * 60,
                           y: Double(Self.city.y) - 110, score: 5_000 - Double(index))
        }
        let candidates = pile + wall
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let anchor = try #require(Self.point(of: "paris-top", in: candidates, layout: layout))
        #expect(layout.flowers["paris-top"] != nil)
        #expect(anchor.y > Self.city.y, "the anchor faces the free room below: \(anchor)")
    }

    /// Room for fewer petals: fewer; room for under two: no flower, the face
    /// on its point and no dot.
    @Test func fewerPetalsWhenTheRoomIsShortAndNoneUnderTwo() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let tight = CGRect(x: Self.city.x - 110, y: Self.city.y - 110, width: 220, height: 220)
        let some = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: tight))
        let petals = try #require(some.flowers["paris-top"])
        #expect(petals.count >= 2 && petals.count < 10, "\(petals.count) petals")
        let none = CGRect(x: Self.city.x - 40, y: Self.city.y - 40, width: 80, height: 80)
        let shut = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: none))
        #expect(shut.flowers.isEmpty)
        #expect(shut == Self.layout(candidates, spread: nil), "the face stands on its point")
    }

    /// Zooming in closes the flower: each petal stands part way from its
    /// own true point to its spot on the ring; shut, the layout is the pass's.
    @Test func zoomingInClosesTheFlower() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let open = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let half = Self.layout(candidates, spread: PlacementSpread(allowance: 0.3))
        let bloom = PlacementSpread.bloom(allowance: 0.3)
        #expect(half.flowers["paris-top"] == open.flowers["paris-top"], "the same petals")
        for id in try #require(open.flowers["paris-top"]) {
            let ring = try #require(Self.point(of: id, in: candidates, layout: open))
            let now = try #require(Self.point(of: id, in: candidates, layout: half))
            let own = try #require(candidates.first { $0.id == id }?.anchor)
            #expect(abs(Double(now.x) - (own.x + (Double(ring.x) - own.x) * bloom)) < 1e-6, "\(id) off its path")
            #expect(abs(Double(now.y) - (own.y + (Double(ring.y) - own.y) * bloom)) < 1e-6, "\(id) off its path")
        }
        let pass = Self.layout(candidates, spread: nil)
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 0.05)) == pass)
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 0)) == pass)
    }

    /// Where nothing collapses, the layout is the pass's exactly.
    @Test func nothingHiddenIsTodaysLayout() {
        let apart = (0..<6).map { Self.candidate("p\($0)", x: Double($0) * 120, y: 0, score: Double($0)) }
        #expect(Self.layout(apart, spread: PlacementSpread(allowance: 1)) == Self.layout(apart, spread: nil))
    }

    // MARK: - Held (#2829)

    /// The selected flower holds: the same step, the same layout; no petal
    /// comes or goes; the focus grows in place.
    @Test func theSelectedFlowerHoldsStepAfterStep() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        var memory = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"]).spreadMemory
        let laid = try #require(memory.flowers["paris-top"], "the flower is kept as laid")
        var seen: [String: PlacementLayout] = [:]
        var counts: Set<Int> = []
        for focus in ["paris-top", "paris-2", "paris-3", "paris-8", "paris-2", "paris-top", "paris-8"] {
            let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1, memory: memory), topIDs: [focus])
            #expect(layout.entries.first { $0.id == focus }?.tier == .topFirst, "\(focus) grows")
            if let earlier = seen[focus] { #expect(layout.entries == earlier.entries, "\(focus): the same layout") }
            seen[focus] = layout
            counts.insert(layout.entries.count)
            #expect(layout.spreadMemory.flowers["paris-top"] == laid, "the flower never changes")
            #expect(layout.flowers["paris-top"] == laid.petals)
            memory = layout.spreadMemory
        }
        #expect(counts.count == 1, "no petal comes or goes: \(counts)")
    }

    /// Focusing a petal: it grows, keeping the dot clear; every other petal
    /// keeps its direction from the dot, never nearer, clear of it.
    @Test func aFocusedPetalGrowsAndPushesTheOthersStraightOut() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let focused = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: resting.spreadMemory), topIDs: ["paris-3"]
        )
        let before = try Self.flower("paris", at: Self.city, in: candidates, layout: resting)
        let after = try Self.flower("paris", at: Self.city, in: candidates, layout: focused)
        #expect(Set(before.petals.map(\.id)) == Set(after.petals.map(\.id)), "no petal comes or goes")
        let big = try #require(after.petals.first { $0.id == "paris-3" })
        #expect(big.radius > 24, "it grew")
        for petal in after.petals where petal.id != "paris-3" {
            let was = try #require(before.petals.first { $0.id == petal.id })
            let out = CGVector(dx: was.point.x - Self.city.x, dy: was.point.y - Self.city.y)
            let now = CGVector(dx: petal.point.x - Self.city.x, dy: petal.point.y - Self.city.y)
            #expect(abs(Double(out.dx * now.dy - out.dy * now.dx)) < 1e-6 * max(1, Self.length(out) * Self.length(now)))
            #expect(Self.length(now) >= Self.length(out) - 1e-6)
            if petal.id != "paris-top" {
                #expect(hypot(petal.point.x - big.point.x, petal.point.y - big.point.y) - petal.radius - big.radius
                        >= 6 - 0.01, "\(petal.id) under the focus")
            }
        }
    }

    /// Through a little zoom the selected flower keeps its size on the
    /// screen: no re-lay, every petal the same offset from the dot.
    @Test func aZoomHoldsTheFlowersSizeOnTheScreen() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let spread = PlacementSpread(allowance: 1, memory: before.spreadMemory)
        let held = Self.layout(candidates, spread: spread, topIDs: ["paris-top"])
        let zoomed = Self.layout(candidates, spread: spread, topIDs: ["paris-top"], scale: 0.75)
        #expect(zoomed.spreadMemory.flowers["paris-top"] == before.spreadMemory.flowers["paris-top"], "not laid again")
        let dot = CGPoint(x: Self.city.x * 0.75, y: Self.city.y * 0.75)
        for id in try #require(held.flowers["paris-top"]) {
            let near = try #require(Self.point(of: id, in: candidates, layout: held))
            let far = try #require(Self.point(of: id, in: candidates, layout: zoomed, scale: 0.75))
            #expect(abs((near.x - Self.city.x) - (far.x - dot.x)) < 1e-6
                && abs((near.y - Self.city.y) - (far.y - dot.y)) < 1e-6, "\(id) moved on the screen")
        }
    }

    /// Zoomed out past half a zoom level, the flower is laid again.
    @Test func zoomingOutFarLaysTheFlowerAgain() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let zoomed = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: before.spreadMemory), topIDs: ["paris-top"],
            scale: 0.5
        )
        let flower = try #require(zoomed.spreadMemory.flowers["paris-top"])
        #expect(abs(flower.scale - 0.5) < 1e-9, "laid again at the new scale")
    }

    /// The allowance dropping by a quarter lays the flower again (#2829).
    @Test func zoomingInPastTheAllowanceLaysTheFlowerAgain() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let near = Self.layout(
            candidates, spread: PlacementSpread(allowance: 0.8, memory: before.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(near.spreadMemory.flowers["paris-top"]?.allowance == 1, "a little zoom holds it")
        let far = Self.layout(
            candidates, spread: PlacementSpread(allowance: 0.7, memory: before.spreadMemory), topIDs: ["paris-top"]
        )
        #expect(far.spreadMemory.flowers["paris-top"]?.allowance == 0.7, "laid again")
    }

    /// The selected flower comes first: a post that turns up on a petal's
    /// spot makes room for it, never the reverse.
    @Test func theRestOfTheMapMakesRoomForTheSelectedFlower() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: ["paris-top"])
        let spread = PlacementSpread(allowance: 1, memory: before.spreadMemory)
        let held = Self.layout(candidates, spread: spread, topIDs: ["paris-top"])
        let petal = try #require(held.entries.last { $0.diameter != nil })
        let spot = try #require(Self.point(of: petal.id, in: candidates, layout: held))
        let late = Self.candidate("late", x: spot.x, y: spot.y, score: 5_000)
        let after = Self.layout(candidates + [late], spread: spread, topIDs: ["paris-top"])
        for entry in held.entries {
            #expect(after.entries.contains(entry), "\(entry.id) holds its place")
        }
        if let moved = Self.point(of: "late", in: candidates + [late], layout: after) {
            #expect(hypot(moved.x - spot.x, moved.y - spot.y) > 1, "the late post makes room")
        }
    }

    // MARK: - The limits (#2822)

    /// Two cities side by side: no petal of one stands nearer the other's
    /// posts than its own dot, and no two petals overlap.
    @Test func noPetalStandsNearerAnotherPlace() throws {
        let paris = Self.pile("paris", at: Self.city, count: 14)
        let lille = Self.pile("lille", at: CGPoint(x: 400 + 150, y: 400), count: 14, top: 900)
        let candidates = paris + lille
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let lillePoints = lille.map { CGPoint(x: $0.anchor.x, y: $0.anchor.y) }
        for entry in layout.entries where entry.id.hasPrefix("paris-") {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            let own = hypot(point.x - Self.city.x, point.y - Self.city.y)
            #expect(lillePoints.allSatisfy { hypot(point.x - $0.x, point.y - $0.y) >= own },
                    "\(entry.id) stands nearer Lille than Paris")
        }
        let config = PlacementConfig.default
        let placed = try layout.entries.map { entry in
            (entry, try #require(Self.point(of: entry.id, in: candidates, layout: layout)))
        }
        func radius(_ entry: PlacementEntry) -> Double { (entry.diameter ?? 2 * config.radius(of: entry.tier)) / 2 }
        for (index, (one, at)) in placed.enumerated() {
            for (other, there) in placed.dropFirst(index + 1) {
                #expect(hypot(at.x - there.x, at.y - there.y) + 0.001 >= radius(one) + radius(other),
                        "\(one.id) overlaps \(other.id)")
            }
        }
    }

    /// The border: a land that ends at the city's meridian keeps every petal
    /// west of it; a city on the sea spreads nothing.
    @Test func theFlowerStaysInTheCitysCountryAndOffTheSea() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let west = PlacementSpread(allowance: 1, land: { anchor in
            let border = anchor.longitude
            return { $0.longitude <= border + 1e-9 }
        })
        let layout = Self.layout(candidates, spread: west)
        let petals = try #require(layout.flowers["paris-top"])
        #expect(petals.count >= 2)
        for id in petals {
            let point = try #require(Self.point(of: id, in: candidates, layout: layout))
            #expect(point.x <= Self.city.x + 0.001, "\(id) crossed the border")
        }
        let sea = PlacementSpread(allowance: 1, land: { _ in nil })
        #expect(Self.layout(candidates, spread: sea) == Self.layout(candidates, spread: nil), "a face on the sea")
    }

    /// The chrome: no petal stands outside the free map.
    @Test func theFlowerStaysOffTheChrome() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let free = CGRect(x: 0, y: 330, width: 1000, height: 1000)
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: free))
        #expect(layout.flowers["paris-top"] != nil)
        for entry in layout.entries {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            let radius = (entry.diameter ?? 2 * PlacementConfig.default.radius(of: entry.tier)) / 2
            #expect(point.y - radius >= free.minY - 0.001, "\(entry.id) under the bar")
        }
    }

    /// The resting layout never holds the spread: the neighbours come back
    /// to where the pass alone puts them.
    @Test func theRestingLayoutHoldsNoFlower() {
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
