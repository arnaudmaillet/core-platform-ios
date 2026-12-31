import CoreGraphics

/// The media wall's places (#3244): which tile is where, in which order the
/// posts take them, and where the wall may rest. Pure.
///
/// Its columns go by a PAIR then a SINGLE one, for ever, both ways. The screen
/// holds three: one pair and one single, in either order. A step to the side
/// brings in the next of them, so it is of two columns or of one, never three,
/// and a 2 × 2 tile, which only ever sits on a pair, is never cut at rest.
///
///     column   -1  0 │ 1 │ 2  3 │ 4 │ 5  6
///              pair    1   pair   1   pair
///
/// The first post takes column 0, row 0: the middle of the screen on the way
/// in. The next ones take the places nearest it.
public struct MediaWallGrid: Sendable {
    /// A tile's place, in columns and rows.
    public struct Slot: Hashable, Sendable {
        public let column: Int
        public let row: Int
        /// 2 for a 2 × 2 tile, else 1.
        public let span: Int
    }

    /// The columns and rows a whole block of the wall fills, without a hole.
    public struct Extent: Equatable, Sendable {
        public let columns: ClosedRange<Int>
        public let rows: ClosedRange<Int>
    }

    /// Three columns to each side of the first screen, twice: farther, the wall
    /// goes on up and down only.
    static let sidesAtMost = 2
    /// A 2 × 2 tile every so many rows of a pair.
    static let bigTilePeriod = 6

    // MARK: - Columns

    /// Whether `column` is the left one of a pair.
    static func startsPair(_ column: Int) -> Bool { floorMod(column, 3) == 2 }
    static func isSingle(_ column: Int) -> Bool { floorMod(column, 3) == 1 }

    /// The next rest after the one whose left column is `left`: the pair or the
    /// single just out of the screen comes in whole.
    public static func rest(after left: Int, forward: Bool) -> Int {
        if forward { return left + (startsPair(left) ? 2 : 1) }
        return left - (startsPair(left) ? 1 : 2)
    }

    /// The rests of a wall `extent` wide: the left column of each.
    public static func rests(in extent: Extent) -> [Int] {
        extent.columns.filter { (startsPair($0) || isSingle($0)) && $0 + 2 <= extent.columns.upperBound }
    }

    // MARK: - Tiles

    /// The tile over `column`, `row`.
    static func slot(over column: Int, _ row: Int) -> Slot {
        guard !isSingle(column) else { return Slot(column: column, row: row, span: 1) }
        let left = startsPair(column) ? column : column - 1
        // Out of step from a pair to the next, and never on the first row of the
        // first one: the first post is a plain tile beside a plain one.
        let phase = floorMod(floorDiv(left, 3), 2) == 1 ? 2 : 5
        let into = floorMod(row - phase, bigTilePeriod)
        return into < 2 ? Slot(column: left, row: row - into, span: 2) : Slot(column: column, row: row, span: 1)
    }

    // MARK: - Growing

    /// The wall after `stage` steps of growth: first the screen, then wider and
    /// taller in turn, then taller alone. Its edges never cut a 2 × 2 tile.
    public static func extent(atStage stage: Int) -> Extent {
        let sides = min((stage + 1) / 2, sidesAtMost)
        let heights = max(stage / 2, stage - sidesAtMost)
        return Extent(
            columns: (-1 - 3 * sides)...(1 + 3 * sides),
            rows: (-4 - bigTilePeriod * heights)...(3 + bigTilePeriod * heights)
        )
    }

    /// The places of the first `count` posts, in the order they take them, and
    /// the largest block they fill (nil under a first screen).
    ///
    /// Stage by stage, the nearest the first post first within each: a post's
    /// place depends on its rank alone, so a page that lands moves nothing.
    /// - Parameter pitch: a tile's width and height, gap included.
    public static func places(for count: Int, pitch: CGSize) -> (slots: [Slot], whole: Extent?) {
        var slots: [Slot] = []
        var taken: Set<Slot> = []
        var whole: Extent?
        var stage = 0
        while slots.count < count {
            let extent = extent(atStage: stage)
            var next: [Slot] = []
            for row in extent.rows {
                for column in extent.columns {
                    let slot = slot(over: column, row)
                    if taken.insert(slot).inserted { next.append(slot) }
                }
            }
            next.sort { isNearer($0, $1, pitch: pitch) }
            slots += next.prefix(count - slots.count)
            if slots.count >= taken.count { whole = extent }
            stage += 1
        }
        return (slots, whole)
    }

    private static func isNearer(_ one: Slot, _ other: Slot, pitch: CGSize) -> Bool {
        let first = distance(of: one, pitch: pitch), second = distance(of: other, pitch: pitch)
        // As drawn, two tiles facing each other are as far: the upper one, then
        // the left one.
        if abs(first - second) > 0.01 { return first < second }
        return (one.row, one.column) < (other.row, other.column)
    }

    /// From the first tile's centre to this one's: what the wave of the way in
    /// goes by, too.
    public static func distance(of slot: Slot, pitch: CGSize) -> CGFloat {
        let more = CGFloat(slot.span - 1) / 2
        return hypot((CGFloat(slot.column) + more) * pitch.width, (CGFloat(slot.row) + more) * pitch.height)
    }

    private static func floorMod(_ value: Int, _ by: Int) -> Int { ((value % by) + by) % by }
    private static func floorDiv(_ value: Int, _ by: Int) -> Int { (value - floorMod(value, by)) / by }
}
