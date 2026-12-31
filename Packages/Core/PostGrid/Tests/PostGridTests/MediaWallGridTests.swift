import CoreGraphics
@testable import PostGrid
import Testing

/// The media wall's places (#3244).
struct MediaWallGridTests {
    private typealias Grid = MediaWallGrid
    private static let pitch = CGSize(width: 147, height: 196)

    private func cells(_ slot: MediaWallGrid.Slot) -> [[Int]] {
        (0..<slot.span).flatMap { down in (0..<slot.span).map { [slot.column + $0, slot.row + down] } }
    }

    @Test func theFirstPostIsAPlainTileInTheMiddleBesideAPlainOne() {
        let slots = Grid.places(for: 60, pitch: Self.pitch).slots
        #expect(slots[0] == .init(column: 0, row: 0, span: 1))
        #expect(slots.contains(.init(column: -1, row: 0, span: 1)))
        #expect(slots.contains(.init(column: 1, row: 0, span: 1)))
    }

    /// Each place once, no hole and no overlap in what is said to be whole.
    @Test(arguments: [18, 60, 200, 700])
    func whatIsWholeIsFilledOnceOver(_ count: Int) throws {
        let (slots, found) = Grid.places(for: count, pitch: Self.pitch)
        let whole = try #require(found)
        #expect(slots.count == count)
        var seen: [[Int]: Int] = [:]
        for cell in slots.flatMap(cells) { seen[cell, default: 0] += 1 }
        #expect(seen.values.allSatisfy { $0 == 1 }, "two tiles over one place")
        for row in whole.rows {
            for column in whole.columns { #expect(seen[[column, row]] == 1, "a hole at \(column), \(row)") }
        }
    }

    @Test func aPageThatLandsMovesNothing() {
        let all = Grid.places(for: 400, pitch: Self.pitch).slots
        for count in [1, 7, 20, 40, 133, 399] {
            #expect(Grid.places(for: count, pitch: Self.pitch).slots == Array(all.prefix(count)), "\(count)")
        }
    }

    /// Two columns for a pair, one for a single, there and back.
    @Test func aStepIsOfTwoColumnsOrOne() {
        var left = -1
        var steps: [Int] = []
        for _ in 0..<6 {
            let next = Grid.rest(after: left, forward: true)
            #expect(Grid.rest(after: next, forward: false) == left, "it does not come back from \(next)")
            steps.append(next - left)
            left = next
        }
        #expect(steps == [2, 1, 2, 1, 2, 1])
    }

    @Test func noRestCutsABigTile() throws {
        let (slots, found) = Grid.places(for: 700, pitch: Self.pitch)
        let whole = try #require(found)
        let rests = Grid.rests(in: whole)
        let big = slots.filter { $0.span == 2 }
        #expect(!big.isEmpty)
        for left in rests {
            let screen = left...(left + 2)
            for tile in big {
                let inside = [tile.column, tile.column + 1].filter(screen.contains).count
                #expect(inside != 1, "\(tile) is cut at rest \(left)")
            }
        }
        // The rests are the ones a swipe goes through, one after the other.
        for (left, next) in zip(rests, rests.dropFirst()) { #expect(Grid.rest(after: left, forward: true) == next) }
        #expect(rests.contains(-1), "the way in is a rest")
    }

    @Test func theNearestComeFirst() {
        let first = Grid.places(for: 18, pitch: Self.pitch).slots
        let ways = first.map { Grid.distance(of: $0, pitch: Self.pitch) }
        #expect(zip(ways, ways.dropFirst()).allSatisfy { $0 <= $1 + 0.01 }, "\(ways)")
    }
}
