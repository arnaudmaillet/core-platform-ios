import CoreModels
import DesignSystem
import UIKit

/// Where a shared carousel's tiles sit in its bubble (#2820), pure.
///
/// ```
/// 2 · 2×1      3 · 3×1          4 · 2×2      5 · 2×2, +1
/// ┌──┐┌──┐     ┌──┐┌──┐┌──┐     ┌──┐┌──┐     ┌──┐┌──┐
/// └──┘└──┘     └──┘└──┘└──┘     └──┘└──┘     └──┘└──┘
///                               ┌──┐┌──┐     ┌──┐┌▒▒┐
///                               └──┘└──┘     └──┘└+1┘
/// 6 · 3×2          7, 8 · 3×2, +1 / +2   9 · 3×3     10+ · 3×3, +N
/// ```
///
/// - **ALWAYS A FULL RECTANGLE** (the owner, 2026-12-10): never an
///   incomplete last row. The grid's shape follows the page count — 2 and 3
///   in one row, 4 and 5 in a square of four, 6 to 8 in three by two, 9 and
///   up in three by three (`shape(pages:)`) — and the pages it has no tile
///   for wear a veil on the last tile with "+N", N the pages it leaves out.
/// - **Every tile a square**, tile *n* page *n*, row by row; the grid as wide
///   as its column, so its tiles are as large as that shape allows.
/// - **Corners:** every tile rounded alike, the grid's ends included (the
///   owner, 2026-12-10), with a single media's corner scaled to the tile:
///   the app's tile shape at `ThreadSharedPostView.tileCornerSide` on a
///   media's 240 pt, times the tile's side over 240. A 2-column tile wears
///   about seven tenths of it, a 3-column one half (`cornerSide(tileSide:)`).
/// - **Gaps:** on the same scale as the corners (the owner, 2026-12-10):
///   three tenths of a tile's corner radius, so a 2-column grid stands a
///   little more apart than a 3-column one (`gap(width:columns:)`).
/// - **Width:** the conversation's column, as a text card (#2778), not a
///   photo's 240 pt (the owner, 2026-12-10: the galleries were too small),
///   at most `maxWidth` on a wide screen.
public enum ThreadSharedGalleryLayout {
    /// A gap's share of a tile's corner radius.
    public static let gapToCorner: CGFloat = 0.3

    /// The gap between two tiles, across and down, in a grid `width` wide
    /// with `columns` columns: `gapToCorner` of the corner a tile of the
    /// column's pitch wears. Proportional to the width, so the grid's height
    /// stays a pure multiple of it (`heightLine(pages:)`).
    @MainActor
    public static func gap(width: CGFloat, columns: Int) -> CGFloat {
        guard columns > 1, width > 0 else { return 0 }
        let pitch = width / CGFloat(columns)
        return gapToCorner * AvatarShape.roundedTile.cornerRadius(side: cornerSide(tileSide: pitch))
    }
    /// The square a tile's corners are drawn at (`AvatarShape.path(in:
    /// cornerSide:)`): a single media's, scaled by the tile's side to that
    /// media's width — smaller tiles, a less present corner.
    @MainActor
    public static func cornerSide(tileSide: CGFloat) -> CGFloat {
        ThreadSharedPostView.tileCornerSide * max(tileSide, 0) / ThreadSharedPostView.width
    }
    /// The widest a grid grows: a tablet's column would make tiles taller
    /// than the screen shows at once.
    public static let maxWidth: CGFloat = 480

    /// A grid's columns and rows.
    public struct Shape: Equatable, Sendable {
        public let columns: Int
        public let rows: Int
        /// How many tiles it draws.
        public var tiles: Int { columns * rows }
    }

    /// The grid for a post of `pages` pages: a full rectangle, as large as
    /// the pages fill, the rest behind the last tile's veil.
    public static func shape(pages: Int) -> Shape {
        switch pages {
        case ..<1: Shape(columns: 0, rows: 0)
        case 1...3: Shape(columns: pages, rows: 1)
        case 4...5: Shape(columns: 2, rows: 2)
        case 6...8: Shape(columns: 3, rows: 2)
        default: Shape(columns: 3, rows: 3)
        }
    }

