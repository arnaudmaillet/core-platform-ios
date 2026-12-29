import CoreGraphics
import Testing
@testable import EmoteKit

/// Where a rail opened from a control stands over its row, the panel it grows
/// into and the control under it (#3215): one rule for the media page and the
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
        railHeight: CGFloat = 58, width: CGFloat = 72, isMirrored: Bool = false
    ) -> RailPlacement {
        RailPlacement(
            carried: CGRect(x: isMirrored ? 20 : 245, y: rowMidY - 21, width: width, height: 42),
            isMirrored: isMirrored,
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
            #expect(placed.panel.maxY < row.minY && placed.carried == nil, "the ♥ has no reason to leave")
        case .down:
            #expect(placed.rail.maxY - room.minY < screen.panel || placed.rail.minY > row.minY, "it fits over the row")
            #expect(abs(placed.panel.minY - placed.rail.minY) < 0.001, "the top moved")
        }
    }

    /// The media page, on both screens: the ♥ low, the library over it.
    @Test(arguments: [small, large])
    func lowOnThePageTheLibraryOpensUpAndTheGlyphStays(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.maxY - 20, on: screen)
        #expect(placed.direction == .up && placed.carried == nil)
    }

    /// The glyph under a library that opens down: from its row, in step with
    /// the foot, to 8 pt under it; its container over the room's floor.
    @Test(arguments: [small, large], [150.0, 200.0, 240.0])
    func aLibraryOpeningDownCarriesTheGlyphUnderItsFoot(_ screen: Screen, _ offset: Double) throws {
        let rowMidY = screen.top + CGFloat(offset)
        let placed = place(rowMidY: rowMidY, on: screen)
        #expect(placed.direction == .down)
        let carried = try #require(placed.carried)
        #expect(carried.frame(0) == CGRect(x: 245, y: rowMidY - 21, width: 72, height: 42), "it jumps away")
        #expect(carried.end.minY == placed.panel.maxY + RailPlacement.gap)
        #expect(abs(carried.end.maxX - placed.panel.maxX) < 0.001, "not on the library's edge")
        #expect(carried.end.maxY <= screen.room.maxY + 0.001, "it stands on the comment field")
        let steps = (0...20).map { CGFloat($0) / 20 }
        let gaps = steps.map { share in
            let foot = placed.rail.maxY + (placed.panel.maxY - placed.rail.maxY) * share
            return carried.frame(share).minY - foot
        }
        // 1 pt nearer in its row, the container being taller than the row.
        #expect(gaps.allSatisfy { $0 >= RailPlacement.gap - 1.001 && $0 <= RailPlacement.gap + 0.001 }, "\(gaps)")
    }

    /// The glyph's container is counted: a library that would fit under the
    /// rail but not with the glyph under its foot does not open down.
    @Test func theGlyphCountsInTheRoomBelow() {
        let screen = Self.large
        let rail = place(rowMidY: 500, on: screen).rail
        let below = screen.room.maxY - rail.minY
        let above = rail.maxY - screen.room.minY
        #expect(above > below - 50, "guard")
        #expect(place(rowMidY: 500, on: screen, panel: above + 1).direction == .up, "guard: neither side, the larger")
        let high = place(rowMidY: 400, on: screen)
        let room = screen.room.maxY - high.rail.minY
        #expect(place(rowMidY: 400, on: screen, panel: room - 50).panel.height == room - 50)
        let cut = place(rowMidY: 400, on: screen, panel: room - 49)
        #expect(cut.direction == .down && abs(cut.panel.height - (room - 50)) < 0.001, "its glyph is off the room")
    }

    /// No room either side: the larger one, the library cut to it, its rail
    /// and its row where they were.
    @Test func withNoRoomOnEitherSideItIsCutToTheLargerOne() throws {
        let room = CGRect(x: 0, y: 100, width: 375, height: 300)
        let low = place(rowMidY: 340, on: Self.small, room: room)
        #expect(low.direction == .up && low.panel.minY == room.minY && low.panel.maxY == low.rail.maxY)
        let high = place(rowMidY: 200, on: Self.small, room: room)
        #expect(high.direction == .down && high.panel.minY == high.rail.minY)
        #expect(abs(try #require(high.carried).end.maxY - room.maxY) < 0.001)
    }

    /// Too near the top of the room for the rail to stand over it, the row has
    /// it right under, and the library opens down.
    @Test(arguments: [small, large])
    func aRowRightUnderTheTopBarHasTheRailUnderIt(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.minY + 50, on: screen)
        #expect(placed.rail.minY == screen.room.minY + 70 + RailPlacement.gap)
        #expect(placed.direction == .down && placed.carried != nil)
    }

    /// A wider count grows it from its symbol in the row, from the library's
    /// trailing edge under it; right to left, the other way round.
    @Test(arguments: [false, true]) func aWiderCountKeepsTheEdgeItHangsBy(_ isMirrored: Bool) throws {
        var placed = place(rowMidY: 260, on: Self.large, isMirrored: isMirrored)
        let before = try #require(placed.carried)
        placed.carry(width: 96)
        let after = try #require(placed.carried)
        #expect(after.home.width == 96 && after.end.width == 96 && after.end.minY == before.end.minY)
        if isMirrored {
            #expect(after.home.maxX == before.home.maxX && after.end.minX == placed.panel.minX)
        } else {
            #expect(after.home.minX == before.home.minX && abs(after.end.maxX - placed.panel.maxX) < 0.001)
        }
    }

    /// A page that hands no control keeps it in its row, and its room.
    @Test func withNothingToCarryTheLibraryHasTheWholeRoom() {
        let screen = Self.large
        let row = row(260, on: screen)
        let placed = RailPlacement(
            carried: nil, row: row, railSize: CGSize(width: 408, height: 58), panelHeight: 5000, room: screen.room
        )
        #expect(placed.carried == nil && abs(placed.panel.maxY - screen.room.maxY) < 0.001)
    }

    /// A rail grown by the largest text sizes keeps to the same rule.
    @Test(arguments: [small, large])
    func aTallerRailStillLeavesTheRowFree(_ screen: Screen) {
        let placed = place(rowMidY: screen.room.maxY - 10, on: screen, railHeight: 90)
        #expect(placed.rail.height == 90)
        #expect(abs(placed.rail.maxY - (screen.room.maxY - 30 - RailPlacement.gap)) < 0.001)
    }
}
