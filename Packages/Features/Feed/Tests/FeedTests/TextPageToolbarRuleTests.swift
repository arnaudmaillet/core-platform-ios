import CoreGraphics
import CoreModels
import Testing
import UIKit
@testable import Feed

/// **A text page's toolbar, `[↑↓] [══ load more comments ══] [💬]` (#2844).**
/// The arrow follows where the reader is, the centre says what is left, and
/// an append lands on the first new comment. Pure (`TextPageToolbarRule`).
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

    // MARK: - The centre's words

    /// The first page: "41 more comments", the post's count less what shows.
    @Test func theFirstPageSaysHowManyMore() {
        let first = TextPageToolbarRule.moreTitle(total: 50, shown: 9, hasMore: true, hasLoadedMore: false)
        #expect(first.title == "41 more comments" && first.enabled)
        #expect(TextPageToolbarRule.moreTitle(total: 10, shown: 9, hasMore: true, hasLoadedMore: false).title == "1 more comment")
    }

    /// After a load: "Load more · 31 left".
    @Test func afterALoadItSaysWhatIsLeft() {
        let after = TextPageToolbarRule.moreTitle(total: 50, shown: 19, hasMore: true, hasLoadedMore: true)
        #expect(after.title == "Load more · 31 left" && after.enabled)
    }

    /// All loaded: "All 50 comments", plain and greyed.
    @Test func allLoadedIsGreyed() {
        let all = TextPageToolbarRule.moreTitle(total: 50, shown: 50, hasMore: false, hasLoadedMore: true)
        #expect(all.title == "All 50 comments" && !all.enabled)
        #expect(TextPageToolbarRule.moreTitle(total: nil, shown: 7, hasMore: false, hasLoadedMore: false).title == "All 7 comments")
        #expect(TextPageToolbarRule.moreTitle(total: 1, shown: 1, hasMore: false, hasLoadedMore: false).title == "1 comment")
        #expect(TextPageToolbarRule.moreTitle(total: 0, shown: 0, hasMore: false, hasLoadedMore: false).title == "No comments")
    }

    /// While the count is unknown — or behind what is shown — "More comments".
    @Test func anUnknownCountSaysMoreComments() {
        #expect(TextPageToolbarRule.moreTitle(total: nil, shown: 9, hasMore: true, hasLoadedMore: false).title == "More comments")
        #expect(TextPageToolbarRule.moreTitle(total: 9, shown: 9, hasMore: true, hasLoadedMore: true).title == "More comments")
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

    // MARK: - 💬's hold

    /// The hold over the 💬 begins only over the bar's trailing bubble,
    /// mirrored right to left.
    @Test func theHoldBeginsOnlyOverTheTrailingBubble() {
        let width: CGFloat = 402, margin: CGFloat = 16
        #expect(SnapTextPageToolbar.isOnTrailingBubble(x: 380, width: width, margin: margin, rightToLeft: false))
        #expect(!SnapTextPageToolbar.isOnTrailingBubble(x: 200, width: width, margin: margin, rightToLeft: false))
        #expect(SnapTextPageToolbar.isOnTrailingBubble(x: 20, width: width, margin: margin, rightToLeft: true))
        #expect(!SnapTextPageToolbar.isOnTrailingBubble(x: 380, width: width, margin: margin, rightToLeft: true))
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
                    #expect(SnapTextPageToolbar.showsJump(state) == (!locked && !fits),
                            "locked \(locked), fits \(fits), at \(offset)")
                }
            }
        }
    }

    /// A text page's toolbar as its page stands, with the page stood in.
    @MainActor private final class Page: UIViewController, SnapTextPageToolbarHost {
        var state = TextPageToolbarState(
            arrow: .down, arrowEnabled: false, moreTitle: "40 more comments", moreEnabled: true, moreBusy: false
        )
        var runChanges = 0
        func textPagePanel(for id: PostID) -> PostDetailViewController? { nil }
        func standInToolbarState(for id: PostID) -> TextPageToolbarState? { state }
        func textPageToolbarRunChanged() { runChanges += 1 }
    }

    /// `[ N more comments ] [💬]` while locked; the jump comes once what a
    /// tap loaded is in (never while the centre's loader runs), the run
    /// handed over once, the staying items the same instances (R3); a ↓ ↔ ↑
    /// is a change in place; an arrival on another post takes it away.
    @Test func theJumpComesAndGoesWithTheSameItems() throws {
        let page = Page()
        let toolbar = SnapTextPageToolbar(host: page)
        let ids = { (items: [UIBarButtonItem]) in items.compactMap(\.identifier) }
        let jump = SnapTextPageToolbar.ID.jump, more = SnapTextPageToolbar.ID.more, comment = SnapTextPageToolbar.ID.comment
        let opened = toolbar.items(for: PostID("p1"))
        #expect(ids(opened) == [more, comment], "a locked page shows the jump: \(ids(opened))")

        // The tap: unlocked, the loader running — nothing moves yet.
        page.state.moreBusy = true
        page.state.arrowEnabled = true
        toolbar.refresh(for: PostID("p1"))
        #expect(page.runChanges == 0 && !toolbar.showsJump, "the jump came while the loader ran")

        // The comments are in and the list scrolls: the jump comes, once.
        page.state.moreBusy = false
        toolbar.refresh(for: PostID("p1"))
        #expect(page.runChanges == 1 && toolbar.showsJump)
        let loaded = toolbar.items(for: PostID("p1"))
        #expect(ids(loaded) == [jump, more, comment], "\(ids(loaded))")
        let staying = { (items: [UIBarButtonItem]) in items.filter { $0.identifier == more || $0.identifier == comment } }
        #expect(zip(staying(opened), staying(loaded)).allSatisfy { $0 === $1 }, "the staying items were made again")
        let jumpItem = try #require(loaded.first)
        #expect(jumpItem.isEnabled, "the jump is in the bar greyed")

        // Scrolled down: ↑, in place — no new run.
        page.state.arrow = .up
        toolbar.refresh(for: PostID("p1"))
        #expect(page.runChanges == 1 && toolbar.items(for: PostID("p1")).first === jumpItem)

        // The next post, locked again: the jump goes.
        page.state = Page().state
        let next = toolbar.items(for: PostID("p2"))
        #expect(ids(next) == [more, comment] && !toolbar.showsJump, "\(ids(next))")
    }
}
