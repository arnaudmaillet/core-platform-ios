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
struct PlacementCollisionGrid {
    /// A placed circle, in screen points.
    struct Circle {
        let x: Double
        let y: Double
        let radius: Double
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
    func isFree(x: Double, y: Double, radius: Double, clearance: Double) -> Bool {
        blocker(x: x, y: y, radius: radius, clearance: clearance) == nil
    }

    /// The first placed circle (in a fixed order: by cell, then latest filed)
    /// closer to a circle of `radius` at (`x`, `y`) than `clearance`; nil when
    /// it is free.
    func blocker(x: Double, y: Double, radius: Double, clearance: Double) -> Circle? {
        let reach = radius + clearance
        let span = max(reach, 0)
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
                    let circle = circles[Int(entry.circle)]
                    tally.circleTests += 1
                    if overlaps(circle, x: x, y: y, reach: reach) { return circle }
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

    /// Places a circle of `radius` at (`x`, `y`).
    mutating func insert(x: Double, y: Double, radius: Double) {
        let circle = Int32(circles.count)
        circles.append(Circle(x: x, y: y, radius: radius))
        let firstColumn = clampedCell((x - radius - originX) / cell, limit: columns)
        let lastColumn = clampedCell((x + radius - originX) / cell, limit: columns)
        var row = clampedCell((y - radius - originY) / cell, limit: rows)
        let lastRow = clampedCell((y + radius - originY) / cell, limit: rows)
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
    }

    private func clampedCell(_ value: Double, limit: Int) -> Int {
        // Clamped as a Double first: `Int(_:)` traps past Int's range.
        let clamped = min(max(value, 0), Double(limit - 1))
        return Int(clamped)
    }
}
