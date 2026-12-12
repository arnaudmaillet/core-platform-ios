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

    // MARK: - Bigger, farther (the owner's rule 2)

    private static let rule = PlacementSpread.DistanceRule.owners
    /// The 4:5 heard media at the area of a 146.5 pt square (#2811).
    private static let media = PlacementSpread.Outline(halfWidth: 65.47, halfHeight: 81.84, corner: 36)

    /// Whether `spot` stands on `ray`'s line, on its side of the dot.
    private static func onRay(_ spot: CGVector, _ ray: CGVector) -> Bool {
        let cross = Double(spot.dx * ray.dy - spot.dy * ray.dx)
        let along = Double(spot.dx * ray.dx + spot.dy * ray.dy)
        return abs(cross) < 1e-6 * max(1, length(spot) * length(ray)) && along > 0
    }

    /// The organic spots of `ids` on `ring`, nothing in the way.
    private static func organic(_ ring: PlacementSpread.Ring, _ ids: [String], _ petals: [PlacementSpread.Outline])
        -> [CGVector]? {
        PlacementSpread.organic(
            ring, ids: ids, petals: petals, rule: rule, gap: 6, clearance: 16
        ) { _, _ in true }
    }

    /// Rule 2, d = d0 + k·R: the distance grows with the size, linearly;
    /// the owner's figures as he gave them (85 px, 2.2, his table's leaves
    /// within a pixel), mapped at 1.2 pt per px; a 48 pt petal at d/R 6.45,
    /// an 88 pt top at 4.5, the heard media at 3.6. A shape's size is the
    /// half side of the square of its area.
    @Test func aPetalStandsFartherTheBiggerItIs() {
        #expect(abs(Self.rule.offset - 85 * MapFlowerBranch.unit) < 1e-9 && Self.rule.slope == 2.2)
        let half = Self.rule.scaled(0.5)
        #expect(abs(half.offset - 51) < 1e-9 && half.slope == 2.2, "d0 scales with the map, k not")
        let pixels = PlacementSpread.DistanceRule(offset: 85, slope: 2.2)
        let table: [(radius: Double, distance: Double)] = [
            (66, 230), (20, 129), (34, 160), (17, 122), (44, 182), (22, 133), (30, 151), (28, 147),
        ]
        for leaf in table {
            let ruled = pixels.distance(of: .circle(leaf.radius))
            #expect(abs(ruled - leaf.distance) < 1, "the owner's \(leaf.radius) px leaf: \(ruled) px")
        }
        var last = 0.0
        for radius in stride(from: 12.0, through: 90, by: 6) {
            let ruled = Self.rule.distance(of: Self.circle(radius))
            #expect(ruled > last, "\(radius) pt farther than the size before")
            last = ruled
        }
        func ratio(_ outline: PlacementSpread.Outline) -> Double {
            Self.rule.distance(of: outline) / PlacementSpread.size(of: outline)
        }
        #expect(abs(ratio(Self.circle(24)) - 6.45) < 0.01, "a 48 pt petal: \(ratio(Self.circle(24)))")
        #expect(abs(ratio(Self.circle(44)) - 4.52) < 0.01, "an 88 pt top: \(ratio(Self.circle(44)))")
        #expect(abs(ratio(Self.media) - 3.59) < 0.01, "the heard media: \(ratio(Self.media))")
        let square = PlacementSpread.Outline(halfWidth: 24, halfHeight: 24, corner: 6)
        #expect(PlacementSpread.size(of: square) == 24 && PlacementSpread.size(of: Self.circle(24)) == 24)
        #expect(abs(PlacementSpread.size(of: Self.media) - 73.2) < 0.01, "the half side of its area's square")
    }

    /// A petal's inset is its post's id's: the same on every call, a little
    /// at odd places round the ring and more at even ones, none for the
    /// anchor; ids spread over each range.
    @Test func aPetalsInsetIsSeededByItsIDAndBounded() {
        #expect(PlacementSpread.inset(of: "paris-3", at: 3) == PlacementSpread.inset(of: "paris-3", at: 3))
        #expect(PlacementSpread.seed(of: "paris-3") == PlacementSpread.seed(of: "paris-3"))
        #expect(PlacementSpread.inset(of: "paris-top", at: 0) == 0, "the anchor at its distance")
        #expect(PlacementSpread.outerInset.upperBound < PlacementSpread.innerInset.lowerBound, "out and in by turns")
        var seeds: Set<Double> = []
        for index in 0..<400 {
            let id = "post-\(index)"
            let seed = PlacementSpread.seed(of: id)
            #expect(seed >= 0 && seed < 1)
            seeds.insert((seed * 10).rounded(.down))
            let outer = PlacementSpread.inset(of: id, at: 1 + 2 * (index % 4))
            let inner = PlacementSpread.inset(of: id, at: 2 + 2 * (index % 4))
            #expect(PlacementSpread.outerInset.contains(outer), "\(id) out: \(outer)")
            #expect(PlacementSpread.innerInset.contains(inner), "\(id) in: \(inner)")
            #expect(outer > 0, "never at the anchor's distance")
        }
        #expect(seeds.count == 10, "ids that differ in their last characters spread over the range: \(seeds)")
    }

    /// Ten petals, nothing in the way: each on its own ray of the packed
    /// ring at rule 2's distance — the anchor at it, the farthest; the others
    /// a little in, out and in by turns, d/R about 6 — the gaps and the dot's
    /// clearance kept; the same spots on every call.
    @Test func theOrganicRingStandsAtRuleTwosDistances() throws {
        let petals = Array(repeating: Self.circle(24), count: 10)
        let ids = ["top"] + (0..<9).map { "p\($0)" }
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        let spots = try #require(Self.organic(ring, ids, petals))
        #expect(spots == Self.organic(ring, ids, petals), "deterministic")
        #expect(PlacementSpread.keeps(spots, petals: petals, gap: 6, clearance: 16), "6 pt apart, 16 pt from the dot")
        let radii = spots.map(Self.length)
        let ruled = Self.rule.distance(of: Self.circle(24))
        #expect(abs(radii[0] - ruled) < 1e-9, "the anchor at its distance: \(radii[0])")
        for index in petals.indices {
            #expect(Self.onRay(spots[index], ring.spots[index]), "petal \(index) off its ray")
            #expect(radii[index] > ring.radius, "petal \(index) past the ring")
            let share = radii[index] / 24
            #expect(share >= 5.6 && share <= 6.46, "petal \(index): d/R \(share)")
            if index > 0 { #expect(radii[index] < radii[0], "the anchor the farthest") }
            // Out from its neighbours but the anchor, which stands the farthest.
            if index % 2 == 1 {
                let neighbours = [index - 1, (index + 1) % 10].filter { $0 != 0 }
                #expect(neighbours.allSatisfy { radii[index] > radii[$0] },
                        "petal \(index) stands out from its neighbours: \(radii)")
            }
        }
    }

    /// The heard media as the anchor, rounded squares and circles round it:
    /// the anchor, the largest, stands the farthest, at rule 2's distance;
    /// the rules hold; and its branch now lands tangent (rule 3's power past
    /// its floor), its neighbours' flaring late.
    @Test func aLargeAnchorStandsFarthestAndItsBranchLandsTangent() throws {
        let square = PlacementSpread.Outline(halfWidth: 24, halfHeight: 24, corner: 19.2)
        let mixed = [Self.media] + (0..<9).map { $0 % 3 == 1 ? square : Self.circle(24) }
        let ids = ["top"] + (0..<9).map { "m\($0)" }
        let ring = try #require(PlacementSpread.ring(mixed, start: 3 * Double.pi / 2, gap: 6, clearance: 16))
        let spots = try #require(Self.organic(ring, ids, mixed))
        #expect(PlacementSpread.keeps(spots, petals: mixed, gap: 6, clearance: 16))
        let radii = spots.map(Self.length)
        #expect(abs(radii[0] - Self.rule.distance(of: Self.media)) < 1e-9)
        #expect(radii.dropFirst().allSatisfy { $0 < radii[0] - 80 }, "the anchor the farthest: \(radii)")
        let dot = CGPoint(x: 400, y: 400)
        let branches = try zip(mixed, spots).map { outline, spot in
            try #require(MapFlowerBranch(
                dot: dot, centre: CGPoint(x: dot.x + spot.dx, y: dot.y + spot.dy), outline: outline, alpha: 0.28
            ))
        }
        let anchor = try #require(branches.first)
        #expect(anchor.flareCurve > MapFlowerBranch.flareFloor, "tangent, not held at the floor: \(anchor.flareCurve)")
        #expect(branches.dropFirst().allSatisfy { $0.flareCurve > 3.5 }, "the petals flare late")
    }

    /// A face outside the flower stands on a petal's spot: the petal slides
    /// in along its own ray to clear it, never out past its distance; the
    /// others keep their spots. Nothing between its distance and the ring
    /// clears it: no organic spot (the ring turns).
    @Test func aPetalSlidesInAlongItsRayToClearAnOutsideFace() throws {
        let petals = Array(repeating: Self.circle(24), count: 8)
        let ids = ["top"] + (0..<7).map { "p\($0)" }
        let ring = try #require(PlacementSpread.ring(petals, start: 0, gap: 6, clearance: 16))
        let free = try #require(Self.organic(ring, ids, petals))
        func clearing(_ face: PlacementSpread.Outline, at centre: CGVector) -> (Int, CGVector) -> Bool {
            { index, spot in
                PlacementSpread.gap(petals[index], at: spot, face, at: centre) >= PlacementSpread.touch
            }
        }
        // Just past petal 1's spot: it covers that spot.
        let unit = CGVector(dx: free[1].dx / Self.length(free[1]), dy: free[1].dy / Self.length(free[1]))
        let beyond = Self.length(free[1]) + 30
        let outside = CGVector(dx: unit.dx * beyond, dy: unit.dy * beyond)
        #expect(PlacementSpread.gap(petals[1], at: free[1], Self.circle(24), at: outside) < 0, "it covers the spot")
        let slid = try #require(PlacementSpread.organic(
            ring, ids: ids, petals: petals, rule: Self.rule, gap: 6, clearance: 16,
            allowed: clearing(Self.circle(24), at: outside)
        ))
        #expect(Self.onRay(slid[1], ring.spots[1]), "along its own ray")
        #expect(Self.length(slid[1]) < Self.length(free[1]) && Self.length(slid[1]) >= ring.radius - 1e-9, "in")
        #expect(PlacementSpread.gap(petals[1], at: slid[1], Self.circle(24), at: outside) >= PlacementSpread.touch)
        #expect(Array(slid.dropFirst(2)) == Array(free.dropFirst(2)) && slid[0] == free[0], "the others stay")
        // The anchor too slides in rather than turn the flower.
        let pastAnchor = Self.length(free[0]) + 30
        let overAnchor = CGVector(dx: free[0].dx / Self.length(free[0]) * pastAnchor,
                                  dy: free[0].dy / Self.length(free[0]) * pastAnchor)
        let anchorIn = try #require(PlacementSpread.organic(
            ring, ids: ids, petals: petals, rule: Self.rule, gap: 6, clearance: 16,
            allowed: clearing(Self.circle(24), at: overAnchor)
        ))
        #expect(Self.onRay(anchorIn[0], ring.spots[0]) && Self.length(anchorIn[0]) < Self.length(free[0]))
        // The radii a petal tries: its distance first, then in to the ring.
        let stops = PlacementSpread.rayRadii(target: 150, floor: 90)
        #expect(stops.first == 150 && stops.last == 90 && zip(stops, stops.dropFirst()).allSatisfy { $0 > $1 })
        #expect(PlacementSpread.rayRadii(target: 60, floor: 90).allSatisfy { $0 == 90 }, "never under the ring")
        // Nothing on its ray clears it: no organic spot.
        let blocked = PlacementSpread.organic(
            ring, ids: ids, petals: petals, rule: Self.rule, gap: 6, clearance: 16
        ) { index, _ in index != 3 }
        #expect(blocked == nil)
    }

    // MARK: - The flower

    private struct Flower {
        let dot: CGPoint
        let petals: [(id: String, point: CGPoint, radius: Double)]
    }

    private static func flower(
        _ name: String, at dot: CGPoint, in candidates: [PlacementCandidate], layout: PlacementLayout,
        scale: Double = 1
    ) throws -> Flower {
        let ids = try #require(layout.flowers["\(name)-top"])
        let config = PlacementConfig.default
        let petals = try ids.map { id in
            let entry = try #require(layout.entries.first { $0.id == id })
            let point = try #require(Self.point(of: id, in: candidates, layout: layout, scale: scale))
            return (id, point, (entry.diameter ?? 2 * config.radius(of: entry.tier)) / 2)
        }
        return Flower(dot: dot, petals: petals)
    }

    /// Before: one face for the city. With the spread: a flower — the face
    /// and nine of its hidden posts round the city's point, the most liked
    /// first, each a petal's size at rule 2's distance (the anchor at it, the
    /// others a little in), 6 pt apart, 16 pt clear of the dot, the rest
    /// still reached through the group.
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
        let distances = flower.petals.map { Double(hypot($0.point.x - Self.city.x, $0.point.y - Self.city.y)) }
        let ruled = Self.rule.distance(of: Self.circle(24))
        #expect(abs((distances.first ?? 0) - ruled) < 1e-6, "the anchor at its distance: \(distances)")
        let inmost = 1 - PlacementSpread.innerInset.upperBound
        #expect(distances.dropFirst().allSatisfy { $0 >= ruled * inmost - 1e-6 && $0 < ruled },
                "each petal a little in from it: \(distances)")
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

    /// Each petal's distance from the dot over the anchor's, in ring order.
    private static func reaches(of flower: Flower) -> [Double] {
        let radii = flower.petals.map { Double(hypot($0.point.x - flower.dot.x, $0.point.y - flower.dot.y)) }
        return radii.map { $0 / max(radii.first ?? 1, 1e-9) }
    }

    /// The organic ring on the map: the anchor the farthest, its neighbours
    /// out and in by turns, each a little in from it; laid again (another
    /// layout, or another zoom), every petal at the same share of the
    /// anchor's distance.
    @Test func theFlowersPetalsStandAtTheirOwnDistances() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let open = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: open)
        let reaches = Self.reaches(of: flower)
        let inmost = 1 - PlacementSpread.innerInset.upperBound
        #expect(reaches.dropFirst().allSatisfy { $0 < 1 - 1e-6 && $0 >= inmost - 1e-6 }, "\(reaches)")
        for index in stride(from: 1, to: reaches.count, by: 2) {
            let neighbours = [index - 1, (index + 1) % reaches.count].filter { $0 != 0 }
            #expect(neighbours.allSatisfy { reaches[index] > reaches[$0] },
                    "petal \(index) out from its neighbours but the anchor: \(reaches)")
        }
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 1)) == open, "the same layout")
        let zoomed = Self.layout(candidates, spread: PlacementSpread(allowance: 1), scale: 0.75)
        let small = try Self.flower(
            "paris", at: CGPoint(x: Self.city.x * 0.75, y: Self.city.y * 0.75), in: candidates, layout: zoomed,
            scale: 0.75
        )
        #expect(small.petals.map(\.id) == flower.petals.map(\.id))
        for (one, other) in zip(Self.reaches(of: small), reaches) {
            #expect(abs(one - other) < 1e-6, "a petal's reach holds through a zoom: \(one) vs \(other)")
        }
    }

    /// An enclave of another country over a petal's organic spot: the petal
    /// slides along its own ray to clear it; the flower neither turns nor
    /// loses a petal, and every other petal keeps its spot.
    @Test func aPetalSlidesAlongItsRayRatherThanTurnTheFlower() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let open = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: open)
        let spot = flower.petals[1].point
        let enclave = PlacementSpread(allowance: 1, land: { _ in
            { coordinate in
                // ⚠️ NOT `MapPoint(coordinate)`: it clamps the latitude at 85°,
                // and this test's map stands past it, at the world's top.
                let side = WebMercator.worldSide
                let x = (coordinate.longitude + 180) * side / 360
                let stretch = log(tan(Double.pi / 4 + coordinate.latitude * Double.pi / 360))
                let y = (0.5 - stretch / (2 * Double.pi)) * side
                return hypot(x - Double(spot.x), y - Double(spot.y)) > 8
            }
        })
        let around = Self.layout(candidates, spread: enclave)
        let slid = try Self.flower("paris", at: Self.city, in: candidates, layout: around)
        #expect(slid.petals.map(\.id) == flower.petals.map(\.id), "no petal dropped")
        for (index, petal) in slid.petals.enumerated() where index != 1 {
            let was = flower.petals[index].point
            #expect(hypot(petal.point.x - was.x, petal.point.y - was.y) < 1e-6, "\(petal.id) stays")
        }
        let moved = slid.petals[1].point
        #expect(hypot(moved.x - spot.x, moved.y - spot.y) > 8, "it clears the enclave")
        let ray = CGVector(dx: spot.x - Self.city.x, dy: spot.y - Self.city.y)
        #expect(Self.onRay(CGVector(dx: moved.x - Self.city.x, dy: moved.y - Self.city.y), ray), "along its own ray")
        let wasAt = hypot(spot.x - Self.city.x, spot.y - Self.city.y)
        #expect(hypot(moved.x - Self.city.x, moved.y - Self.city.y) < wasAt, "in from its distance")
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

    /// The city's top as the anchor, the largest face (88 pt): it stands the
    /// farthest, at rule 2's distance (d/R 4.5), towards the most room — the
    /// free map's centre, down and right, on a tie — every petal nearer.
    @Test func theLargestFaceStandsFarthestTowardsTheMostRoom() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let free = CGRect(x: Self.city.x - 200, y: Self.city.y - 200, width: 800, height: 800)
        let layout = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, freeArea: free), topIDs: ["paris-top"]
        )
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: layout)
        #expect(flower.petals.count == 10)
        let anchor = try #require(flower.petals.first)
        #expect(anchor.id == "paris-top" && anchor.radius == 44, "the top, 88 pt")
        let distances = flower.petals.map { Double(hypot($0.point.x - Self.city.x, $0.point.y - Self.city.y)) }
        let ruled = Self.rule.distance(of: Self.circle(44))
        #expect(abs(distances[0] - ruled) < 1e-6, "at its distance: \(distances[0]) vs \(ruled)")
        #expect(distances.dropFirst().allSatisfy { $0 < distances[0] - 40 }, "the farthest: \(distances)")
        let way = CGVector(dx: anchor.point.x - Self.city.x, dy: anchor.point.y - Self.city.y)
        #expect(abs(Double(way.dx - way.dy)) < 1e-6 && way.dx > 0, "down and right, the most room: \(way)")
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
