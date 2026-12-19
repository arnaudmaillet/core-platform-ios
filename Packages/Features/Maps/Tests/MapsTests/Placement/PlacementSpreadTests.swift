import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// A place's hidden posts spread round its true point as a flower (#2863;
/// the map's own since #2944): a dot on the point, the anchor face and its first
/// hidden posts packed round it — ten at most, each its own shape, 6 pt apart
/// and 16 pt clear of the dot, the anchor first, facing the most room, the
/// next nested into the first ring's gaps; never over another face, nearer
/// another place, across the border, on the sea or under the chrome; wide
/// open until it shuts near a city's zoom, the layout the pass's. Held as laid
/// (#2829): a change of selection lays no flower again, drops no face and
/// moves none but the selected one and the faces it pushes.
@MainActor
struct PlacementSpreadTests {
    private static let region = MapRect(x: -2000, y: -2000, width: 4000, height: 4000)
    private static let city = CGPoint(x: 400, y: 400)
    /// A default face's radius (48 pt), a top's (88 pt).
    private static let petal = 24.0
    private static let top = 44.0
    /// The packing's rules at scale 1: 6 pt gaps, 16 pt off the dot's edge.
    private static let rules = PlacementSpread.Packing(
        gap: 6, clearance: 16, dot: PlacementSpread.dotDiameter / 2, petalSize: petal
    )
    /// Where a default petal stands nearest the dot: its radius, the
    /// clearance and the dot's radius.
    private static let innermost = petal + 16 + PlacementSpread.dotDiameter / 2

    private static func candidate(_ id: String, x: Double, y: Double, score: Double) -> PlacementCandidate {
        PlacementCandidate(id: id, anchor: MapPoint(x: x, y: y), priority: PlacementPriority(rank: .rest, score: score))
    }

