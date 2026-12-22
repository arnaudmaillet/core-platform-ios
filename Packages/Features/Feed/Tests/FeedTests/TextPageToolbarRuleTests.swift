import CoreGraphics
import Testing
@testable import Feed

/// **What a text page's toolbar says of its comments,
/// `[↑↓] [ Add a comment… ] [💬 12]` (#2844, #3090).** The arrow follows where
/// the reader is, the read item counts what is left, and an append lands on
/// the first new comment. Pure (`TextPageToolbarRule`).
@MainActor
struct TextPageToolbarRuleTests {
    // MARK: - The arrow

    /// Not usable while everything fits — nothing to scroll — and so out of
    /// the bar (#3020).
    @Test func theArrowIsGreyedWhileEverythingFits() {
        let fits = TextPageToolbarRule.arrow(offset: -100, top: -100, tail: -100, locked: false)
        #expect(fits.arrow == .down && !fits.enabled)
    }

    /// ⚠️ ↓ IN THE UPPER PART, ↑ ONCE DOWN: Popular opens at its top (↓ to
    /// the end of what is loaded); Recent rests at its end (↑ to the oldest).
    @Test func theArrowFollowsWhereTheReaderIs() {
        let top: CGFloat = -100, tail: CGFloat = 900
        func arrow(_ offset: CGFloat) -> TextPageToolbarState.Arrow? {
            let read = TextPageToolbarRule.arrow(offset: offset, top: top, tail: tail, locked: false)
            return read.enabled ? read.arrow : nil
        }
        #expect(arrow(top) == .down)
        #expect(arrow(350) == .down)
        #expect(arrow(450) == .up)
        #expect(arrow(tail) == .up)
        // Past either end (a bounce), it holds.
        #expect(TextPageToolbarRule.arrow(offset: top - 40, top: top, tail: tail, locked: false).arrow == .down)
        #expect(TextPageToolbarRule.arrow(offset: tail + 40, top: top, tail: tail, locked: false).arrow == .up)
    }

    // MARK: - The read item's count

    /// The post's count less what the list shows.
    @Test func theReadItemCountsWhatIsLeft() {
        let first = TextPageToolbarRule.more(total: 50, shown: 9, hasMore: true)
        #expect(first.count == 41 && first.enabled)
        #expect(TextPageToolbarRule.more(total: 10, shown: 9, hasMore: true).count == 1)
    }

    /// All loaded: none left, and the item is out of the bar.
    @Test func allLoadedLeavesNothingToRead() {
        for total in [nil, 50, 0] as [Int64?] {
            let more = TextPageToolbarRule.more(total: total, shown: 50, hasMore: false)
            #expect(more.count == 0 && !more.enabled)
        }
        var state = TextPageToolbarState.resting
        state.moreCount = 0
        #expect(!state.showsMore)
        // The page its tap asked for still on its way: it stays, with its loader.
        state.moreBusy = true
        #expect(state.showsMore)
    }

    /// While the count is unknown — or behind what is shown — the glyph alone.
    @Test func anUnknownCountIsTheGlyphAlone() {
        for total in [nil, 9] as [Int64?] {
            let more = TextPageToolbarRule.more(total: total, shown: 9, hasMore: true)
            #expect(more.count == nil && more.enabled)
        }
    }

    /// About ten threads a tap, set in one place.
    @Test func aTapLoadsAboutTenThreads() {
        #expect(TextPageToolbarRule.threadsPerLoad == 10)
    }

    // MARK: - The landing

    /// ⚠️ AN APPEND LANDS ON THE FIRST NEW COMMENT: its top just under the
    /// stream's top edge — never past the list's end, never above its top.
    @Test func anAppendLandsOnTheFirstNewComment() {
        // The new row at 1200 in content, the stream's top edge 100 pt down.
        #expect(TextPageToolbarRule.landingOffset(rowMinY: 1200, topInset: 100, tail: 3000, breath: 8) == 1092)
        // Near the end: the list stops at its tail.
        #expect(TextPageToolbarRule.landingOffset(rowMinY: 2900, topInset: 100, tail: 2500, breath: 8) == 2500)
        // A row already under the top: the list's top at most.
        #expect(TextPageToolbarRule.landingOffset(rowMinY: 0, topInset: 100, tail: 2500, breath: 8) == -100)
    }

    // MARK: - The jump in the bar (#3020)

    /// ⚠️ THE JUMP IS IN THE BAR EXACTLY WHEN IT CAN BE USED (#3020, the owner
    /// 2026-12-18, reversing #2844's greyed jump): the list unlocked AND
    /// taller than its room; never while locked, never when it all fits —
    /// and scrolling never changes the answer.
    @Test func theJumpIsInTheBarExactlyWhenUnlockedAndTallerThanItsRoom() {
        for locked in [false, true] {
            for (tail, fits) in [(CGFloat(-100), true), (900, false)] {
                for offset in [CGFloat(-100), 300, 900] {
                    let read = TextPageToolbarRule.arrow(offset: offset, top: -100, tail: tail, locked: locked)
                    var state = TextPageToolbarState.resting
                    state.arrowEnabled = read.enabled
                    #expect(SnapPageToolbar.showsJump(state) == (!locked && !fits),
                            "locked \(locked), fits \(fits), at \(offset)")
                }
            }
        }
    }
}
