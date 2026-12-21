import Foundation

/// The circles a pass has placed, bucketed in a uniform screen grid so a
/// candidate checks only its neighbours.
///
/// A circle is filed in every cell its bounding box covers, and a query reads
/// every cell the candidate's box (grown by its clearance) covers, so any two
/// circles closer than their clearance share a cell. The test itself is exact
/// (squared distances), which makes the cell size a speed knob only: it never
/// changes what fits. Cell indices are clamped into the grid, consistently
/// for filing and reading, so a circle outside the bounds is still found.
///
/// A footprint may also be a rounded square (#2648, a media face on
/// the packed faces), filed by the same bounding box: two of them, or one
/// and a circle, collide by the exact distance to their Minkowski sum
/// (`PlacementShape.roundedBoxDistance`, halves and corners added) — a square
/// is a square, never its circumscribed circle.
struct PlacementCollisionGrid {
    /// A face's round badge, hanging below it (#3046, `MapFaceMark`): a disc
    /// `dy` points under the footprint's centre, of `radius`. A footprint
    /// with one collides as the union of the two.
    struct Skirt: Equatable {
        let dy: Double
        let radius: Double
    }

    /// A placed circle, or rounded square, in screen points: a circle when
    /// its corner is its radius.
    struct Circle {
        let x: Double
        let y: Double
        /// Half its side — its square's on a rectangle (#2785).
        let radius: Double
        let corner: Double
        /// Half its width and half its height: its radius, but on one of the
        /// top three at its media's shape (#2785).
        let halfWidth: Double
        let halfHeight: Double
        /// Its badge, if it wears one (#3046).
        let skirt: Skirt?

        init(
            x: Double, y: Double, radius: Double, corner: Double? = nil, halfWidth: Double? = nil,
            halfHeight: Double? = nil, skirt: Skirt? = nil
        ) {
            self.x = x
            self.y = y
            self.radius = radius
            self.corner = corner ?? radius
            self.halfWidth = halfWidth ?? radius
            self.halfHeight = halfHeight ?? radius
            self.skirt = skirt
        }

        var isCircle: Bool { corner == radius && halfWidth == radius && halfHeight == radius }

        /// How far its box reaches from its centre, either way.
        var reach: Double { max(halfWidth, halfHeight) }

        /// How far it reaches below its centre: its box, or its badge.
        var reachBelow: Double { max(halfHeight, skirt.map { $0.dy + $0.radius } ?? 0) }
    }

    /// One circle filed in one cell, chained to the cell's previous filing.
    private struct Filing {
        let circle: Int32
        let next: Int32
    }

    private let originX: Double
    private let originY: Double
    private let cell: Double
    private let columns: Int
    private let rows: Int
    /// The last filing of each cell, -1 when empty.
    private var heads: [Int32]
    private var filings: [Filing] = []
    private var circles: [Circle] = []
    /// Circles taken back (#2863: a flower's anchor leaves its spot to its
    /// dot): filed still, never a blocker.
    private var retired: Set<Int32> = []
    /// How many exact circle tests the queries made: the pass's work, which
    /// the cost tests bound instead of a wall clock (#2627).
    private let tally = Tally()

    /// A counter the read-only queries can bump.
    private final class Tally {
        var circleTests = 0
    }

    /// The most cells a grid allocates: past it, the cell grows (a pass over
    /// an absurdly wide region stays cheap in memory).
    static let maxCells = 1 << 18
    /// Twice the overlap, in points, read as a touch: 1e-6 pt.
    private static let slack = 2e-6

    /// A grid over `minX...maxX` × `minY...maxY` (screen points).
    init(minX: Double, minY: Double, maxX: Double, maxY: Double, cell: Double) {
        let width = max(maxX - minX, 1)
        let height = max(maxY - minY, 1)
        var side = max(cell, 1)
        while (width / side + 1) * (height / side + 1) > Double(Self.maxCells) { side *= 2 }
        originX = minX
        originY = minY
        self.cell = side
        columns = Int(width / side) + 1
        rows = Int(height / side) + 1
        heads = [Int32](repeating: -1, count: columns * rows)
    }

    /// How many circles are placed.
    var count: Int { circles.count }

