import CoreGraphics
import CoreLocation
import Foundation

/// A place's hidden posts spread round its true point at region zoom, as a
/// flower (#2863; #2822 laid them as a honeycomb).
///
/// At region zoom a city is a few points wide: its top face takes them, and
/// nearly every other post of it ends hidden (`PlacementPass`, step 4) while
/// the map around is empty. A face whose group (#2794) hides posts opens
/// into a flower, in FREE room only:
///
/// - **The dot:** a small disc on the place's true point (the anchor face's
///   point), drawn by the faces layer (`MapFlowerShadows`): it says where.
/// - **The petals:** the anchor face and the posts its group hides, in the
///   group's priority order, `maxPetals` at most, the anchor included,
///   packed round the dot. Each keeps its own size and shape: the anchor
///   its tier's (a top can be large, and a rectangle), the others a face's
///   default size, round or a rounded square (#2785, #2648).
/// - **The packing** (`pack`, the owner's device 2026-12-12: the least
///   room that stays readable): the anchor first, then the others by
///   priority, whoever is selected, every petal but the anchor at a face's
///   default size, each on the free spot nearest the dot that keeps
///   `petalGap` from every petal before it (by their real outlines) and its
///   nearest edge `dotClearance` from the dot's edge; among spots about as
///   near, the snuggest against the petals placed, then the nearest the
///   first petal's heading. The first ones close a ring round the dot, the
///   next nest into its gaps: a second ring forms on its own. A petal
///   refused there (another face, the chrome, the border, the sea, nearer
///   another place) takes the next nearest spot, a few rows out at most
///   (`farthestRows`).
/// - **The first petal** (the anchor) faces the most free room (towards the
///   free map's centre on a tie); a flower of a few stands as one arc that
///   way.
/// - **Never** over another face, nearer another place's posts than its own
///   dot, across the anchor's country's border or on the sea (`land`), or
///   under the chrome (`freeArea`): a petal with no spot, the flower tries
///   another heading, then one petal fewer. Under two petals, no flower: the
///   face stands on its point.
/// - **With the zoom** (`isOpen`): a flower shows wide open, every petal on
///   its spot, from a region to near a city's zoom (zoom 9.6), and none
///   past it: the layout is the pass's, and the faces' springs carry each
///   petal home, its shadow shortening to nothing and the dot fading (both
///   drawn from where the petals stand). Never half closed: a petal on its
///   way to its true point stood over its neighbours and the next flower's
///   (the owner's device 2026-12-13).
/// - **Room** (the owner 2026-12-13): no petal ever overlaps another face —
///   a held flower takes its room in the pass's grid before any other
///   marker, and an anchor that grows into the second or third of the three
///   pushes only its own flower's petals, as far as the room lets them; past
///   that it grows no larger.
/// - **The focus** (the owner's device 2026-12-13, "la loupe qui pousse"):
///   the pass lays it at its laid size; the lens (`PlacementLens`) then
///   grows it to its full size and pushes every face in its way aside —
///   petals, other flowers', single faces — for as long as it is focused.
/// - **Held** (#2829, `Flower`): a flower is laid once and held, pinned to
///   its dot. A change of selection never lays one again, nor drops a
///   petal: the lens moves the focus's neighbours aside, and they come
///   back when the selection leaves. A focused post of the place that is
///   none of its petals joins it while it is focused, on the nearest free
///   spot (`added`). Only the zoom, or a pan that takes the dot off the
///   screen, lays a flower again.
///
/// Pure and deterministic, as the pass is: the rays go through `sin` and
/// `cos` (the same on every run), every search has a fixed count, ties break
/// on order.
struct PlacementSpread: Sendable {
    /// How much room the zoom allows, 0…1 (`allowance(zoom:)`). 0 spreads
    /// nothing.
    let allowance: Double
    /// The most petals on one flower, the anchor included (the owner
    /// 2026-12-12: ten at most, read in a glance).
    var maxPetals = 10
    /// The least gap between two petals, in points.
    var petalGap = 6.0
    /// The least gap between a petal's nearest edge and the dot's edge, in
    /// points: every shadow shows.
    var dotClearance = 16.0
    /// What the last shown layout spread (`Memory`): the next pass keeps it.
    var memory = Memory.empty
    /// Where on the screen a petal may stand: the free map, off the bars,
    /// the row and the sheets. Nil: anywhere.
    var freeArea: CGRect?
    /// The land under a face: a test of whether a coordinate stands in the
    /// same country as `anchor`; nil when the anchor is on the sea (it
    /// spreads nothing). Nil: no land test.
    var land: (@Sendable (_ anchor: CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?)?

    /// How far from the dot a post may truly be and still be a petal, in
    /// points: past a city's width wherever flowers show. A hidden post is
    /// given to the nearest face however far (`hiddenGroups`), so a city
    /// whose own faces find no room (under the top bar) filled the next
    /// city's flower with its posts (#3142).
    var placeReach = 120.0

    /// The dot's diameter, in points (the owner 2026-12-12: 12 pt).
    static let dotDiameter = 12.0

    /// The tier a petal other than the anchor is filed at: a face, counted
    /// in the faces' cap. Its size is its outline's (`PlacementEntry.diameter`).
    static let petalTier = PlacementTier.small

    /// The clearance the grid asks of a petal, in points: the packing keeps
    /// its own gaps; this only refuses a touch.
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
        /// Its petals: the anchor first, then the others by priority.
        var petals: [String]
        /// Each petal's centre from the dot, in points.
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
        isOpen && maxPetals > 1 && allowance >= flower.allowance - Self.frozenAllowanceSlack
    }

