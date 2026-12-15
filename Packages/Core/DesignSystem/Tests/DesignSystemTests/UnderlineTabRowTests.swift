import Testing
import UIKit
@testable import DesignSystem

/// The profile header's selector at rest (#2694, the owner 2026-12-04;
/// #2953, 2026-12-15): each tab its glyph and the selected one its title
/// (`UnderlineTabGlyphTests`), spread with equal spacing when they fit, a
/// free scroll that runs out under the screen's edges when not, the
/// selection brought in just enough, the line under the selected tab, a tab
/// bar to VoiceOver. Title-only tabs, here, keep their titles.
@MainActor
struct UnderlineTabRowTests {
    private static let sevenTabs = ["Posts", "Channels", "Reposts", "Tagged", "Saved", "History", "Liked"]
    private static let margin: CGFloat = 16

    /// A row in a 370 pt column, the screen's edges 16 pt past it.
    private func row(_ titles: [String] = sevenTabs, width: CGFloat = 370) -> UnderlineTabRow {
        let row = UnderlineTabRow(titles: titles)
        row.screenMargin = Self.margin
        row.frame = CGRect(x: 0, y: 0, width: width, height: 44)
        row.layoutIfNeeded()
        return row
    }

    // MARK: - The labels

    @Test func eachLabelKeepsItsOwnWidthAndTheGapsAreEqual() {
        let row = row()
        let inks = (0..<7).map { row.debugInkInRow(at: $0) }
        #expect(Set(inks.map { ($0.width * 100).rounded() }).count > 1, "the labels share one width")
        let gaps = zip(inks, inks.dropFirst()).map { ($1.minX - $0.maxX) }
        #expect(gaps.allSatisfy { abs($0 - UnderlineTabRow.labelGap) < 0.01 }, "\(gaps)")
    }

    @Test func atRestTheFirstLabelStartsOnThePageMarginAndTheRowRunsOffTheScreen() {
        let row = row()
        #expect(abs(row.debugInkInRow(at: 0).minX) < 0.01, "the first label is off the margin")
        #expect(row.debugScrolls)
        // The labels past the column reach the screen's edge, and beyond.
        #expect(row.debugInkInRow(at: 6).maxX > 370 + Self.margin)
    }

    /// Few tabs spread across the column with equal air between every two
    /// and half of it at both ends (#2953; equal shares when their inks are
    /// equal, as #2694 had them).
    @Test func labelsThatFitAreSpreadWithEqualSpacing() {
        let row = row(["Posts", "Tagged"])
        #expect(!row.debugScrolls)
        let posts = row.debugInkInRow(at: 0), tagged = row.debugInkInRow(at: 1)
        let between = tagged.minX - posts.maxX
        #expect(abs(posts.minX - between / 2) < 0.5 && abs((370 - tagged.maxX) - between / 2) < 0.5, "\(posts) \(tagged)")
    }

    @Test func inksThatFitShareTheRoomLeftEqually() {
        let inks: [CGFloat] = [40, 200, 40]
        let widths = UnderlineTabRow.tabWidths(inks, fits: true, in: 370)
        #expect(abs(widths.reduce(0, +) - 370) < 0.01, "the tabs don't span the column")
        let extras = zip(widths, inks).map { $0 - $1 }
        #expect(Set(extras.map { ($0 * 100).rounded() }).count == 1, "the room left is not shared equally")
    }

    @Test func inksThatDontFitKeepTheirWidthsAndTheFixedGap() {
        #expect(!UnderlineTabRow.fits(folded: [120, 120, 120, 120], unfolded: [120, 120, 120, 120], in: 370))
        let widths = UnderlineTabRow.tabWidths([120, 120, 120, 120], fits: false, in: 370)
        #expect(widths.allSatisfy { $0 == 120 + UnderlineTabRow.labelGap })
    }

    /// The fit is judged with the WIDEST title out, whichever is selected,
    /// so a swipe never flips the row between spreading and scrolling.
    @Test func theFitIsJudgedOnTheWidestTitle() {
        let folded: [CGFloat] = [20, 20, 20, 20]
        let unfolded: [CGFloat] = [60, 20 + 150, 60, 60]
        // 80 + 150 + 3 × 24 = 302.
        #expect(UnderlineTabRow.fits(folded: folded, unfolded: unfolded, in: 302))
        #expect(!UnderlineTabRow.fits(folded: folded, unfolded: unfolded, in: 300))
    }

    @Test func oneTabStillMakesARow() {
        let row = row(["Posts"])
        #expect(row.debugTabs.count == 1 && !row.debugScrolls)
        #expect(abs(row.debugInkInRow(at: 0).midX - 370 / 2) < 0.5, "one tab is not centred in the column")
        row.setProgress(0)
        #expect(row.debugIndicatorFrame.width > 0, "one tab draws no line under its label")
    }