    /// How many exact circle tests every query so far has made.
    var circleTests: Int { tally.circleTests }

    /// Whether a circle of `radius` at (`x`, `y`) keeps at least `clearance`
    /// from every placed circle. A clearance of 0 accepts a touch.
    ///
    /// `radius + clearance` may be below zero: the question is then whether
    /// the point lies deep enough inside a placed circle, which is how a pass
    /// rules out a whole tier in one query (`PlacementPass`).
    ///
    /// `corner` makes the candidate a rounded square (#2648); nil, a circle.
    /// `halves`, a rounded rectangle (#2785: half its width and height, with
    /// a corner). `crossGap`: more clearance between a circle and a square
    /// (#2925, `PlacementConfig.bubbleGap`); 0, none.
    /// `skirt`: the candidate's badge (#3046), which counts too.
    func isFree(
        x: Double, y: Double, radius: Double, corner: Double? = nil,
        halves: (width: Double, height: Double)? = nil, clearance: Double, crossGap: Double = 0,
        skirt: Skirt? = nil
    ) -> Bool {
        blocker(
            x: x, y: y, radius: radius, corner: corner, halves: halves, clearance: clearance, crossGap: crossGap,
            skirt: skirt
        ) == nil
    }

    /// The first placed circle (in a fixed order: by cell, then latest filed)
    /// closer to a circle of `radius` at (`x`, `y`) than `clearance`; nil when
    /// it is free.
    func blocker(
        x: Double, y: Double, radius: Double, corner: Double? = nil,
        halves: (width: Double, height: Double)? = nil, clearance: Double, crossGap: Double = 0,
        skirt: Skirt? = nil
    ) -> Circle? {
        let reach = radius + clearance
        let isCircle = corner == nil && halves == nil
        let own = max(halves.map { max($0.width, $0.height) } ?? radius, radius, skirt.map { $0.dy + $0.radius } ?? 0)
        let span = max(own + clearance + crossGap, 0)
        let halfWidth = halves?.width ?? radius
        let halfHeight = halves?.height ?? radius
        let firstColumn = clampedCell((x - span - originX) / cell, limit: columns)
        let lastColumn = clampedCell((x + span - originX) / cell, limit: columns)
        var row = clampedCell((y - span - originY) / cell, limit: rows)
        let lastRow = clampedCell((y + span - originY) / cell, limit: rows)
        // ⚠️ WHILE LOOPS, NOT RANGES: the tests and the Debug app run this at
        // -Onone, where a range's iterator is an unspecialised call per step.
        while row <= lastRow {
            var column = firstColumn
            while column <= lastColumn {
                var filing = heads[row * columns + column]
                while filing >= 0 {
                    let entry = filings[Int(filing)]
                    if !retired.isEmpty, retired.contains(entry.circle) {
                        filing = entry.next
                        continue
                    }
                    let circle = circles[Int(entry.circle)]
                    tally.circleTests += 1
                    // A circle and a square keep the cross gap more (#2925).
                    let cross = circle.isCircle == isCircle ? 0 : crossGap
                    let hit = isCircle && circle.isCircle
                        ? overlaps(circle, x: x, y: y, reach: reach)
                        : overlaps(
                            circle, x: x, y: y, halfWidth: halfWidth, halfHeight: halfHeight,
                            corner: corner ?? radius, clearance: clearance + cross
                        )
                    if hit || touchesSkirts(
                        circle, x: x, y: y, halfWidth: halfWidth, halfHeight: halfHeight, corner: corner ?? radius,
                        skirt: skirt, clearance: clearance
                    ) { return circle }
                    filing = entry.next
                }
                column += 1
            }
            row += 1
        }
        return nil
    }

    private func overlaps(_ circle: Circle, x: Double, y: Double, reach: Double) -> Bool {
        let least = circle.radius + reach
        guard least > 0 else { return false }
        let deltaX = circle.x - x
        let deltaY = circle.y - y
        // A millionth of a point of slack, so a touch still fits after the
        // rounding a projection adds (a pan moves every anchor by an inexact
        // amount).
        return deltaX * deltaX + deltaY * deltaY < least * least - least * Self.slack
    }

