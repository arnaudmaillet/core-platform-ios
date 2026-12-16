import Testing
import UIKit
@testable import DesignSystem

/// The profile's selector with glyphs (#2953, the owner 2026-12-15, X's
/// profile): each tab its glyph, the selected one its title too; equal
/// spacing when they fit, a scroll when not; the titles folding and
/// unfolding in step with the pages; the line under the selected glyph and
/// title; every tab's full title to VoiceOver.
@MainActor
struct UnderlineTabGlyphTests {
    /// Someone else's profile: Posts, Channels, Reposts, Tagged.
    private static let fourTabs: [SelectorTab] = [
        SelectorTab(title: "Posts", symbol: .postsGrid),
        SelectorTab(title: "Channels", symbol: .megaphone),
        SelectorTab(title: "Reposts", symbol: .repost),
        SelectorTab(title: "Tagged", symbol: .tag),
    ]
    /// The own profile and the many-tabs demo's six more.
    private static let manyTabs: [SelectorTab] = fourTabs + [
        SelectorTab(title: "Saved", symbol: .save),
        SelectorTab(title: "History", symbol: .activity),
        SelectorTab(title: "Liked", symbol: .like),
    ] + (1...6).map { SelectorTab(title: "Demo \($0)", symbol: .gallery) }
    private static let margin: CGFloat = 16

    private func row(_ tabs: [SelectorTab] = fourTabs, width: CGFloat = 370) -> UnderlineTabRow {
        let row = UnderlineTabRow(tabs: tabs)
        row.screenMargin = Self.margin
        row.frame = CGRect(x: 0, y: 0, width: width, height: 44)
        row.layoutIfNeeded()
        return row
    }