    /// A city: its top post and `count` more within 3 points of it, each
    /// less liked than the last.
    private static func pile(
        _ name: String, at centre: CGPoint, count: Int, top: Double = 1_000
    ) -> [PlacementCandidate] {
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

    /// Every drawn marker's centre on the screen and its radius, by id.
    private static func drawn(
        _ layout: PlacementLayout, in candidates: [PlacementCandidate]
    ) -> [String: (point: CGPoint, radius: Double)] {
        var result: [String: (point: CGPoint, radius: Double)] = [:]
        for entry in layout.entries {
            guard let point = point(of: entry.id, in: candidates, layout: layout) else { continue }
            result[entry.id] = (point, radius(entry))
        }
        return result
    }

    private static func radius(_ entry: PlacementEntry) -> Double {
        (entry.diameter ?? 2 * PlacementConfig.default.radius(of: entry.tier)) / 2
    }

    private static func circle(_ radius: Double) -> PlacementSpread.Outline { .circle(radius) }

    private static func length(_ vector: CGVector) -> Double {
        (Double(vector.dx) * Double(vector.dx) + Double(vector.dy) * Double(vector.dy)).squareRoot()
    }

    private static func distance(_ one: CGPoint, _ other: CGPoint) -> Double {
        Double(hypot(one.x - other.x, one.y - other.y))
    }

    /// The heading of `spot` from the dot, in degrees clockwise from straight
    /// up, 0..<360.
    private static func degrees(_ spot: CGVector) -> Double {
        let angle = PlacementSpread.heading(of: spot) * 180 / Double.pi
        return angle < 0 ? angle + 360 : angle
    }

    /// Whether `moved` stands on `was`'s ray from the dot, no nearer it.
    private static func straightOut(_ was: CGVector, _ moved: CGVector) -> Bool {
        let cross = Double(was.dx * moved.dy - was.dy * moved.dx)
        let along = Double(was.dx * moved.dx + was.dy * moved.dy)
        return abs(cross) < 1e-6 * max(1, length(was) * length(moved)) && along > 0
            && length(moved) >= length(was) - 1e-6
    }

    /// Every pair of `petals` at `spots` `gap` apart at least, every petal
    /// `clearance` off the dot's edge.
    private static func expectRules(
        _ petals: [PlacementSpread.Outline], _ spots: [CGVector], gap: Double = 6, clearance: Double = 16,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for index in petals.indices {
            #expect(PlacementSpread.dotGap(petals[index], at: spots[index]) >= clearance - 1e-6,
                    "petal \(index) nearer the dot than \(clearance)", sourceLocation: sourceLocation)
            for other in petals.indices where other > index {
                #expect(PlacementSpread.gap(petals[index], at: spots[index], petals[other], at: spots[other])
                    >= gap - 1e-6, "petals \(index) and \(other) nearer than \(gap)", sourceLocation: sourceLocation)
            }
        }
    }

    private static func packed(
        _ petals: [PlacementSpread.Outline], heading: Double = 0,
        allowed: (Int, CGVector) -> Bool = { _, _ in true }
    ) throws -> [CGVector] {
        let packed = PlacementSpread.pack(petals, heading: heading, rules: rules, allowed: allowed)
        return try #require(spots(of: packed), "the flower did not pack: \(packed)")
    }

    private static func spots(of packed: PlacementSpread.Packed) -> [CGVector]? {
        guard case let .spots(spots) = packed else { return nil }
        return spots
    }

    // MARK: - The allowance, open or shut

    @Test func theAllowanceIsWholeAtARegionAndNoneAtACity() {
        #expect(PlacementSpread.allowance(zoom: 4) == 1)
        #expect(PlacementSpread.allowance(zoom: 6) == 1)
        #expect(PlacementSpread.allowance(zoom: 8) == 0.5)
        #expect(PlacementSpread.allowance(zoom: 10) == 0)
        #expect(PlacementSpread.allowance(zoom: 14) == 0)
        #expect(PlacementSpread.allowance(zoom: .nan) == 0)
    }

    /// Open from a region to near a city's zoom, shut past it: never half
    /// closed (the owner's device 2026-12-13).
    @Test func theFlowerOpensAtARegionAndShutsNearACity() {
        #expect(PlacementSpread.isOpen(allowance: 1))
        #expect(PlacementSpread.isOpen(allowance: 0.3))
        #expect(PlacementSpread.isOpen(allowance: PlacementSpread.shutAllowance + 0.01))
        #expect(!PlacementSpread.isOpen(allowance: PlacementSpread.shutAllowance))
        #expect(!PlacementSpread.isOpen(allowance: 0))
        #expect(!PlacementSpread.isOpen(allowance: .nan))
    }

    // MARK: - The packing

    /// Ten default faces round the dot: the anchor first, on the heading, as
    /// near the dot as the clearance lets it; five close a ring there, 6 pt
    /// apart; the next five nest into its gaps, each against the two inner
    /// faces beside it, nearer the dot than a face straight behind one.
    @Test func tenFacesPackRoundTheDotTheSecondRingNestedInTheFirstsGaps() throws {
        let petals = Array(repeating: Self.circle(Self.petal), count: 10)
        let spots = try Self.packed(petals)
        Self.expectRules(petals, spots)
        let radii = spots.map(Self.length)
        let headings = spots.map(Self.degrees)
        #expect(abs(radii[0] - Self.innermost) < 1e-6 && abs(spots[0].dx) < 1e-9 && spots[0].dy < 0,
                "the anchor first, straight up on its heading, 16 pt off the dot: \(spots[0])")
        let inner = radii.indices.filter { abs(radii[$0] - Self.innermost) < 1e-6 }
        #expect(inner == [0, 1, 2, 3, 4], "five close the first ring at the dot's clearance: \(radii)")
        let ring = inner.map { headings[$0] }.sorted()
        #expect(zip(ring, ring.dropFirst()).allSatisfy { abs($1 - $0 - 72) < 1e-6 }, "evenly closed: \(ring)")
        let behind = Self.innermost + 2 * Self.petal + 6
        for index in 5..<10 {
            #expect(radii[index] > Self.innermost + 1 && radii[index] < behind - 10,
                    "petal \(index) nests in, not behind: \(radii[index])")
            let gaps = inner.map {
                PlacementSpread.gap(petals[index], at: spots[index], petals[$0], at: spots[$0])
            }.sorted()
            #expect(gaps[0] < 6.01 && gaps[1] < 6.01, "petal \(index) against two inner faces: \(gaps)")
            let between = headings[index].truncatingRemainder(dividingBy: 72)
            #expect(abs(between - 36) < 1e-6, "petal \(index) in a gap of the first ring: \(headings[index])")
        }
    }

    /// The packing is tight: every petal stands where a point nearer the
    /// dot along its ray breaks a rule — the dot's clearance or a gap.
    @Test func everyPetalStandsAsNearTheDotAsTheRulesAllow() throws {
        let square = PlacementSpread.Outline(halfWidth: Self.petal, halfHeight: Self.petal, corner: 6)
        let petals = (0..<10).map { $0 % 3 == 2 ? square : Self.circle(Self.petal) }
        let spots = try Self.packed(petals, heading: 1)
        Self.expectRules(petals, spots)
        for index in petals.indices {
            let length = Self.length(spots[index])
            let share = CGFloat((length - 1) / length)
            let nearer = CGVector(dx: spots[index].dx * share, dy: spots[index].dy * share)
            let breaks = PlacementSpread.dotGap(petals[index], at: nearer) < 16
                || petals.indices.prefix(index).contains {
                    PlacementSpread.gap(petals[index], at: nearer, petals[$0], at: spots[$0]) < 6
                }
            #expect(breaks, "petal \(index) could stand a point nearer the dot")
        }
    }

    /// A flower of three stands as one arc on the heading's side: the
    /// anchor on it, one either side, 135 × 80 pt.
    @Test func aFlowerOfThreeIsOneArcFacingTheHeading() throws {
        let petals = Array(repeating: Self.circle(Self.petal), count: 3)
        let spots = try Self.packed(petals)
        Self.expectRules(petals, spots)
        let xs = spots.map { Double($0.dx) }, ys = spots.map { Double($0.dy) }
        let width = (xs.max() ?? 0) - (xs.min() ?? 0) + 2 * Self.petal
        let height = (ys.max() ?? 0) - (ys.min() ?? 0) + 2 * Self.petal
        #expect(abs(width - 135.5) < 1 && abs(height - 80) < 1, "\(width) × \(height)")
        #expect(ys.allSatisfy { $0 < Self.petal }, "the arc stands on the heading's side")
        #expect(abs(xs[1] + xs[2]) < 1e-6, "one either side of the anchor")
    }

    /// The same petals pack to the same spots, call after call.
    @Test func thePackingIsDeterministic() throws {
        let media = PlacementSpread.Outline(halfWidth: 65.47, halfHeight: 81.84, corner: 16)
        let petals = [media] + (0..<9).map { $0 % 3 == 1 ? PlacementSpread.Outline(
            halfWidth: Self.petal, halfHeight: Self.petal, corner: 19.2
        ) : Self.circle(Self.petal) }
        let one = try Self.packed(petals, heading: 2.1)
        let other = try Self.packed(petals, heading: 2.1)
        #expect(one == other)
        Self.expectRules(petals, one)
        let large = PlacementSpread.dotGap(media, at: one[0])
        #expect(abs(large - 16) < 1e-6, "a large anchor too stands 16 pt off the dot: \(large)")
    }

    /// The room refuses half the dot's surroundings: every petal stands in
    /// the other half, none dropped while there is room; a petal the room
    /// refuses near the dot steps out, a few rows at most; one the room
    /// refuses everywhere within that is refused, at its turn.
    @Test func theRoomIsRespectedAndAPetalDropsOnlyWithNoRoomLeft() throws {
        let petals = Array(repeating: Self.circle(Self.petal), count: 10)
        let below = try Self.packed(petals, heading: Double.pi) { _, spot in Double(spot.dy) - Self.petal >= 0 }
        Self.expectRules(petals, below)
        #expect(below.allSatisfy { Double($0.dy) - Self.petal >= 0 }, "every petal below the line")
        let far = try Self.packed(petals) { index, spot in index != 1 || Self.length(spot) >= 120 }
        Self.expectRules(petals, far)
        let reach = Self.rules.reach
        #expect(Self.length(far[1]) >= 120 && Self.length(far[1]) <= Self.innermost + reach + 1e-6,
                "stepped out within its reach: \(Self.length(far[1]))")
        #expect(abs(reach - 3 * (2 * Self.petal + 6)) < 1e-9, "three rows of default petals")
        let beyond = PlacementSpread.pack(petals, heading: 0, rules: Self.rules) { index, spot in
            index != 3 || Self.length(spot) > Self.innermost + reach + 2
        }
        #expect(beyond == .refused(turn: 3))
        let first = PlacementSpread.pack(petals, heading: 0, rules: Self.rules) { index, _ in index != 0 }
        #expect(first == .refused(turn: 0), "the anchor refused: another heading may hold it")
    }

    @Test func theAnchorFacesTheMostRoomAndTheFreeMapsCentreOnATie() {
        var room = Array(repeating: 40.0, count: 16)
        room[5] = 200
        #expect(abs(PlacementSpread.heading(room: room, towards: nil) - 5 * Double.pi / 8) < 1e-12)
        let even = Array(repeating: 100.0, count: 16)
        // Towards the right (east): heading a quarter turn clockwise.
        #expect(abs(PlacementSpread.heading(room: even, towards: CGVector(dx: 1, dy: 0)) - Double.pi / 2) < 1e-12)
        #expect(PlacementSpread.heading(room: even, towards: nil) == 0, "straight up by default")
        let order = PlacementSpread.headings(room: room, towards: nil)
        #expect(order.count == 16 && order.first == 5 * Double.pi / 8, "the most room first, then the others")
    }

    /// The exact ray tests the packing reads: a circle's span along a ray,
    /// a ray that misses, the dot's clearance.
    @Test func theRayTestsAreExact() throws {
        let up = CGVector(dx: 0, dy: -1)
        let span = try #require(PlacementSpread.span(along: up, of: Self.circle(10), at: CGVector(dx: 0, dy: -50)))
        #expect(abs(span.lowerBound - 40) < 1e-9 && abs(span.upperBound - 60) < 1e-9)
        #expect(PlacementSpread.span(along: up, of: Self.circle(10), at: CGVector(dx: 30, dy: -50)) == nil)
        let blocked = try #require(PlacementSpread.blocked(
            Self.circle(Self.petal), along: up, by: Self.circle(Self.petal), at: CGVector(dx: 0, dy: -100), gap: 6
        ))
        #expect(abs(blocked.lowerBound - 46) < 1e-9 && abs(blocked.upperBound - 154) < 1e-9)
        #expect(abs(PlacementSpread.innermost(Self.circle(Self.petal), along: up, rules: Self.rules) - Self.innermost)
            < 1e-9)
    }

    // MARK: - Holding (#2829)

    private static let ids = ["top"] + (0..<9).map { "p\($0)" }

    /// A grown petal (the focus) steps out to keep the dot clear and pushes
    /// the others straight out, nearest the dot first, each just enough:
    /// every gap holds, between any two petals, the pushed ones' too; one
    /// clear of them all stays. Nothing grown: nothing moves.
    @Test func aGrownPetalPushesTheOthersStraightOutAndKeepsEveryGap() throws {
        let petals = Array(repeating: Self.circle(Self.petal), count: 10)
        let spots = Dictionary(uniqueKeysWithValues: zip(Self.ids, try Self.packed(petals)))
        let laid = Dictionary(uniqueKeysWithValues: zip(Self.ids, petals))
        #expect(PlacementSpread.grown(spots, petals: Self.ids, now: laid, laid: laid, gap: 6, clearance: 16) == spots)
        for focus in ["p0", "p6"] {
            var now = laid
            now[focus] = Self.circle(Self.top)
            let grown = PlacementSpread.grown(spots, petals: Self.ids, now: now, laid: laid, gap: 6, clearance: 16)
            Self.expectRules(Self.ids.compactMap { now[$0] }, Self.ids.compactMap { grown[$0] })
            var moved = 0
            for id in Self.ids {
                let was = try #require(spots[id]), there = try #require(grown[id])
                #expect(Self.straightOut(was, there), "\(focus): \(id) moved straight out")
                guard id != focus, Self.length(there) > Self.length(was) + 1e-6 else { continue }
                moved += 1
                let touches = Self.ids.contains { other in
                    guard other != id, let size = now[other], let at = grown[other] else { return false }
                    return PlacementSpread.gap(Self.circle(Self.petal), at: there, size, at: at) < 6.01
                }
                #expect(touches, "\(focus): \(id) pushed just enough")
            }
            #expect(moved > 0 && moved < 9, "\(focus): its neighbours move, the far side stays (\(moved) moved)")
        }
    }

    /// A petal drawn smaller than laid (an anchor that left the three)
    /// slides in along its ray as near as the others let it, keeping every
    /// rule; nothing else moves; one drawn its laid size stays.
    @Test func aShrunkPetalSlidesInAlongItsRayAndNothingElseMoves() throws {
        let petals = [Self.circle(Self.top)] + Array(repeating: Self.circle(Self.petal), count: 9)
        let spots = Dictionary(uniqueKeysWithValues: zip(Self.ids, try Self.packed(petals)))
        let laid = Dictionary(uniqueKeysWithValues: zip(Self.ids, petals))
        #expect(PlacementSpread.shrunk(spots, petals: Self.ids, now: laid, laid: laid, rules: Self.rules) == spots)
        var now = laid
        now["top"] = Self.circle(Self.petal)
        let shrunk = PlacementSpread.shrunk(spots, petals: Self.ids, now: now, laid: laid, rules: Self.rules)
        let was = try #require(spots["top"]), there = try #require(shrunk["top"])
        #expect(Self.straightOut(there, was) && Self.length(there) < Self.length(was) - 1,
                "in along its ray: \(Self.length(was)) to \(Self.length(there))")
        Self.expectRules(Self.ids.compactMap { now[$0] }, Self.ids.compactMap { shrunk[$0] })
        for id in Self.ids.dropFirst() { #expect(shrunk[id] == spots[id], "\(id) stays") }
    }

    /// A focused post that is no petal joins a held flower on the nearest
    /// free spot among its petals as laid, keeping every rule with them; with
    /// no room, it does not join — never over another face (the owner's
    /// device 2026-12-13).
    @Test func aGuestTakesTheNearestFreeSpotAmongThePetalsAsLaid() throws {
        let petals = Array(repeating: Self.circle(Self.petal), count: 10)
        let spots = try Self.packed(petals)
        let placed = zip(petals, spots).map { (outline: $0, spot: $1) }
        let guest = try #require(PlacementSpread.added(
            Self.circle(Self.petal), to: placed, heading: 0, rules: Self.rules
        ) { _ in true })
        Self.expectRules(petals + [Self.circle(Self.petal)], spots + [guest])
        let all = try Self.packed(petals + [Self.circle(Self.petal)])
        #expect(Array(all.prefix(10)) == spots, "a packing goes petal by petal")
        #expect(guest == all[10], "the spot the next petal packs on")
        let refused = PlacementSpread.added(
            Self.circle(Self.petal), to: placed, heading: 0, rules: Self.rules
        ) { _ in false }
        #expect(refused == nil, "with no room, it does not join")
    }

    // MARK: - The flower on the map

    private struct Flower {
        let dot: CGPoint
        let petals: [(id: String, point: CGPoint, radius: Double)]
    }

    private static func flower(
        _ name: String, at dot: CGPoint, in candidates: [PlacementCandidate], layout: PlacementLayout,
        scale: Double = 1
    ) throws -> Flower {
        let ids = try #require(layout.flowers["\(name)-top"])
        let petals = try ids.map { id in
            let entry = try #require(layout.entries.first { $0.id == id })
            let point = try #require(Self.point(of: id, in: candidates, layout: layout, scale: scale))
            return (id, point, Self.radius(entry))
        }
        return Flower(dot: dot, petals: petals)
    }

    private static func expectRules(_ flower: Flower, sourceLocation: SourceLocation = #_sourceLocation) {
        for (index, one) in flower.petals.enumerated() {
            #expect(distance(one.point, flower.dot) - one.radius >= 16 + PlacementSpread.dotDiameter / 2 - 1e-6,
                    "\(one.id) nearer the dot than 16 pt", sourceLocation: sourceLocation)
            for other in flower.petals.dropFirst(index + 1) {
                #expect(distance(one.point, other.point) - one.radius - other.radius >= 6 - 1e-6,
                        "\(one.id) nearer \(other.id) than 6 pt", sourceLocation: sourceLocation)
            }
        }
    }

    /// Before: one face for the city. With the spread: a flower — the face
    /// and nine of its hidden posts packed round the city's point, the most
    /// liked first, the anchor nearest the dot, five on the first ring and
    /// the rest nested, 6 pt apart, 16 pt clear of the dot; the rest still
    /// reached through the group; the same flower on every call.
    @Test func aCityBecomesACompactFlowerOfTenAtMost() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: nil)
        let faces = before.entries.filter(\.tier.isFace).map(\.id)
        #expect(faces == ["paris-top"], "one face for the city")
        #expect(before.flowers.isEmpty)
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: after)
        let mostLiked: [String] = ["paris-top"] + (0..<9).map { (rank: Int) -> String in "paris-\(rank)" }
        #expect(flower.petals.map(\.id) == mostLiked, "the most liked first")
        #expect(after.entries.count == 10, "the posts past ten stay hidden")
        Self.expectRules(flower)
        let radii: [Double] = flower.petals.map { Self.distance($0.point, Self.city) }
        let inner: Double = Self.innermost
        let outer: Double = inner + 2 * Self.petal + 6 - 10
        #expect(abs(radii[0] - inner) < 1e-6, "the anchor nearest the dot: \(radii)")
        let firstRing: Int = radii.filter { (radius: Double) -> Bool in abs(radius - inner) < 1e-6 }.count
        #expect(firstRing == 5, "five on the first ring: \(radii)")
        #expect(radii.allSatisfy { (radius: Double) -> Bool in radius < outer }, "two rings, nested: \(radii)")
        #expect(after.groups["paris-top"] == before.groups["paris-top"], "the group stays whole")
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 1)) == after, "deterministic")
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
        let rest: [String] = Array(group.dropFirst())
        let others: [String] = whole.filter { (id: String) -> Bool in id != "paris-0" }
        #expect(rest == others)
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

    /// The city's top as the anchor, the largest face (88 pt): packed first,
    /// 16 pt off the dot, towards the most room — the free map's centre,
    /// down and right, on a tie.
    @Test func theAnchorStandsFirstTowardsTheMostRoom() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let free = CGRect(x: Self.city.x - 200, y: Self.city.y - 200, width: 800, height: 800)
        let layout = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, freeArea: free), topIDs: ["paris-top"]
        )
        let flower = try Self.flower("paris", at: Self.city, in: candidates, layout: layout)
        #expect(flower.petals.count == 10)
        Self.expectRules(flower)
        let anchor = try #require(flower.petals.first)
        #expect(anchor.id == "paris-top" && anchor.radius == Self.top, "the top, 88 pt")
        let reach = Self.distance(anchor.point, Self.city)
        #expect(abs(reach - (Self.top + 16 + PlacementSpread.dotDiameter / 2)) < 1e-6, "16 pt off the dot: \(reach)")
        let way = CGVector(dx: anchor.point.x - Self.city.x, dy: anchor.point.y - Self.city.y)
        #expect(abs(Double(way.dx - way.dy)) < 1e-6 && way.dx > 0, "down and right, the most room: \(way)")
    }

    /// An enclave of another country over a petal's spot: that petal finds
    /// another spot, the flower drops none, and no petal stands on it.
    @Test func anEnclaveMovesAPetalAndDropsNone() throws {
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
        let moved = try Self.flower("paris", at: Self.city, in: candidates, layout: around)
        #expect(Set(moved.petals.map(\.id)) == Set(flower.petals.map(\.id)), "no petal dropped")
        Self.expectRules(moved)
        #expect(moved.petals.allSatisfy { Self.distance($0.point, spot) > 8 }, "no petal on the enclave")
    }

    /// Room for fewer petals: fewer; room for under two: no flower, the face
    /// on its point and no dot.
    @Test func fewerPetalsWhenTheRoomIsShortAndNoneUnderTwo() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let tight = CGRect(x: Self.city.x - 90, y: Self.city.y - 90, width: 180, height: 180)
        let some = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: tight))
        let petals = try #require(some.flowers["paris-top"])
        #expect(petals.count >= 2 && petals.count < 10, "\(petals.count) petals")
        for id in petals {
            let at = try #require(Self.point(of: id, in: candidates, layout: some))
            let inside = CGFloat(Self.petal - 1e-6)
            #expect(tight.insetBy(dx: inside, dy: inside).contains(at), "\(id) off the free map")
        }
        let none = CGRect(x: Self.city.x - 40, y: Self.city.y - 40, width: 80, height: 80)
        let shut = Self.layout(candidates, spread: PlacementSpread(allowance: 1, freeArea: none))
        #expect(shut.flowers.isEmpty)
        #expect(shut == Self.layout(candidates, spread: nil), "the face stands on its point")
    }

    /// Zooming in keeps the flower wide open, every petal on its spot, until
    /// it shuts near a city's zoom: then the layout is the pass's. A petal
    /// part way to its own true point stood over its neighbours (the owner's
    /// device 2026-12-13).
    @Test func zoomingInKeepsTheFlowerOpenUntilItShuts() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let open = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let closing = Self.layout(candidates, spread: PlacementSpread(allowance: 0.3))
        #expect(closing.flowers["paris-top"] == open.flowers["paris-top"], "the same petals")
        for id in try #require(open.flowers["paris-top"]) {
            #expect(Self.point(of: id, in: candidates, layout: closing)
                == Self.point(of: id, in: candidates, layout: open), "\(id) on its spot")
        }
        Self.expectRules(try Self.flower("paris", at: Self.city, in: candidates, layout: closing))
        let pass = Self.layout(candidates, spread: nil)
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 0.05)) == pass)
        #expect(Self.layout(candidates, spread: PlacementSpread(allowance: 0)) == pass)
    }

    /// Where nothing collapses, the layout is the pass's exactly.
    @Test func nothingHiddenIsTodaysLayout() {
        let apart = (0..<6).map { Self.candidate("p\($0)", x: Double($0) * 120, y: 0, score: Double($0)) }
        #expect(Self.layout(apart, spread: PlacementSpread(allowance: 1)) == Self.layout(apart, spread: nil))
    }

    // MARK: - A change of selection (#2829, the owner's rule)

    /// Paris's pile and a city far off, with nothing hidden.
    private static func parisAndLyon() -> [PlacementCandidate] {
        Self.pile("paris", at: Self.city, count: 14) + [Self.candidate("lyon", x: 1_100, y: 900, score: 500)]
    }

    /// `layout` as the pass laid it, before the lens pushed anything aside
    /// (`PlacementLayout.undisplaced`).
    private static func unpushed(_ layout: PlacementLayout) -> PlacementLayout {
        let entries = layout.entries.map { entry in
            PlacementEntry(
                id: entry.id, tier: entry.tier, offset: layout.undisplaced[entry.id] ?? entry.offset,
                diameter: entry.diameter
            )
        }
        return PlacementLayout(entries: entries, region: layout.region, considered: layout.considered)
    }

    /// Checks `layout`, after a change of selection to `focus`, against
    /// `resting`, laid with none: the same faces drawn and the same flower
    /// held as laid; every face laid where it rested but the focus, and
    /// drawn there unless the focus pushed it (`PlacementLens`): straight
    /// away from the focus's centre, kept 6 pt from it — or, shrunk to its
    /// last resort, under it.
    private static func expectOnlyTheFocusAndWhatItPushesMove(
        _ layout: PlacementLayout, focus: String?, resting: PlacementLayout, candidates: [PlacementCandidate],
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let laid = try #require(resting.spreadMemory.flowers["paris-top"], sourceLocation: sourceLocation)
        let before = Self.drawn(resting, in: candidates), after = Self.drawn(layout, in: candidates)
        let label = focus ?? "none"
        #expect(Set(after.keys) == Set(before.keys).union(focus.map { [$0] } ?? []),
                "\(label): no face comes or goes", sourceLocation: sourceLocation)
        #expect(layout.spreadMemory.flowers["paris-top"] == laid, "\(label): nothing laid again",
                sourceLocation: sourceLocation)
        if let focus {
            #expect(layout.entries.first { $0.id == focus }?.tier == .topFirst, "\(label) grows",
                    sourceLocation: sourceLocation)
        }
        let grown = focus.flatMap { after[$0] }
        let unpushed = Self.drawn(Self.unpushed(layout), in: candidates)
        for (id, was) in before where id != focus {
            let laidNow = try #require(unpushed[id], sourceLocation: sourceLocation)
            #expect(Self.distance(laidNow.point, was.point) < 1e-6, "\(label): \(id) laid elsewhere",
                    sourceLocation: sourceLocation)
            let now = try #require(after[id], sourceLocation: sourceLocation)
            let still = Self.distance(now.point, was.point) < 1e-6 && abs(now.radius - was.radius) < 1e-6
            guard !still else { continue }
            let pushed = try #require(grown, "\(label): \(id) moved with no focus", sourceLocation: sourceLocation)
            let out = CGVector(dx: was.point.x - pushed.point.x, dy: was.point.y - pushed.point.y)
            let there = CGVector(dx: now.point.x - pushed.point.x, dy: now.point.y - pushed.point.y)
            #expect(Self.straightOut(out, there), "\(label): \(id) moved, not pushed straight away from the focus",
                    sourceLocation: sourceLocation)
            let lastResort = abs(now.radius - 0.6 * was.radius) < 1e-6
            #expect(lastResort || Self.distance(now.point, pushed.point) - now.radius - pushed.radius >= 6 - 1e-6,
                    "\(label): \(id) under the focus", sourceLocation: sourceLocation)
        }
    }

    /// Stepping from face to face — between petals of a flower, to its
    /// anchor, to another place and back — changes no face set and lays no
    /// flower again: only the selected face grows, in place, and the faces it
    /// pushes move, straight away from it; every one takes its laid spot back
    /// once the selection leaves.
    @Test func aChangeOfSelectionMovesOnlyTheFocusAndWhatItPushes() throws {
        let candidates = Self.parisAndLyon()
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        #expect(resting.flowers["paris-top"]?.count == 10)
        var memory = resting.spreadMemory
        var previous: [String: PlacementLayout] = [:]
        for focus in ["paris-3", "paris-7", "paris-top", "lyon", "paris-3", "paris-0", nil] as [String?] {
            let layout = Self.layout(
                candidates, spread: PlacementSpread(allowance: 1, memory: memory), topIDs: focus.map { [$0] } ?? []
            )
            try Self.expectOnlyTheFocusAndWhatItPushesMove(
                layout, focus: focus, resting: resting, candidates: candidates
            )
            Self.expectRules(try Self.flower("paris", at: Self.city, in: candidates, layout: layout))
            if let focus, let earlier = previous[focus] {
                #expect(layout.entries == earlier.entries, "\(focus): the same layout each time")
            }
            if let focus { previous[focus] = layout }
            memory = layout.spreadMemory
        }
        let back = Self.layout(candidates, spread: PlacementSpread(allowance: 1, memory: memory))
        #expect(Self.drawn(back, in: candidates).mapValues(\.point) == Self.drawn(resting, in: candidates)
            .mapValues(\.point), "every face back on its laid spot")
    }

    /// The heard face moving from face to face (#2829): whichever drawn face
    /// is heard stays drawn, and so does every other.
    @Test func everyHeardFaceStaysDrawn() throws {
        let candidates = Self.parisAndLyon()
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let faces = resting.entries.map(\.id)
        var memory = resting.spreadMemory
        for target in faces + faces.reversed() {
            let layout = Self.layout(
                candidates, spread: PlacementSpread(allowance: 1, memory: memory), topIDs: [target]
            )
            #expect(layout.entries.contains { $0.id == target && $0.tier == .topFirst }, "\(target) drawn and grown")
            #expect(Set(layout.entries.map(\.id)) == Set(faces), "\(target): no face comes or goes")
            memory = layout.spreadMemory
        }
    }

    /// The packing order is the flower's, whoever is selected: a flower laid
    /// again (here, a zoom past the hold) with one of its petals focused
    /// lays the same petals on the same spots as with none.
    @Test func thePackingOrderDoesNotDependOnTheFocus() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let spread = PlacementSpread(allowance: 1, memory: resting.spreadMemory)
        let plain = Self.layout(candidates, spread: spread, scale: 0.5)
        let laid = try #require(plain.spreadMemory.flowers["paris-top"])
        #expect(abs(laid.scale - 0.5) < 1e-9, "laid again at the new scale")
        for focus in ["paris-3", "paris-8"] {
            let focused = Self.layout(candidates, spread: spread, topIDs: [focus], scale: 0.5)
            let again = try #require(focused.spreadMemory.flowers["paris-top"])
            #expect(again.petals == laid.petals, "\(focus): the same petals in the same order")
            #expect(again.spots == laid.spots, "\(focus): on the same spots")
            #expect(focused.entries.first { $0.id == focus }?.tier == .topFirst, "\(focus) grows in place")
        }
    }

    /// A focused post of the place that is none of the flower's petals joins
    /// it while focused, on a free spot among the petals as laid; no petal
    /// leaves for it, the flower is not laid again, and once the focus goes
    /// it leaves and every face takes its laid spot back.
    @Test func aGuestJoinsWhileFocusedAndLeavesAfter() throws {
        let candidates = Self.parisAndLyon()
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let laid = try #require(resting.flowers["paris-top"])
        #expect(!laid.contains("paris-11"), "a hidden post, past the ten")
        let focused = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: resting.spreadMemory), topIDs: ["paris-11"]
        )
        #expect(focused.flowers["paris-top"] == laid + ["paris-11"], "it joins, no petal leaves")
        try Self.expectOnlyTheFocusAndWhatItPushesMove(
            focused, focus: "paris-11", resting: resting, candidates: candidates
        )
        let guest = try #require(Self.point(of: "paris-11", in: candidates, layout: focused))
        let radii = laid.compactMap { Self.point(of: $0, in: candidates, layout: resting) }
            .map { Self.distance($0, Self.city) }
        #expect(Self.distance(guest, Self.city) <= (radii.max() ?? 0) + 2 * Self.top + 6,
                "among the petals, not far out: \(guest)")
        let after = Self.layout(candidates, spread: PlacementSpread(allowance: 1, memory: focused.spreadMemory))
        #expect(after.flowers["paris-top"] == laid, "it leaves")
        #expect(Self.drawn(after, in: candidates).mapValues(\.point) == Self.drawn(resting, in: candidates)
            .mapValues(\.point), "every face back on its laid spot")
    }

    /// The anchor laid as the second of the three (72 pt) and drawn a face's
    /// size once it leaves them: it slides in along its ray, nearer the dot,
    /// the rules kept, every other petal where it was laid; back among them,
    /// it grows back on its laid spot. (The focus is laid at a face's size:
    /// the lens grows it, `PlacementLens`.)
    @Test func anAnchorDrawnSmallerSlidesInAndGrowsBack() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
            + [Self.candidate("far", x: 1_400, y: 1_400, score: 10)]
        let tops = ["far", "paris-top"]
        let laid = Self.layout(candidates, spread: PlacementSpread(allowance: 1), topIDs: tops)
        let flower = try #require(laid.spreadMemory.flowers["paris-top"])
        let left = Self.layout(candidates, spread: PlacementSpread(allowance: 1, memory: laid.spreadMemory))
        #expect(left.spreadMemory.flowers["paris-top"] == flower, "not laid again")
        let small = try Self.flower("paris", at: Self.city, in: candidates, layout: left)
        Self.expectRules(small)
        let was = try #require(Self.point(of: "paris-top", in: candidates, layout: laid))
        let now = try #require(Self.point(of: "paris-top", in: candidates, layout: left))
        let out = CGVector(dx: was.x - Self.city.x, dy: was.y - Self.city.y)
        let into = CGVector(dx: now.x - Self.city.x, dy: now.y - Self.city.y)
        #expect(Self.straightOut(into, out) && Self.length(into) < Self.length(out) - 1, "in along its ray")
        for id in flower.petals.dropFirst() {
            let stays = Self.point(of: id, in: candidates, layout: left)
                == Self.point(of: id, in: candidates, layout: laid)
            #expect(stays, "\(id) stays")
        }
        let again = Self.layout(
            candidates, spread: PlacementSpread(allowance: 1, memory: left.spreadMemory), topIDs: tops
        )
        #expect(Self.drawn(again, in: candidates).mapValues(\.point) == Self.drawn(laid, in: candidates)
            .mapValues(\.point), "grown back on its laid spot")
    }

    /// Two flowers side by side, held: whoever is selected — one's anchor,
    /// the other's, a petal of either — the same flowers hold, read in their
    /// anchors' priority order, with the same petals, never laid again.
    @Test func heldFlowersKeepTheirPriorityOrderWhoeverIsSelected() throws {
        let paris = Self.pile("paris", at: Self.city, count: 14)
        let lille = Self.pile("lille", at: CGPoint(x: 400 + 260, y: 400), count: 14, top: 900)
        let candidates = paris + lille
        let resting = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let flowers = resting.flowers
        #expect(flowers["paris-top"] != nil && flowers["lille-top"] != nil, "two flowers: \(flowers)")
        var memory = resting.spreadMemory
        for focus in ["lille-top", "lille-1", "paris-2", "paris-top", "lille-top"] {
            let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1, memory: memory), topIDs: [focus])
            #expect(layout.spreadMemory.flowers == resting.spreadMemory.flowers, "\(focus): nothing laid again")
            for (anchor, petals) in flowers {
                #expect(Set(layout.flowers[anchor] ?? []) == Set(petals), "\(focus): \(anchor) holds its petals")
            }
            #expect(Set(layout.entries.map(\.id)) == Set(resting.entries.map(\.id)), "\(focus): no face comes or goes")
            memory = layout.spreadMemory
        }
    }

    // MARK: - Held through the zoom (#2829)

    /// Through a little zoom the flower keeps its size on the screen: no
    /// re-lay, every petal the same offset from the dot.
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

    /// The held flower comes first: a post that turns up on a petal's spot
    /// makes room for it, never the reverse.
    @Test func theRestOfTheMapMakesRoomForTheHeldFlower() throws {
        let candidates = Self.pile("paris", at: Self.city, count: 14)
        let before = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let spread = PlacementSpread(allowance: 1, memory: before.spreadMemory)
        let held = Self.layout(candidates, spread: spread)
        let petal = try #require(held.entries.last { $0.diameter != nil })
        let spot = try #require(Self.point(of: petal.id, in: candidates, layout: held))
        let late = Self.candidate("late", x: spot.x, y: spot.y, score: 5_000)
        let after = Self.layout(candidates + [late], spread: spread)
        for entry in held.entries {
            #expect(after.entries.contains(entry), "\(entry.id) holds its place")
        }
        if let moved = Self.point(of: "late", in: candidates + [late], layout: after) {
            #expect(Self.distance(moved, spot) > 1, "the late post makes room")
        }
    }

    // MARK: - The limits (#2822)

    /// Two cities side by side: no petal of one stands nearer the other's
    /// posts than its own dot, and no two faces overlap.
    @Test func noPetalStandsNearerAnotherPlace() throws {
        let paris = Self.pile("paris", at: Self.city, count: 14)
        let lille = Self.pile("lille", at: CGPoint(x: 400 + 150, y: 400), count: 14, top: 900)
        let candidates = paris + lille
        let layout = Self.layout(candidates, spread: PlacementSpread(allowance: 1))
        let lillePoints = lille.map { CGPoint(x: $0.anchor.x, y: $0.anchor.y) }
        for entry in layout.entries where entry.id.hasPrefix("paris-") {
            let point = try #require(Self.point(of: entry.id, in: candidates, layout: layout))
            let own = Self.distance(point, Self.city)
            #expect(lillePoints.allSatisfy { Self.distance(point, $0) >= own }, "\(entry.id) stands nearer Lille")
        }
        let placed = Array(Self.drawn(layout, in: candidates))
        for (index, one) in placed.enumerated() {
            for other in placed.dropFirst(index + 1) {
                #expect(Self.distance(one.value.point, other.value.point) + 0.001
                    >= one.value.radius + other.value.radius, "\(one.key) overlaps \(other.key)")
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
        for (id, one) in Self.drawn(layout, in: candidates) {
            #expect(Double(one.point.y) - one.radius >= Double(free.minY) - 0.001, "\(id) under the bar")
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