    /// A square against anything (#2648): the distance from the candidate's
    /// centre to the two footprints' Minkowski sum against the clearance,
    /// with the same millionth of slack. A circle of negative radius (a pass
    /// ruling out a tier) adds a negative corner, which the distance carries.
    private func overlaps(
        _ placed: Circle, x: Double, y: Double, halfWidth: Double, halfHeight: Double, corner: Double,
        clearance: Double
    ) -> Bool {
        PlacementShape.roundedBoxDistance(
            dx: x - placed.x, dy: y - placed.y, halfWidth: placed.halfWidth + halfWidth,
            halfHeight: placed.halfHeight + halfHeight, corner: placed.corner + corner
        ) < clearance - Self.slack / 2
    }

    /// Whether a badge — the placed one's, or the candidate's `skirt` —
    /// comes closer than `clearance` to the other footprint or its badge
    /// (#3046). No badge on either: false.
    private func touchesSkirts(
        _ placed: Circle, x: Double, y: Double, halfWidth: Double, halfHeight: Double, corner: Double,
        skirt: Skirt?, clearance: Double
    ) -> Bool {
        guard placed.skirt != nil || skirt != nil else { return false }
        func disc(_ cx: Double, _ cy: Double, _ r: Double, against bx: Double, _ by: Double, halfWidth: Double,
                  halfHeight: Double, corner: Double) -> Bool {
            PlacementShape.roundedBoxDistance(
                dx: cx - bx, dy: cy - by, halfWidth: halfWidth + r, halfHeight: halfHeight + r, corner: corner + r
            ) < clearance - Self.slack / 2
        }
        if let mine = skirt {
            if disc(x, y + mine.dy, mine.radius, against: placed.x, placed.y, halfWidth: placed.halfWidth,
                    halfHeight: placed.halfHeight, corner: placed.corner) { return true }
            if let theirs = placed.skirt {
                let dx = x - placed.x, dy = (y + mine.dy) - (placed.y + theirs.dy)
                let least = mine.radius + theirs.radius + clearance
                if least > 0, dx * dx + dy * dy < least * least - least * Self.slack { return true }
            }
        }
        if let theirs = placed.skirt {
            return disc(placed.x, placed.y + theirs.dy, theirs.radius, against: x, y, halfWidth: halfWidth,
                        halfHeight: halfHeight, corner: corner)
        }
        return false
    }

    /// Places a circle of `radius` at (`x`, `y`) — or a rounded square with
    /// `corner` (#2648), or a rounded rectangle with `halves` (#2785), with
    /// its badge `skirt` (#3046). Returns its index, for `retire`.
    @discardableResult
    mutating func insert(
        x: Double, y: Double, radius: Double, corner: Double? = nil, halves: (width: Double, height: Double)? = nil,
        skirt: Skirt? = nil
    ) -> Int {
        let circle = Int32(circles.count)
        let placed = Circle(
            x: x, y: y, radius: radius, corner: corner, halfWidth: halves?.width, halfHeight: halves?.height,
            skirt: skirt
        )
        circles.append(placed)
        let across = placed.halfWidth, up = placed.halfHeight, down = placed.reachBelow
        let firstColumn = clampedCell((x - across - originX) / cell, limit: columns)
        let lastColumn = clampedCell((x + across - originX) / cell, limit: columns)
        var row = clampedCell((y - up - originY) / cell, limit: rows)
        let lastRow = clampedCell((y + down - originY) / cell, limit: rows)
        while row <= lastRow {
            var column = firstColumn
            while column <= lastColumn {
                let index = row * columns + column
                filings.append(Filing(circle: circle, next: heads[index]))
                heads[index] = Int32(filings.count - 1)
                column += 1
            }
            row += 1
        }
        return Int(circle)
    }

    /// Takes the circle `index` back: nothing collides with it any more.
    mutating func retire(_ index: Int) {
        retired.insert(Int32(index))
    }

    /// Puts a retired circle back.
    mutating func restore(_ index: Int) {
        retired.remove(Int32(index))
    }

    private func clampedCell(_ value: Double, limit: Int) -> Int {
        // Clamped as a Double first: `Int(_:)` traps past Int's range.
        let clamped = min(max(value, 0), Double(limit - 1))
        return Int(clamped)
    }
}
