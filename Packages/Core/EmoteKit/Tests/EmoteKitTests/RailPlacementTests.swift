import CoreGraphics
import Testing
@testable import EmoteKit

/// Where a rail opened from a control stands over its row, the panel it grows
/// into (#3215): one rule for the media page and the
/// text page, on the small iPhone and the large one, the control high, in the
/// middle or low.
@Suite(.sharesMainThread)
struct RailPlacementTests {
    /// A screen: its size, its top and bottom safe areas, the panel's height.
    struct Screen: Sendable, CustomStringConvertible {
        let size: CGSize
        let top: CGFloat
        let bottom: CGFloat
        let panel: CGFloat
        var description: String { "\(Int(size.width))x\(Int(size.height))" }

        /// From under the status bar to over a 52 pt field, 8 pt inside.
        var room: CGRect {
            let foot = size.height - bottom - 60
            return CGRect(x: 0, y: top + 8, width: size.width, height: foot - top - 16)
        }
    }

    static let small = Screen(size: CGSize(width: 375, height: 667), top: 20, bottom: 0, panel: 260)
    static let large = Screen(size: CGSize(width: 440, height: 956), top: 62, bottom: 34, panel: 336)

    private func place(
        rowMidY: CGFloat, on screen: Screen, panel: CGFloat? = nil, room: CGRect? = nil,
        railHeight: CGFloat = 58
    ) -> RailPlacement {
        RailPlacement(
            row: row(rowMidY, on: screen),
            railSize: CGSize(width: screen.size.width - 32, height: railHeight), panelHeight: panel ?? screen.panel,
            room: room ?? screen.room
        )
    }

    private func row(_ midY: CGFloat, on screen: Screen) -> CGRect {
        CGRect(x: 16, y: midY - 20, width: screen.size.width - 32, height: 40)
    }

    /// Whatever the ♥'s height: the rail off its row, 8 pt from it, over it
    /// wherever there is room; everything in the room; the edge that does not
    /// grow still.
    @Test(arguments: [small, large], [0.05, 0.15, 0.3, 0.5, 0.7, 0.85, 1.0])
    func theRowStaysFreeAndOneEdgeStaysStill(_ screen: Screen, _ share: Double) {
        let room = screen.room
        // The lowest row stands right under the room, as the page strip's.
        let rowMidY = room.minY + (room.height + 28) * CGFloat(share)
        let row = row(rowMidY, on: screen)
        let placed = place(rowMidY: rowMidY, on: screen)
        #expect(placed.rail.minX == 16 && abs(placed.rail.maxX - (screen.size.width - 16)) < 0.001)
        #expect(placed.rail.minY >= room.minY - 0.001 && placed.rail.maxY <= room.maxY + 0.001)
        #expect(placed.panel.minY >= room.minY - 0.001 && placed.panel.maxY <= room.maxY + 0.001)
        #expect(placed.panel.height == screen.panel, "a library cut although one side holds it")
        if row.minY - 66 >= room.minY {
            #expect(abs(row.minY - placed.rail.maxY - RailPlacement.gap) < 0.001, "not right over the row")
        } else {
            #expect(abs(placed.rail.minY - row.maxY - RailPlacement.gap) < 0.001, "not right under the row")
        }
        switch placed.direction {
        case .up:
            #expect(abs(placed.panel.maxY - placed.rail.maxY) < 0.001, "the foot moved")
            #expect(placed.panel.maxY < row.minY, "on the row")
        case .down:
            #expect(placed.rail.maxY - room.minY < screen.panel || placed.rail.minY > row.minY, "it fits over the row")
            #expect(abs(placed.panel.minY - placed.rail.minY) < 0.001, "the top moved")
        }
    }

    /// The media page, on both screens: the ♥ low, the library over it.
    @Test(arguments: [small, large])
    func lowOnThePageTheLibraryOpensUp(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.maxY - 20, on: screen)
        #expect(placed.direction == .up)
    }

    /// No room either side: the larger one, the library cut to it, its rail
    /// and its row where they were.
    @Test func withNoRoomOnEitherSideItIsCutToTheLargerOne() {
        let room = CGRect(x: 0, y: 100, width: 375, height: 300)
        let low = place(rowMidY: 340, on: Self.small, room: room)
        #expect(low.direction == .up && low.panel.minY == room.minY && low.panel.maxY == low.rail.maxY)
        let high = place(rowMidY: 240, on: Self.small, room: room)
        #expect(high.direction == .down && high.panel.minY == high.rail.minY)
        #expect(abs(high.panel.maxY - room.maxY) < 0.001)
    }

    /// Too near the top of the room for the rail to stand over it, the row has
    /// it right under, and the library opens down.
    @Test(arguments: [small, large])
    func aRowRightUnderTheTopBarHasTheRailUnderIt(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.minY + 50, on: screen)
        #expect(placed.rail.minY == screen.room.minY + 70 + RailPlacement.gap)
        #expect(placed.direction == .down)
    }

    /// A rail grown by the largest text sizes keeps to the same rule.
    @Test(arguments: [small, large])
    func aTallerRailStillLeavesTheRowFree(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.maxY - 10, on: screen, railHeight: 90)
        #expect(placed.rail.height == 90)
        #expect(abs(placed.rail.maxY - (screen.room.maxY - 30 - RailPlacement.gap)) < 0.001)
    }
}
