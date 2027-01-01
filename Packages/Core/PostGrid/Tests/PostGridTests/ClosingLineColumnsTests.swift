import CoreModels
import DesignSystem
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// The closing line's four equal columns (#3253): ☆ ↗ 💬 ♥, each with its
/// count, the glyphs at one step whatever the counts.
@MainActor
struct ClosingLineColumnsTests {
    private static let labels = ["Save", "Share", "Comments", "Likes"]

    private static func post(likes: Int64?, comments: Int64?, shares: Int64?) -> GalleryPost {
        var post = GalleryPost(
            id: PostID("p"), kind: .text, isRepost: false,
            thumbnailURL: nil, caption: "Third coffee.", publishedAtMS: 0,
            authorID: ProfileID("a"), authorName: "Sofía", authorHandle: "sofia",
            reactionCount: likes, commentCount: comments
        )
        post.shareCount = shares
        return post
    }

    private func row(
        likes: Int64? = 234, comments: Int64? = 78, shares: Int64? = 12, dress: PostGridListRowCell.Dress = .row,
        width: CGFloat = 375
    ) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: width, height: 200))
        cell.dress = dress
        cell.configure(
            with: Self.post(likes: likes, comments: comments, shares: shares),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        cell.onBookmarkTapped = {}
        cell.onShareTapped = {}
        cell.onCommentsTapped = {}
        let attributes = UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0))
        attributes.frame = cell.frame
        cell.bounds.size.height = cell.preferredLayoutAttributesFitting(attributes).frame.height
        cell.layoutIfNeeded()
        return cell
    }

    /// Where each glyph starts, left to right.
    private func glyphs(in cell: PostGridListRowCell) -> [CGFloat] {
        cell.debugColumns.map { button in
            button.layoutIfNeeded()
            guard let glyph = button.imageView else { return -1 }
            return glyph.convert(glyph.bounds, to: cell).minX
        }
    }

    private func steps(_ places: [CGFloat]) -> [CGFloat] { zip(places.dropFirst(), places).map { $0 - $1 } }

    /// From me outward, the like last, under the thumb.
    @Test func theLineReadsSaveShareCommentsLike() {
        #expect(row().closingLineControls.map(\.label) == Self.labels)
    }

    /// 0, 8, 1.2K or 999K: every glyph at the same place, one step apart.
    @Test(arguments: [320, 375, 440] as [CGFloat])
    func theGlyphsStandAtOneStepWhateverTheCounts(width: CGFloat) {
        let counts: [Int64] = [0, 8, 1_200, 999_000]
        let rows = counts.map { row(likes: $0, comments: $0, shares: $0, width: width) }
        let places = rows.map(glyphs)
        for (count, line) in zip(counts, places) {
            #expect(line.count == 4, "\(count)")
            for (place, first) in zip(line, places[0]) { #expect(abs(place - first) < 1, "\(count) at \(place)") }
            for step in steps(line) { #expect(abs(step - steps(line)[0]) < 1, "\(count): a step of \(step)") }
        }
    }

    /// The first glyph's ink on the text's margin; the last column's widest
    /// count ends on the other one.
    @Test(arguments: [320, 375, 440] as [CGFloat])
    func theColumnsRunFromMarginToMargin(width: CGFloat) throws {
        let cell = row(likes: 999_000, comments: 999_000, shares: 999_000, width: width)
        let margin = PostGridListRowCell.closingLineInset(for: .row)
        let star = try #require(cell.debugColumns.first?.imageView)
        #expect(abs(star.convert(star.bounds, to: cell).minX - margin) < 1)
        let heart = try #require(cell.debugColumns.last)
        let end = heart.convert(heart.bounds, to: cell).maxX - (heart.configuration?.contentInsets.trailing ?? 0)
        #expect(abs(end - (width - margin)) < 1, "the last count ends at \(end)")
    }

    /// Four "999K" fit at 320 pt, 8 pt apart at least, none cut.
    @Test func fourWidestCountsFitOnTheNarrowestScreen() {
        let cell = row(likes: 999_000, comments: 999_000, shares: 999_000, width: 320)
        #expect(cell.debugColumns.allSatisfy { $0.content.count != nil })
        expectNothingTouches(in: cell)
    }

    private func expectNothingTouches(in cell: PostGridListRowCell) {
        let boxes = cell.debugColumns.map { button -> (start: CGFloat, end: CGFloat) in
            let box = button.convert(button.bounds, to: cell)
            let insets = button.configuration?.contentInsets ?? .zero
            let drawn = button.fittingSize(for: button.content).width
            #expect(button.content.count == nil || box.width >= drawn - 0.5, "\(button.accessibilityLabel ?? "") is cut")
            let ink = box.minX + insets.leading
            return (ink, ink + drawn - insets.leading - insets.trailing)
        }
        for (left, right) in zip(boxes, boxes.dropFirst()) {
            #expect(right.start - left.end >= PostGridListRowCell.columnClearance - 1, "\(right.start - left.end) pt apart")
        }
    }

    /// Where four widest counts have no room, a narrow card here or a larger
    /// text, the counts of ☆ and ↗ leave, whatever the post's own: a list
    /// stays regular. They are still read out.
    @Test func withoutRoomSavesAndSharesKeepTheirGlyphAlone() {
        for count: Int64 in [8, 999_000] {
            let cell = row(likes: count, comments: count, shares: count, width: 240)
            let columns = cell.debugColumns
            #expect(columns.count == 4)
            #expect(columns.prefix(2).allSatisfy { $0.content.count == nil })
            #expect(columns.suffix(2).allSatisfy { $0.content.count != nil })
            #expect(columns[1].accessibilityValue == String(count))
            expectNothingTouches(in: cell)
        }
    }

    /// A shelf's text card (#2417), narrower still.
    @Test func aShelfCardHoldsItsColumns() {
        expectNothingTouches(in: row(likes: 999_000, comments: 999_000, shares: 999_000, dress: .card, width: 300))
    }

    /// No count at zero: the glyph alone, in its column.
    @Test func aZeroCountDrawsTheGlyphAlone() {
        for button in row(likes: 0, comments: 0, shares: 0).debugColumns {
            #expect(button.content.count == nil, "\(button.accessibilityLabel ?? "") writes a zero")
        }
    }

    /// A count nobody has given leaves 💬 its place, alone.
    @Test func anUnknownCommentCountKeepsTheBubble() {
        let cell = row(comments: nil)
        #expect(cell.closingLineControls.map(\.label) == Self.labels)
        #expect(cell.debugColumns[2].content.count == nil)
    }

    /// Each a full target.
    @Test func everyActionIsAFullTarget() {
        for button in row(width: 320).debugColumns {
            #expect(button.hitRegion.width >= 44 && button.hitRegion.height >= 44)
        }
    }

    /// The viewer's save counts at once, and its second tap takes it back.
    @Test func aSaveMovesTheCountByOne() throws {
        let cell = row()
        let before = try #require(cell.debugColumns[0].content.count)
        cell.isBookmarked = true
        #expect(cell.debugColumns[0].content.count == before + 1)
        cell.isBookmarked = false
        #expect(cell.debugColumns[0].content.count == before)
    }

    /// The server's share count, when it sends one.
    @Test func theServersShareCountIsDrawn() {
        #expect(row(shares: 666).debugColumns[1].content.count == 666)
    }

    /// A share with no handler is not drawn, and the row says so to its menu.
    @Test func shareFollowsItsHandler() {
        let cell = row()
        #expect(cell.drawsShare)
        cell.onShareTapped = nil
        #expect(!cell.drawsShare)
        #expect(!cell.closingLineControls.contains { $0.label == "Share" })
    }
}