    /// The top three's posts that stood as petals in the last layout
    /// (`memory`): the pass leaves them to the spread, which keeps them where
    /// they stood — the focused one (the first) at its top size, the others
    /// at a petal's. None when the flowers are closed.
    func held(topIDs: [String]) -> [String] {
        guard isOpen, maxPetals > 1 else { return [] }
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

    // MARK: - Open or shut

    /// The allowance at and under which the flowers are shut: none shows
    /// (zoom 9.6).
    static let shutAllowance = 0.1

    /// Whether flowers show at `allowance`: wide open above `shutAllowance`,
    /// none at or under it. Never half closed (the owner's device
    /// 2026-12-13: a petal sliding to its true point stood over the others).
    static func isOpen(allowance: Double) -> Bool {
        allowance.isFinite && allowance > shutAllowance
    }

    /// Whether this pass's flowers show.
    var isOpen: Bool { Self.isOpen(allowance: allowance) }

    // MARK: - The outline

    /// A petal's outline: a rounded rectangle (a circle is one whose corner
    /// is its half side), axis-aligned on the screen.
    struct Outline: Sendable, Equatable {
        let halfWidth: Double
        let halfHeight: Double
        let corner: Double
        /// Its round badge, hanging below it (#3046): its footprint counts
        /// it. Nil: none.
        var skirt: PlacementCollisionGrid.Skirt?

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

    /// The point `radius` from the dot at `angle`, clockwise from straight
    /// up (the screen's y going down).
    static func spot(angle: Double, radius: Double) -> CGVector {
        CGVector(dx: radius * sin(angle), dy: -radius * cos(angle))
    }

    // MARK: - Holding

    /// A held flower's spots once its petals took their sizes now (#2829):
    /// a petal grown past its laid outline steps straight out from the dot
    /// to keep `clearance`; then every other petal, the nearest the dot
    /// first, steps straight out just enough to keep `gap` from each grown
    /// one and each it comes after — in a packed flower, a pushed inner
    /// petal pushes the outer one behind it. One clear of them all stays.
    /// Pure.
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
        func distance(_ id: String) -> Double {
            result[id].map { Double($0.dx * $0.dx + $0.dy * $0.dy) } ?? .infinity
        }
        // Nearest the dot first; on a tie, in the flower's order.
        let rest = petals.enumerated().filter { !grown.contains($0.element) }.sorted { lhs, rhs in
            let near = distance(lhs.element), far = distance(rhs.element)
            return near != far ? near < far : lhs.offset < rhs.offset
        }.map(\.element)
        var settled = grown
        for id in rest {
            guard let spot = result[id], let outline = now[id] else { continue }
            result[id] = outward(spot) { candidate in
                settled.allSatisfy { other in
                    guard let there = result[other], let size = now[other] else { return true }
                    return Self.gap(outline, at: candidate, size, at: there) >= gap
                }
            }
            settled.append(id)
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

    // MARK: - The heading

    /// The directions the first petal may face, clockwise from straight up.
    static let headings = 16

    /// The heading among `room` (each heading's free room, in points, from
    /// straight up, clockwise) with the most room; on a tie (within a point),
    /// the one nearest `towards` (a direction, nil: none), then the first.
    static func heading(room: [Double], towards: CGVector?) -> Double {
        headings(room: room, towards: towards).first ?? 0
    }

    /// Every heading, the one the first petal prefers first (`heading`): the most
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