    @Test func aLongLabelIsNeverCut() {
        let long = "A much longer translated label"
        let row = row(["Posts", long, "Saved"])
        let width = ceil((long as NSString).size(withAttributes: [
            .font: UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold),
        ]).width)
        #expect(abs(row.debugInkInRow(at: 1).width - width) < 0.5)
    }

    // MARK: - The scroll

    @Test func aTabInViewMovesNothing() {
        let row = row()
        let before = row.debugOffset
        row.setProgress(1)
        #expect(abs(row.debugOffset - before) < 0.5, "the row moved for a tab in view")
    }

    @Test func aTabPartlyHiddenIsBroughtInJustEnough() {
        let row = row()
        row.setProgress(6)
        let ink = row.debugInkInRow(at: 6)
        // The least move: the last label's end on the far page margin.
        #expect(abs(ink.maxX - 370) < 0.5, "the last tab is not brought in just enough: \(ink)")
        row.setProgress(0)
        #expect(abs(row.debugInkInRow(at: 0).minX) < 0.5, "the first tab is not back on the margin")
    }

    /// The owner's recording (2026-12-04): the line ran off the screen and
    /// the row caught up only once the page landed. The row now moves with
    /// the swipe, and the tab arrives as its page does.
    @Test func aSwipeMovesTheRowWithThePagesAndTheLineStaysOnScreen() {
        let row = row()
        row.setProgress(5)
        let start = row.debugOffset
        // Toward the last tab, hidden past the far margin.
        #expect(row.debugInkInRow(at: 6).maxX > 370, "the last tab is already in view")
        var offsets: [CGFloat] = []
        for step in 1...10 {
            row.setProgress(5 + CGFloat(step) / 10)
            offsets.append(row.debugOffset)
            let line = row.debugIndicatorFrame
            let lineInRow = line.offsetBy(dx: -row.debugOffset - Self.margin, dy: 0)
            #expect(lineInRow.maxX <= 370 + Self.margin + 0.5, "the line ran off the screen at \(step)")
        }
        #expect(offsets.first! > start && zip(offsets, offsets.dropFirst()).allSatisfy { $0 <= $1 }, "\(offsets)")
        #expect(abs(row.debugInkInRow(at: 6).maxX - 370) < 0.5, "the tab did not arrive with its page")
    }

    @Test func aSwipeBetweenTwoTabsInViewMovesNothing() {
        let row = row()
        let start = row.debugOffset
        row.setProgress(0.5)
        row.setProgress(1)
        #expect(abs(row.debugOffset - start) < 0.5)
    }

    /// A tap flies the line to the tab while the pages slide: their progress
    /// is not followed until they land, so the line never goes back.
    @Test func aTapFliesTheLineAndIgnoresThePagesUntilTheyLand() {
        let row = row()
        row.debugTap(3)
        #expect(row.debugAwaitsTapLanding && row.selectedIndex == 3)
        let ink = row.debugInkFrame(at: 3)
        row.setProgress(1.4)
        #expect(row.selectedIndex == 3, "the pages' slide pulled the selection back")
        #expect(abs(row.debugIndicatorFrame.midX - ink.midX) < 0.5, "the line went back to travel again")
        row.setProgress(3)
        #expect(!row.debugAwaitsTapLanding)
        row.setProgress(2.5)
        #expect(abs(row.debugIndicatorFrame.midX - ink.midX) > 1, "a swipe after the landing is not followed")
    }

    @Test func theLeastMoveKeepsWithinTheRange() {
        let range: ClosedRange<CGFloat> = -4...300
        let ink = CGRect(x: 500, y: 0, width: 60, height: 44)
        #expect(UnderlineTabRow.offsetShowing(ink, from: 0, width: 402, margin: 16, range: range) == 174)
        #expect(UnderlineTabRow.offsetShowing(ink, from: 200, width: 402, margin: 16, range: range) == 200)
        let first = CGRect(x: 12, y: 0, width: 40, height: 44)
        #expect(UnderlineTabRow.offsetShowing(first, from: 200, width: 402, margin: 16, range: range) == -4)
    }

    // MARK: - The indicator

    @Test func theLineIsAsWideAsTheSelectedLabelAndFollowsTheProgress() {
        let row = row()
        row.setProgress(0)
        let first = row.debugInkFrame(at: 0), second = row.debugInkFrame(at: 1)
        #expect(abs(row.debugIndicatorFrame.width - first.width) < 0.5, "the line is not the label's width")
        #expect(abs(row.debugIndicatorFrame.midX - first.midX) < 0.5)
        #expect(row.debugIndicatorFrame.height == UnderlineTabRow.indicatorHeight)
        row.setProgress(0.5)
        #expect(abs(row.debugIndicatorFrame.midX - (first.midX + second.midX) / 2) < 0.5, "the line does not follow the swipe")
        row.setProgress(1)
        #expect(abs(row.debugIndicatorFrame.width - second.width) < 0.5)
    }

    // MARK: - Taps and VoiceOver

    @Test func aTapSelectsAnotherTabAndATapOnTheSelectedReselects() {
        let row = row()
        var changes = 0, reselected: [Int] = []
        row.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        row.onReselect = { reselected.append($0) }
        row.debugTap(2)
        #expect(changes == 1 && row.selectedIndex == 2)
        row.select(2)
        row.debugTap(2)
        #expect(reselected == [2] && changes == 1)
    }

    /// The control event a finger sends: a plain `UIControl` never sends
    /// `.primaryActionTriggered`, which left the tabs dead on the device
    /// (the owner, 2026-12-04).
    @Test func aFingersTouchUpSelectsTheTab() {
        let row = row()
        var changes = 0
        row.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        row.debugTabs[3].sendActions(for: .touchUpInside)
        #expect(changes == 1 && row.selectedIndex == 3)
    }

    @Test func voiceOverReadsATabBar() {
        let row = row()
        row.select(1)
        #expect(row.debugTabs.first?.superview?.accessibilityTraits.contains(.tabBar) == true, "the tabs are no tab bar")
        #expect(row.debugTabs[1].accessibilityTraits.contains(.selected))
        #expect(!row.debugTabs[0].accessibilityTraits.contains(.selected))
        #expect(row.debugTabs[1].accessibilityLabel == "Channels")
    }

    @Test func theHairlineReachesTheScreensEdges() throws {
        let row = row()
        let hairline = try #require(row.subviews.first { $0.backgroundColor == .separator })
        #expect(hairline.frame.minX == -Self.margin && hairline.frame.width == 370 + 2 * Self.margin)
        #expect(abs(hairline.frame.maxY - 44) < 0.01)
    }
}
