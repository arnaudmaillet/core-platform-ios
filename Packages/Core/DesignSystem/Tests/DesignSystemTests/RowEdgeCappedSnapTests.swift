import CoreGraphics
import Testing
@testable import DesignSystem

/// A card's media carousel scrolls freely and snaps to an item's edge in the
/// gesture's direction, momentum deciding how far — at most
/// `RowEdgeSnap.maxItemsPerFling` items from where the drag began (#2649).
struct RowEdgeCappedSnapTests {
    /// Twelve items 100 wide, 10 apart, in a 250 viewport, margin 0.
    ///
    /// Trailing anchors (an item flush right): 0 (items 0 and 1, whole at the
    /// start), 70, 180, 290, 400, 510, 620, 730, 840, 950, 1060. Leading
    /// anchors (an item flush left): 0, 110, 220 … 990, then the end, 1060.
    private let items: [ClosedRange<CGFloat>] = (0..<12).map {
        CGFloat($0) * 110...(CGFloat($0) * 110 + 100)
    }
    private let offsets: ClosedRange<CGFloat> = 0...1060

    private func snap(
        projected: CGFloat, start: CGFloat,
        _ direction: RowEdgeSnap.Direction?, cap: Int = RowEdgeSnap.maxItemsPerFling
    ) -> CGFloat {
        RowEdgeSnap.cappedTarget(
            projected: projected, start: start, direction: direction,
            maxItems: cap, items: items, viewport: 250, margin: 0, offsets: offsets
        )
    }

    /// The cap is one constant, in the range the owner tunes on the device —
    /// never below 3, which one drag (a box, 2.3 items) could outrun.
    @Test func theCapIsFourItemsPerFling() {
        #expect(RowEdgeSnap.maxItemsPerFling == 4)
    }

    /// The done-when: projected rests 1, 2, 4 and 10 items away land 1, 2, 4
    /// and 4 items away — on that item's edge, flush right.
    @Test(arguments: [(1, 290), (2, 400), (4, 620), (10, 620)] as [(Int, CGFloat)])
    func aForwardFlingMovesAsFarAsItsMomentumUpToTheCap(itemsAway: Int, landing: CGFloat) {
        // From item 3 flush right (180): the anchors ahead are 110 apart.
        let projected = 180 + CGFloat(itemsAway) * 110
        #expect(snap(projected: projected, start: 180, .forward) == landing)
    }

    /// From the start, the first item counted is the one cropped on the
    /// right: items 0 and 1 are already whole.
    @Test func fromTheStartTheCapCountsFromTheCroppedItem() {
        #expect(snap(projected: 70, start: 0, .forward) == 70)
        #expect(snap(projected: 10_000, start: 0, .forward) == 400)
    }

    /// Backwards is the mirror: leading edges, counted down from the start.
    @Test(arguments: [(1, 770), (2, 660), (4, 440), (10, 440)] as [(Int, CGFloat)])
    func aBackwardFlingIsTheMirror(itemsAway: Int, landing: CGFloat) {
        // From item 8 flush left (880).
        let projected = 880 - CGFloat(itemsAway) * 110
        #expect(snap(projected: projected, start: 880, .backward) == landing)
    }

    /// A projection between two edges comes to the one past it in the
    /// gesture's direction: the item it would have left cropped comes in.
    @Test func betweenTwoEdgesTheCroppedItemComesIn() {
        #expect(snap(projected: 330, start: 180, .forward) == 400)
        #expect(snap(projected: 600, start: 880, .backward) == 550)
    }

    /// A short flick from a rest, barely moved, still moves one item.
    @Test func aShortFlickMovesOneItem() {
        #expect(snap(projected: 2, start: 0, .forward) == 70)
        #expect(snap(projected: 180.4, start: 180, .forward) == 290)
        #expect(snap(projected: 439.6, start: 440, .backward) == 330)
    }

    /// A slow drag lifted with no speed goes by its last movement, from where
    /// the finger left it (the projection IS that offset then).
    @Test func aSlowLiftGoesByItsLastMovement() {
        let forward = RowEdgeSnap.direction(velocity: 0, lastMovement: .forward)
        let backward = RowEdgeSnap.direction(velocity: 0, lastMovement: .backward)
        #expect(snap(projected: 230, start: 150, forward) == 290)
        #expect(snap(projected: 230, start: 300, backward) == 220)
    }

    /// The ends are the strip's own: the last item flush right, the first
    /// flush left, never past either.
    @Test func theEndsAreFlush() {
        #expect(snap(projected: 2_000, start: 990, .forward) == 1060)
        #expect(snap(projected: -300, start: 100, .backward) == 0)
        #expect(snap(projected: 1_090, start: 1060, .forward) == 1060)
    }

    /// The cap is the one passed: at one item, the same fling stops at the
    /// first edge either way.
    @Test func theCapIsThePassedOne() {
        #expect(snap(projected: 10_000, start: 180, .forward, cap: 1) == 290)
        #expect(snap(projected: -500, start: 880, .backward, cap: 1) == 770)
    }

    /// No direction takes the nearest edge of either kind; no cap is the
    /// shelves' free rule (`target`).
    @Test func noDirectionTakesTheNearestAndNoCapIsTheFreeRule() {
        #expect(snap(projected: 175, start: 0, nil) == 180)
        let free = RowEdgeSnap.target(
            projected: 1_000, direction: .forward, items: items, viewport: 250, margin: 0, offsets: offsets
        )
        #expect(snap(projected: 1_000, start: 0, .forward, cap: 0) == free)
        #expect(free == 1060)
    }
}