    private func titleWidth(_ title: String) -> CGFloat {
        ceil((title as NSString).size(withAttributes: [
            .font: UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold),
        ]).width)
    }

    // MARK: - Glyphs and the selected title

    @Test func onlyTheSelectedTabShowsItsTitle() {
        let row = row()
        #expect(row.debugTitleShare(at: 0) == 1)
        #expect((1..<4).allSatisfy { row.debugTitleShare(at: $0) == 0 })
        let posts = row.debugInkInRow(at: 0), channels = row.debugInkInRow(at: 1)
        // The selected ink: its glyph, the gap and its whole title, never cut.
        #expect(abs(posts.width - (channels.width + UnderlineTabRow.iconTitleGap + titleWidth("Posts"))) < 0.5, "\(posts) \(channels)")
        #expect(channels.width > 10 && channels.width < 40, "a folded tab is its glyph: \(channels)")
    }

    @Test func theGlyphIsAnOutlineAtRestAndAFillWhenSelected() throws {
        let row = row()
        row.select(2)
        let selected = try #require(row.debugGlyph(at: 2))
        let other = try #require(row.debugGlyph(at: 0))
        #expect(selected.isFill && selected.image != nil)
        #expect(!other.isFill && other.image != nil)
    }

    @Test func aTitleOnlyTabKeepsItsTitle() {
        let row = row([SelectorTab(title: "Posts", symbol: .postsGrid), SelectorTab(title: "Places")])
        #expect(row.debugGlyph(at: 1) == nil)
        #expect(abs(row.debugInkInRow(at: 1).width - titleWidth("Places")) < 0.5, "the title-only tab lost its title")
    }

    // MARK: - Spread or scroll

    /// 3–6 tabs fit the column: the same air between every two, half of it
    /// at both ends, the selected tab wider than the others.
    @Test(arguments: [3, 4, 6])
    func tabsThatFitAreSpreadWithEqualSpacing(_ count: Int) {
        let row = row(Array(Self.manyTabs.prefix(count)))
        #expect(!row.debugScrolls, "\(count) tabs scroll")
        let inks = (0..<count).map { row.debugInkInRow(at: $0) }
        let gaps = zip(inks, inks.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps.allSatisfy { abs($0 - gaps[0]) < 0.5 }, "unequal spacing: \(gaps)")
        #expect(gaps[0] >= UnderlineTabRow.labelGap - 0.5, "the spread leaves less than the gap: \(gaps)")
        #expect(abs(inks[0].minX - gaps[0] / 2) < 0.5 && abs(370 - inks[count - 1].maxX - gaps[0] / 2) < 0.5)
        #expect(inks[0].width > inks[1].width + 10, "the selected tab is no wider")
    }

    /// The own profile and the demo's pages (13 tabs): a scroll, each tab at
    /// its own width with the fixed gap, the selection brought in just enough.
    @Test func tabsThatDontFitScrollWithTheFixedGap() {
        let row = row(Self.manyTabs)
        #expect(row.debugScrolls)
        let inks = (0..<Self.manyTabs.count).map { row.debugInkInRow(at: $0) }
        let gaps = zip(inks, inks.dropFirst()).map { $1.minX - $0.maxX }
        #expect(gaps.allSatisfy { abs($0 - UnderlineTabRow.labelGap) < 0.01 }, "\(gaps)")
        #expect(abs(inks[0].minX) < 0.01, "the first tab is off the margin")
        row.setProgress(12)
        #expect(abs(row.debugInkInRow(at: 12).maxX - 370) < 0.5, "the last tab is not brought in just enough")
    }

    // MARK: - The swipe

    /// The titles fold and unfold in step with the pager: the leaving tab's
    /// share is what is left of the page, the arriving tab's what is crossed.
    @Test func theTitlesFoldAndUnfoldInStepWithThePages() {
        let row = row()
        for step in 0...10 {
            let progress = CGFloat(step) / 10
            row.setProgress(progress)
            #expect(abs(row.debugTitleShare(at: 0) - (1 - progress)) < 0.001, "Posts at \(progress)")
            #expect(abs(row.debugTitleShare(at: 1) - progress) < 0.001, "Channels at \(progress)")
            #expect(row.debugTitleShare(at: 2) == 0 && row.debugTitleShare(at: 3) == 0)
        }
        #expect(row.debugTitleShare(at: 1) == 1 && row.selectedIndex == 1)
    }

    /// The neighbours slide to make room, a little every step, and never
    /// jump; the row stays spread.
    @Test func theNeighboursSlideAndNothingJumps() {
        let row = row()
        var previous = (0..<4).map { row.debugInkInRow(at: $0) }
        for step in 1...20 {
            row.setProgress(CGFloat(step) / 20)
            let inks = (0..<4).map { row.debugInkInRow(at: $0) }
            for (index, ink) in inks.enumerated() {
                let move = abs(ink.midX - previous[index].midX)
                #expect(move < 8, "tab \(index) jumped \(move) pt at step \(step)")
            }
            #expect(!row.debugScrolls, "the swipe flipped the row to a scroll at step \(step)")
            previous = inks
        }
    }

    /// The line sits under the selected glyph AND title, and follows the
    /// progress between two tabs.
    @Test func theLineIsUnderTheGlyphAndTitleAndFollowsTheProgress() {
        let row = row()
        row.setProgress(0)
        let ink = row.debugInkFrame(at: 0)
        #expect(abs(row.debugIndicatorFrame.minX - ink.minX) < 0.5 && abs(row.debugIndicatorFrame.width - ink.width) < 0.5)
        row.setProgress(0.5)
        let leaving = row.debugInkFrame(at: 0), arriving = row.debugInkFrame(at: 1)
        #expect(abs(row.debugIndicatorFrame.midX - (leaving.midX + arriving.midX) / 2) < 0.5)
        row.setProgress(1)
        let channels = row.debugInkFrame(at: 1)
        #expect(abs(row.debugIndicatorFrame.width - channels.width) < 0.5, "the line is not under Channels' glyph and title")
    }

    /// A tap is one move of the same kind while the pages slide: the row
    /// flies there, folding and unfolding on the way, and the pages'
    /// progress is not followed until it lands.
    @Test func aTapFoldsAndUnfoldsInOneMove() {
        let row = row()
        row.tapFlies = { true }
        var changes = 0
        row.addAction(UIAction { _ in changes += 1 }, for: .valueChanged)
        row.debugTap(2)
        #expect(changes == 1 && row.selectedIndex == 2 && row.debugIsFlying)
        #expect(row.debugTitleShare(at: 0) == 1, "the tap jumped before its move")
        row.debugAdvanceFlight(by: UnderlineTabRow.flightDuration / 2)
        // Half way from Posts to Tagged's left neighbour: Channels is out.
        #expect(abs(row.debugTitleShare(at: 1) - 1) < 0.001, "half way, Channels' title is not out")
        row.setProgress(0.6)
        #expect(row.debugTitleShare(at: 0) == 0, "the pages' slide pulled the row back")
        row.debugAdvanceFlight(by: UnderlineTabRow.flightDuration)
        #expect(!row.debugIsFlying && row.debugTitleShare(at: 2) == 1 && row.debugTitleShare(at: 1) == 0)
    }

    // MARK: - VoiceOver

    /// Every tab reads its full title, folded or not ("Channels, tab, 2 of 4").
    @Test func voiceOverReadsEveryTabsFullTitle() {
        let row = row()
        #expect(row.debugTabs.map(\.accessibilityLabel) == Self.fourTabs.map(\.title))
        #expect(row.debugTabs.first?.superview?.accessibilityTraits.contains(.tabBar) == true)
        #expect(row.debugTabs[0].accessibilityTraits.contains(.selected))
        #expect(!row.debugTabs[1].accessibilityTraits.contains(.selected))
    }
}