    /// How many tiles a post of `pages` pages draws (never more than the
    /// preview carries, `SharedPostPreview.Media.gridPageLimit`).
    public static func tileCount(pages: Int) -> Int {
        min(shape(pages: pages).tiles, SharedPostPreview.Media.gridPageLimit)
    }

    /// A tile's side in a grid `width` wide with `columns` columns.
    @MainActor
    public static func side(width: CGFloat, columns: Int) -> CGFloat {
        guard columns > 0 else { return 0 }
        return max(0, (width - gap(width: width, columns: columns) * CGFloat(columns - 1)) / CGFloat(columns))
    }

    /// The grid's height for a post of `pages` pages, `width` wide.
    @MainActor
    public static func height(pages: Int, width: CGFloat) -> CGFloat {
        let shape = shape(pages: pages)
        guard shape.rows > 0 else { return 0 }
        let gap = gap(width: width, columns: shape.columns)
        return side(width: width, columns: shape.columns) * CGFloat(shape.rows) + gap * CGFloat(shape.rows - 1)
    }

    /// The same height as a constraint on the width, `multiplier × width +
    /// constant`, exact whatever width the column gives: the gaps scale
    /// with the width, so the height is a pure multiple of it.
    @MainActor
    public static func heightLine(pages: Int) -> (multiplier: CGFloat, constant: CGFloat) {
        (height(pages: pages, width: 1), 0)
    }

    /// Each tile's frame, in order, row by row, for a post of `pages` pages.
    @MainActor
    public static func slots(pages: Int, width: CGFloat) -> [CGRect] {
        let shape = shape(pages: pages)
        let side = side(width: width, columns: shape.columns)
        let gap = gap(width: width, columns: shape.columns)
        return (0..<tileCount(pages: pages)).map { index in
            CGRect(
                x: CGFloat(index % shape.columns) * (side + gap), y: CGFloat(index / shape.columns) * (side + gap),
                width: side, height: side
            )
        }
    }

    /// The "+N" the last tile wears: the pages it has no tile for; nil when
    /// every page has one.
    public static func veil(pageCount: Int) -> Int? {
        let hidden = pageCount - tileCount(pages: pageCount)
        return hidden > 0 ? hidden : nil
    }

    /// The tile that stands for `page` (0-based): its own, or the veiled last
    /// for any page past it — where a dismissal lands.
    public static func tile(forPage page: Int, pages: Int) -> Int {
        min(max(page, 0), max(tileCount(pages: pages) - 1, 0))
    }

    /// Whether the grid shows `page` on a tile of its own; a page behind the
    /// veil does not (a close from it dissolves, `SnapFeedHeroOrigin`).
    public static func shows(page: Int, pages: Int) -> Bool {
        page >= 0 && page < tileCount(pages: pages)
    }

    /// A tile's outline in its own bounds: the app's tile shape, its corners
    /// scaled to the tile (`cornerSide(tileSide:)`).
    @MainActor
    public static func outline(in bounds: CGRect) -> CGPath {
        let side = cornerSide(tileSide: min(bounds.width, bounds.height))
        return AvatarShape.roundedTile.path(in: bounds, cornerSide: side).cgPath
    }

    /// What VoiceOver reads for tile `index`: "Photo 3 of 12", and on the
    /// veiled tile "Photo 9 of 12, 3 more".
    public static func accessibilityLabel(
        index: Int, kind: SharedPostPreview.Media.Page.Kind, pageCount: Int, isVeiled: Bool
    ) -> String {
        let words = "\(kind == .video ? "Video" : "Photo") \(index + 1) of \(pageCount)"
        guard isVeiled, let more = veil(pageCount: pageCount) else { return words }
        return words + ", \(more) more"
    }
}
