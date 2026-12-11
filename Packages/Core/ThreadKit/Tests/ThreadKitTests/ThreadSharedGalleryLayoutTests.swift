import CoreModels
import DesignSystem
import Testing
import UIKit
@testable import ThreadKit

/// A shared carousel's grid (#2820): always a full rectangle of square
/// tiles whose shape follows the page count (the owner, 2026-12-10), the
/// pages past it behind the last tile's "+N"; tile ↔ page for the opening
/// and the dismissal; the same corner everywhere; what VoiceOver reads.
@MainActor
struct ThreadSharedGalleryLayoutTests {
    private typealias Layout = ThreadSharedGalleryLayout
    private static let width: CGFloat = 354

    /// The owner's table: 2 → 2×1, 3 → 3×1, 4 and 5 → 2×2, 6 to 8 → 3×2,
    /// 9 and up → 3×3; the veil counts what the grid leaves out.
    @Test(arguments: [
        (2, 2, 1, 0), (3, 3, 1, 0), (4, 2, 2, 0), (5, 2, 2, 1), (6, 3, 2, 0), (7, 3, 2, 1), (8, 3, 2, 2),
        (9, 3, 3, 0), (10, 3, 3, 1), (12, 3, 3, 3),
    ])
    func theShapePerCount(pages: Int, columns: Int, rows: Int, veiled: Int) {
        #expect(Layout.shape(pages: pages) == .init(columns: columns, rows: rows))
        #expect(Layout.tileCount(pages: pages) == columns * rows)
        #expect(Layout.veil(pageCount: pages) == (veiled > 0 ? veiled : nil))
    }

    /// Every slot a square, row by row, filling the rectangle exactly: no
    /// incomplete last row, the grid as wide as its column.
    @Test(arguments: [2, 3, 4, 5, 6, 7, 8, 9, 12])
    func theSlotsFillTheRectangle(pages: Int) {
        let shape = Layout.shape(pages: pages)
        let slots = Layout.slots(pages: pages, width: Self.width)
        let side = Layout.side(width: Self.width, columns: shape.columns)
        #expect(slots.count == shape.tiles)
        for (index, slot) in slots.enumerated() {
            #expect(slot.width == slot.height, "every tile a square")
            #expect(abs(slot.width - side) < 0.001)
            let gap = Layout.gap(width: Self.width, columns: shape.columns)
            #expect(abs(slot.minX - CGFloat(index % shape.columns) * (side + gap)) < 0.001, "row by row")
            #expect(abs(slot.minY - CGFloat(index / shape.columns) * (side + gap)) < 0.001)
        }
        #expect(abs((slots.last?.maxX ?? 0) - Self.width) < 0.001, "the last tile closes the rectangle's corner")
        #expect(abs(Layout.height(pages: pages, width: Self.width) - (slots.last?.maxY ?? 0)) < 0.001)
    }

    /// Tile n is page n; past the tiles, the veiled last — where a close
    /// lands — and only the tiles' own pages are shown.
    @Test func eachPageHasItsTileAndPastThemTheVeiledOne() {
        #expect(Layout.tile(forPage: 1, pages: 2) == 1)
        #expect(Layout.tile(forPage: 4, pages: 5) == 3, "5 pages: the 5th behind the 4th tile's +1")
        #expect(Layout.tile(forPage: 7, pages: 8) == 5, "8 pages: the 7th and 8th behind the 6th tile's +2")
        #expect(Layout.tile(forPage: 11, pages: 12) == 8)
        #expect(Layout.tile(forPage: -1, pages: 9) == 0)
        #expect(Layout.shows(page: 3, pages: 5) && !Layout.shows(page: 4, pages: 5))
        #expect(Layout.shows(page: 5, pages: 7) && !Layout.shows(page: 6, pages: 7))
        #expect(Layout.shows(page: 8, pages: 9))
    }

    /// Every tile rounded alike, a single media's corner scaled to the tile
    /// (the owner, 2026-12-10): smaller tiles, a less present corner — a
    /// 3-column tile's below a 2-column one's, both below a media's.
    @Test func aTilesCornerScalesWithItsSide() {
        let media = ThreadSharedPostView.tileCornerSide
        #expect(Layout.cornerSide(tileSide: ThreadSharedPostView.width) == media, "a 240 pt tile wears a media's corner")
        let two = Layout.cornerSide(tileSide: Layout.side(width: Self.width, columns: 2))
        let three = Layout.cornerSide(tileSide: Layout.side(width: Self.width, columns: 3))
        #expect(three < two && two < media)
        #expect(abs(three / two - Layout.side(width: Self.width, columns: 3) / Layout.side(width: Self.width, columns: 2)) < 0.001,
                "in proportion to the sides")
        let bounds = CGRect(x: 0, y: 0, width: 117, height: 117)
        let path = Layout.outline(in: bounds)
        #expect(!path.contains(CGPoint(x: 1, y: 1)), "rounded at the corner")
        #expect(path.contains(CGPoint(x: 58, y: 1)) && path.contains(CGPoint(x: 1, y: 58)), "straight along the sides")
    }

    /// The gaps on the corners' scale (the owner, 2026-12-10): three tenths
    /// of a tile's corner radius — wider between 2 columns than between 3.
    @Test func theGapsFollowTheCorners() {
        let two = Layout.gap(width: Self.width, columns: 2)
        let three = Layout.gap(width: Self.width, columns: 3)
        #expect(three < two, "smaller tiles, closer together")
        let corner = AvatarShape.roundedTile.cornerRadius(side: Layout.cornerSide(tileSide: Self.width / 3))
        #expect(abs(three - Layout.gapToCorner * corner) < 0.001)
        #expect(Layout.gap(width: Self.width, columns: 1) == 0, "one tile, no gap")
        #expect(abs(Layout.gap(width: 2 * Self.width, columns: 3) - 2 * three) < 0.001, "in proportion to the width")
    }

    /// The height as a line on the width: exact at the column's width,
    /// whatever it is, the cap's included.
    @Test func theHeightLineIsExactAtAnyWidth() {
        for pages in [2, 3, 4, 5, 6, 8, 9, 12] {
            let line = Layout.heightLine(pages: pages)
            for width in [240, 354, 370, Layout.maxWidth] as [CGFloat] {
                let height = line.multiplier * width + line.constant
                #expect(abs(height - Layout.height(pages: pages, width: width)) < 0.001, "\(pages) at \(width)")
            }
        }
        #expect(Layout.maxWidth > 240 && Layout.maxWidth <= 520, "wider than a photo, capped for a tablet")
    }

    @Test func voiceOverReadsEachTile() {
        #expect(Layout.accessibilityLabel(index: 2, kind: .photo, pageCount: 12, isVeiled: false) == "Photo 3 of 12")
        #expect(Layout.accessibilityLabel(index: 3, kind: .video, pageCount: 12, isVeiled: false) == "Video 4 of 12")
        #expect(Layout.accessibilityLabel(index: 8, kind: .photo, pageCount: 12, isVeiled: true)
                == "Photo 9 of 12, 3 more")
    }
}
