import CoreGraphics
import CoreLocation
import Foundation

/// A place's hidden posts spread round its true point at region zoom, as a
/// flower (#2863, `-map-spread-hidden`; #2822 laid them as a honeycomb).
///
/// At region zoom a city is a few points wide: its top face takes them, and
/// nearly every other post of it ends hidden (`PlacementPass`, step 4) while
/// the map around is empty. A face whose group (#2794) hides posts opens
/// into a flower, in FREE room only:
///
/// - **The dot:** a small disc on the place's true point (the anchor face's
///   point), drawn by the faces layer (`MapFlowerShadows`): it says where.
/// - **The petals:** the anchor face and the posts its group hides, in the
///   group's priority order, `maxPetals` at most, the anchor included, on
///   ONE ring round the dot. Each keeps its own size and shape: the anchor
///   its tier's (a top can be large, and a rectangle), the others a face's
///   default size, round or a rounded square (#2785, #2648).
/// - **The ring** (`ring`): the smallest radius that keeps `petalGap`
///   between neighbouring petals and every petal's nearest edge
///   `dotClearance` from the dot's edge. Petals are spaced by the angle their
///   own outlines cover as seen from the dot, not by equal angles; what room
///   is left over is shared evenly between them. It sets each petal's ray;
///   a small petal beside a large one may stand inside it.
/// - **Bigger, farther** (`organic`, the owner's rule 2): each petal stands
///   on its own ray at `distanceRule`'s `r_N + k(N) · R` from the dot, r_N
///   the ring N default petals pack into, k growing with the count N (few
///   petals, a tight flower), R its size (`size(of:)`), so a larger petal
///   stands farther and every branch flares late — but one larger than a
///   default petal no farther than 1.5 R off the dot's edge; every petal
///   but the anchor a little in from it, by a share seeded from its post's
///   id (`inset`), out and in by turns. A petal refused there slides in
///   along its ray to the farthest spot that clears what is in the way
///   (the room caps the length), before the ring turns or a petal is
///   dropped.
/// - **The anchor** faces the most free room (towards the free map's centre
///   on a tie); the others follow it clockwise by priority.
/// - **Never** over another face, nearer another place's posts than its own
///   dot, across the anchor's country's border or on the sea (`land`), or
///   under the chrome (`freeArea`): a petal refused, the flower tries one
///   petal fewer. Under two petals, no flower: the face stands on its point.
/// - **With the zoom** (`bloom`): as `allowance` falls the flower closes —
///   each petal slides from its spot on the ring to its own true point, so
///   its shadow shortens to nothing and the dot fades (both drawn from where
///   the petals stand). At about a city's zoom the layout is the pass's.
/// - **Held** (#2829, `Flower`): a flower is laid once and held, pinned to
///   its dot; a petal that grows pushes the others straight out.
///
/// Pure and deterministic, as the pass is: the ring's angles go through
/// `sin` and `cos` (the same on every run), every search is a bisection with
/// a fixed count, ties break on order.
struct PlacementSpread: Sendable {
    /// How much room the zoom allows, 0…1 (`allowance(zoom:)`). 0 spreads
    /// nothing.
    let allowance: Double
    /// The most petals on one flower, the anchor included (the owner
    /// 2026-12-12: one ring of ten at most, read in a glance).
    var maxPetals = 10
    /// The gap between two neighbouring petals, in points.
    var petalGap = 6.0
    /// The least gap between a petal's nearest edge and the dot's edge, in
    /// points: every shadow shows.
    var dotClearance = 16.0
    /// Rule 2 (the owner 2026-12-12: bigger faces farther from the point,
    /// for a later flare; few faces close in): a petal of size R in a flower
    /// of N stands `r_N + k(N) · R` points from the dot, r_N the ring N
    /// default petals pack into (`organic`).
    var distanceRule = DistanceRule.owners
    /// A petal's size other than the anchor's, in points. Nil: the large
    /// tier's, a face's default size.
    var satelliteDiameter: Double?
    /// What the last shown layout spread (`Memory`): the next pass keeps it.
    var memory = Memory.empty
    /// Where on the screen a petal may stand: the free map, off the bars,
    /// the row and the sheets. Nil: anywhere.
    var freeArea: CGRect?
    /// The land under a face: a test of whether a coordinate stands in the
    /// same country as `anchor`; nil when the anchor is on the sea (it
    /// spreads nothing). Nil: no land test.
    var land: (@Sendable (_ anchor: CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?)?

    /// The dot's diameter, in points (the owner 2026-12-12: 12 pt).
    static let dotDiameter = 12.0

    /// The tier a petal other than the anchor is filed at: a face, counted
    /// in the faces' cap. Its size is its outline's (`PlacementEntry.diameter`).
    static let satelliteTier = PlacementTier.small

    /// The clearance the grid asks of a petal, in points: the ring keeps its
    /// own gaps; this only refuses a touch.
    static let touch = 0.5

    /// What a layout spread: where each petal (but the anchor) stood — its
    /// offset from its own point — and the anchor it stood round, and each
    /// flower as it was laid (`Flower`).
    struct Memory: Sendable, Equatable {
        var offsets: [String: CGVector] = [:]
        /// The anchor each petal stood round.
        var faceOf: [String: String] = [:]
        /// Each flower as it was laid, by its anchor.
        var flowers: [String: Flower] = [:]

        static let empty = Memory()
    }

    /// A flower as it was laid, pinned to its dot (#2829, the owner
    /// 2026-12-11: what stands where is predictable, nothing comes or goes):
    /// the pass lays it out from this, before every other marker, while the
    /// zoom has not moved far.
    struct Flower: Sendable, Equatable {
        /// Its petals: the anchor first, then clockwise.
        var petals: [String]
        /// Each petal's centre from the dot, open (`bloom` 1), in points.
        var spots: [String: CGVector]
        /// Each petal's outline where it was laid, in points: one grown past
        /// it pushes the others straight out.
        var outlines: [String: Outline]
        /// The map's scale where it was laid: screen points per map point.
        var scale: Double
        /// The zoom's allowance where it was laid.
        var allowance: Double
    }

    /// How far the allowance may drop under a held flower's before the pass
    /// lays it again (#2829): about a zoom level between zoom 6 and 10.
    static let frozenAllowanceSlack = 0.25

    /// The map scales, over a held flower's, through which it keeps its size
    /// on the screen (#2829): about half a zoom level either way. Past them
    /// the pass lays it again.
    static let frozenScales = (1 / 1.5)...1.5

    /// Whether a flower laid at `flower.allowance` still holds: the flower
    /// is open, and the zoom has not taken a quarter of the allowance away
    /// since.
    func holds(_ flower: Flower) -> Bool {
        bloom > 0 && maxPetals > 1 && allowance >= flower.allowance - Self.frozenAllowanceSlack
    }

    /// The flower the focus (the top three's first) is in — as its anchor,
    /// or one of its petals — when the last layout laid one that holds.
    func frozen(topIDs: [String]) -> (face: String, flower: Flower)? {
        guard let focus = topIDs.first else { return nil }
        if let flower = memory.flowers[focus] { return holds(flower) ? (focus, flower) : nil }
        guard let face = memory.faceOf[focus], let flower = memory.flowers[face], flower.petals.contains(focus),
              holds(flower) else { return nil }
        return (face, flower)
    }

    /// The top three's posts that stood as petals in the last layout
    /// (`memory`): the pass leaves them to the spread, which keeps them where
    /// they stood — the focused one (the first) at its top size, the others
    /// at a petal's. None when the flowers are closed.
    func held(topIDs: [String]) -> [String] {
        guard bloom > 0, maxPetals > 1 else { return [] }
        return topIDs.prefix(PlacementTier.tops.count).filter { memory.offsets[$0] != nil }
    }

    /// The anchor a focused petal stood round: it leaves the three while
    /// the focus is on its petal, and shrinks to its own size in place (the
    /// owner 2026-12-10: "l'ancien ne rétrécit pas").
    func demoted(topIDs: [String]) -> String? {
        guard let focus = topIDs.first, held(topIDs: topIDs).contains(focus) else { return nil }
        return memory.faceOf[focus]
    }

    /// The zoom at and under which the spread has all its room: a region.
    static let fullZoom = 6.0
    /// The zoom at and past which it has none: about a city, where its posts
    /// no longer collapse under one face.
    static let noneZoom = 10.0

    /// The allowance at `zoom`: 1 at a region, 0 at a city, linear between.
    static func allowance(zoom: Double, full: Double = fullZoom, none: Double = noneZoom) -> Double {
        guard zoom.isFinite, none > full else { return 0 }
        return min(max((none - zoom) / (none - full), 0), 1)
    }

    // MARK: - The bloom

    /// The allowance at and above which a flower is wide open (zoom 8).
    static let openAllowance = 0.5
    /// The allowance at and under which it is shut: no flower (zoom 9.6).
    static let shutAllowance = 0.1

    /// How open a flower is at `allowance`, 0…1: each petal stands that far
    /// along its way from its own true point to its spot on the ring.
    static func bloom(allowance: Double) -> Double {
        guard allowance.isFinite else { return 0 }
        return min(max((allowance - shutAllowance) / (openAllowance - shutAllowance), 0), 1)
    }

    /// This pass's bloom.
    var bloom: Double { Self.bloom(allowance: allowance) }

    /// Where a petal stands at `bloom`: on the line from its own true point
    /// (`own`) to its spot on the ring.
    static func bloomed(own: CGPoint, spot: CGPoint, bloom: Double) -> CGPoint {
        CGPoint(x: own.x + (spot.x - own.x) * CGFloat(bloom), y: own.y + (spot.y - own.y) * CGFloat(bloom))
    }

    // MARK: - The outline

    /// A petal's outline: a rounded rectangle (a circle is one whose corner
    /// is its half side), axis-aligned on the screen.
    struct Outline: Sendable, Equatable {
        let halfWidth: Double
        let halfHeight: Double
        let corner: Double

        /// A circle of `radius`.
        static func circle(_ radius: Double) -> Outline {
            Outline(halfWidth: radius, halfHeight: radius, corner: radius)
        }

        /// How far a disc of `radius` at `offset` from the outline's centre
        /// stands clear of it: negative, an overlap.
        func clearance(of offset: CGVector, radius: Double) -> Double {
            PlacementShape.roundedBoxDistance(
                dx: offset.dx, dy: offset.dy, halfWidth: halfWidth, halfHeight: halfHeight, corner: corner
            ) - radius
        }

        /// Whether it reaches past `other` on either axis: it grew.
        func exceeds(_ other: Outline) -> Bool {
            halfWidth > other.halfWidth + 1e-9 || halfHeight > other.halfHeight + 1e-9
        }
    }

    /// The gap between `one` at `at` and `other` at `there`, in points:
    /// negative, an overlap. Exact: the distance to the two outlines'
    /// Minkowski sum, halves and corners added.
    static func gap(_ one: Outline, at: CGVector, _ other: Outline, at there: CGVector) -> Double {
        PlacementShape.roundedBoxDistance(
            dx: there.dx - at.dx, dy: there.dy - at.dy, halfWidth: one.halfWidth + other.halfWidth,
            halfHeight: one.halfHeight + other.halfHeight, corner: one.corner + other.corner
        )
    }

    /// The gap between `outline` at `offset` from the dot and the dot's edge.
    static func dotGap(_ outline: Outline, at offset: CGVector, dot: Double = dotDiameter / 2) -> Double {
        outline.clearance(of: CGVector(dx: -offset.dx, dy: -offset.dy), radius: dot)
    }

    // MARK: - The ring

    /// A flower's ring: its radius, and each petal's angle, clockwise from
    /// straight up, in radians.
    struct Ring: Sendable, Equatable {
        let radius: Double
        let angles: [Double]

        /// Each petal's centre from the dot.
        var spots: [CGVector] { angles.map { PlacementSpread.spot(angle: $0, radius: radius) } }
    }

    /// The point `radius` from the dot at `angle`, clockwise from straight
    /// up (the screen's y going down).
    static func spot(angle: Double, radius: Double) -> CGVector {
        CGVector(dx: radius * sin(angle), dy: -radius * cos(angle))
    }

    /// The ring for `petals` (the anchor first, then clockwise), the anchor
    /// at `start`: the smallest radius at which every two neighbours keep
    /// `gap` and every petal keeps `clearance` from the dot's edge (`dot`
    /// its radius). Neighbours are packed by their own outlines; the angle
    /// left over is shared evenly between the gaps. Nil: under two petals.
    static func ring(
        _ petals: [Outline], start: Double, gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> Ring? {
        guard petals.count >= 2 else { return nil }
        func fits(_ radius: Double) -> [Double]? {
            guard let angles = packed(petals, start: start, radius: radius, gap: gap) else { return nil }
            let spots = angles.map { spot(angle: $0, radius: radius) }
            return keeps(spots, petals: petals, gap: gap, clearance: clearance, dot: dot) ? angles : nil
        }
        var high = petals.map { max($0.halfWidth, $0.halfHeight) }.reduce(0, +) + dot + clearance + gap
        var doublings = 0
        while fits(high) == nil {
            high *= 2
            doublings += 1
            if doublings > 24 { return nil }
        }
        var low = 0.0
        for _ in 0..<48 {
            let middle = (low + high) / 2
            if fits(middle) != nil { high = middle } else { low = middle }
        }
        guard let angles = fits(high) else { return nil }
        return Ring(radius: high, angles: angles)
    }

    /// The same petals on `ring`'s radius packed into one arc, the angle left
    /// over all in the gap that closes it, the arc's middle at `heading`:
    /// a flower against a coast, a border or the chrome. Nil: they do not
    /// keep the rules there.
    static func arc(
        _ ring: Ring, petals: [Outline], heading: Double, gap: Double, clearance: Double,
        dot: Double = dotDiameter / 2
    ) -> Ring? {
        guard let angles = packed(petals, start: 0, radius: ring.radius, gap: gap, shared: false),
              let last = angles.last else { return nil }
        let turn = heading - last / 2
        let arc = Ring(radius: ring.radius, angles: angles.map { $0 + turn })
        return keeps(arc.spots, petals: petals, gap: gap, clearance: clearance, dot: dot) ? arc : nil
    }

    /// The petals' angles on a ring of `radius`: each the smallest step past
    /// the last that keeps `gap` from it, then the angle left over shared
    /// evenly between the gaps (`shared`; else none). Nil: they do not close
    /// round the dot.
    private static func packed(
        _ petals: [Outline], start: Double, radius: Double, gap: Double, shared: Bool = true
    ) -> [Double]? {
        var steps: [Double] = []
        var angle = start
        for index in petals.indices {
            let next = (index + 1) % petals.count
            // The last petal's step closes on the anchor, which stands at
            // `start`.
            guard let step = step(from: petals[index], at: angle, to: petals[next], radius: radius, gap: gap)
            else { return nil }
            steps.append(step)
            angle += step
        }
        let total = steps.reduce(0, +)
        let turn = 2 * Double.pi
        guard total <= turn + 1e-9 else { return nil }
        let share = shared ? (turn - total) / Double(petals.count) : 0
        var angles: [Double] = [start]
        for index in 0..<(petals.count - 1) { angles.append(angles[index] + steps[index] + share) }
        return angles
    }

    /// The smallest angle past `angle` at which `next` keeps `gap` from
    /// `one`, both on a ring of `radius`: bisection, at most half a turn.
    /// Nil: not even opposite.
    private static func step(
        from one: Outline, at angle: Double, to next: Outline, radius: Double, gap: Double
    ) -> Double? {
        let here = spot(angle: angle, radius: radius)
        func clear(_ step: Double) -> Bool {
            Self.gap(one, at: here, next, at: spot(angle: angle + step, radius: radius)) >= gap
        }
        guard clear(Double.pi) else { return nil }
        var low = 0.0
        var high = Double.pi
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if clear(middle) { high = middle } else { low = middle }
        }
        return high
    }

    // MARK: - Holding

    /// A held flower's spots once its petals took their sizes now (#2829):
    /// a petal grown past its laid outline steps straight out from the dot
    /// to keep `clearance`, and every other petal steps straight out, just
    /// enough to keep `gap` from each grown one. Nothing else moves. Pure.
    static func grown(
        _ spots: [String: CGVector], petals: [String], now: [String: Outline], laid: [String: Outline],
        gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> [String: CGVector] {
        let grown = petals.filter { id in
            guard let current = now[id], let was = laid[id] else { return false }
            return current.exceeds(was)
        }
        guard !grown.isEmpty else { return spots }
        var result = spots
        for id in grown {
            guard let spot = result[id], let outline = now[id] else { continue }
            result[id] = outward(spot) { dotGap(outline, at: $0, dot: dot) >= clearance }
        }
        for id in petals where !grown.contains(id) {
            guard let spot = result[id], let outline = now[id] else { continue }
            result[id] = outward(spot) { candidate in
                grown.allSatisfy { other in
                    guard let there = result[other], let big = now[other] else { return true }
                    return Self.gap(outline, at: candidate, big, at: there) >= gap
                }
            }
        }
        return result
    }

    /// `spot` scaled away from the dot just enough for `clear` to hold (at
    /// most eight times as far): bisection on the factor.
    private static func outward(_ spot: CGVector, until clear: (CGVector) -> Bool) -> CGVector {
        guard !clear(spot), spot.dx * spot.dx + spot.dy * spot.dy > 1e-12 else { return spot }
        func scaled(_ factor: Double) -> CGVector {
            CGVector(dx: Double(spot.dx) * factor, dy: Double(spot.dy) * factor)
        }
        var low = 1.0
        var high = 8.0
        guard clear(scaled(high)) else { return scaled(high) }
        for _ in 0..<40 {
            let middle = (low + high) / 2
            if clear(scaled(middle)) { high = middle } else { low = middle }
        }
        return scaled(high)
    }

    // MARK: - The anchor's angle

    /// The directions the anchor may face, clockwise from straight up.
    static let headings = 16

    /// The heading among `room` (each heading's free room, in points, from
    /// straight up, clockwise) with the most room; on a tie (within a point),
    /// the one nearest `towards` (a direction, nil: none), then the first.
    static func heading(room: [Double], towards: CGVector?) -> Double {
        headings(room: room, towards: towards).first ?? 0
    }

    /// Every heading, the one the anchor prefers first (`heading`): the most
    /// room, then the nearest `towards`, then clockwise from straight up.
    static func headings(room: [Double], towards: CGVector?) -> [Double] {
        let step = 2 * Double.pi / Double(max(room.count, 1))
        let ranked = room.indices.map { index -> (index: Int, room: Double, lean: Double) in
            let direction = spot(angle: Double(index) * step, radius: 1)
            let lean: Double = towards.map { Double(-(direction.dx * $0.dx + direction.dy * $0.dy)) } ?? 0
            // Within a point, the same room.
            return (index, room[index].rounded(.down), lean)
        }.sorted { lhs, rhs in
            if lhs.room != rhs.room { return lhs.room > rhs.room }
            if abs(lhs.lean - rhs.lean) > 1e-9 { return lhs.lean < rhs.lean }
            return lhs.index < rhs.index
        }
        return ranked.map { Double($0.index) * step }
    }

    /// `ring` turned by `turn`, when its petals still keep `gap` between
    /// them and `clearance` from the dot (a rectangle turned round the dot
    /// meets its neighbours differently). Nil: they do not.
    static func turned(
        _ ring: Ring, by turn: Double, petals: [Outline], gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> Ring? {
        let turned = Ring(radius: ring.radius, angles: ring.angles.map { $0 + turn })
        return keeps(turned.spots, petals: petals, gap: gap, clearance: clearance, dot: dot) ? turned : nil
    }

    /// Whether `petals` at `spots` round the dot keep `gap` between every
    /// two and `clearance` from the dot's edge.
    static func keeps(
        _ spots: [CGVector], petals: [Outline], gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> Bool {
        for index in petals.indices {
            guard dotGap(petals[index], at: spots[index], dot: dot) >= clearance - 1e-6 else { return false }
            for other in petals.indices where other > index {
                guard Self.gap(petals[index], at: spots[index], petals[other], at: spots[other]) >= gap - 1e-6
                else { return false }
            }
        }
        return true
    }

    /// The camera's local projection at an anchor, inverted: screen offsets
    /// from the anchor's point back to map offsets — so a spot's land can be
    /// read. Nil when the projection is flat there (or not visible).
    struct LocalInverse: Sendable {
        let a: Double, b: Double, c: Double, d: Double

        /// From the screen points one map step east and south of the anchor
        /// project to.
        init?(at anchor: CGPoint, east: CGPoint, south: CGPoint, step: Double) {
            // The Jacobian, screen per map point, column by column.
            let jxx = (east.x - anchor.x) / step, jyx = (east.y - anchor.y) / step
            let jxy = (south.x - anchor.x) / step, jyy = (south.y - anchor.y) / step
            let determinant = jxx * jyy - jxy * jyx
            guard determinant.isFinite, abs(determinant) > 1e-12 else { return nil }
            a = jyy / determinant
            b = -jxy / determinant
            c = -jyx / determinant
            d = jxx / determinant
        }

        /// The map offset a screen offset stands for.
        func mapOffset(dx: Double, dy: Double) -> (dx: Double, dy: Double) {
            (a * dx + b * dy, c * dx + d * dy)
        }
    }

    /// The map step the local projection is measured over: about 150 m, well
    /// inside any face at a region's zoom.
    static let inverseStep = 1_024.0
}

/// The considered posts by who they belong to, bucketed on the screen
/// (#2822): whether a spot stands nearer another place's posts than its own
/// face's point, without testing every post.
struct PlacementSpreadNeighbours {
    private let cell: Double
    private var buckets: [Int64: [(point: CGPoint, owner: String)]] = [:]

    init(cell: Double = 64) {
        self.cell = max(cell, 1)
    }

    private func key(_ x: Int, _ y: Int) -> Int64 {
        (Int64(x) << 32) ^ Int64(UInt32(bitPattern: Int32(truncatingIfNeeded: y)))
    }

    /// Adds `point`, a post of the face `owner` (a face owns itself).
    mutating func insert(_ point: CGPoint, owner: String) {
        guard point.x.isFinite, point.y.isFinite else { return }
        let column = Int((point.x / cell).rounded(.down)), row = Int((point.y / cell).rounded(.down))
        buckets[key(column, row), default: []].append((point, owner))
    }

    /// Whether a post that is not `owner`'s stands nearer `spot` than
    /// `distance`.
    func hasOther(nearerThan distance: Double, to spot: CGPoint, owner: String) -> Bool {
        guard distance > 0 else { return false }
        let low = (x: Int(((spot.x - distance) / cell).rounded(.down)), y: Int(((spot.y - distance) / cell).rounded(.down)))
        let high = (x: Int(((spot.x + distance) / cell).rounded(.down)), y: Int(((spot.y + distance) / cell).rounded(.down)))
        let limit = distance * distance
        for column in low.x...high.x {
            for row in low.y...high.y {
                for neighbour in buckets[key(column, row)] ?? [] where neighbour.owner != owner {
                    let dx = neighbour.point.x - spot.x, dy = neighbour.point.y - spot.y
                    if dx * dx + dy * dy < limit { return true }
                }
            }
        }
        return false
    }
}
