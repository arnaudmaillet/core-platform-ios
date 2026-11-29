import Testing
import UIKit
@testable import DesignSystem

/// The navigation bar's leading selector (#2337): the room the bar leaves it,
/// all of it (#2601), its titles filling it, 15pt or 13pt, a scroll past
/// that, never less than one bubble — and an item re-minted under one
/// identifier when its width moves.
@MainActor
struct BarSelectorItemTests {
    private func strip() -> PagedTabBar {
        PagedTabBar(titles: ["Chats", "Requests", "Suggestions"], style: .navigationTitle)
    }

    // MARK: - The budget (the August arithmetic)

    /// The bell alone, iOS 26's numbers (not probed): 286pt on a 402pt bar
    /// and 259 on an iPhone SE — 16pt margins, a 48pt bubble and 12pt for
    /// the bell, August's 24pt kept at the trailing end.
    @Test func theBellAloneLeavesRoomWithTheTrailingReserve() {
        #expect(BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 24).room == 286)
        #expect(BarSelectorBudget(barWidth: 375, leadingWidths: [44], interGroupGap: 24).room == 259)
        #expect(BarSelectorBudget(barWidth: 402, interGroupGap: 24).room == 346,
                "nothing to lead: the margins and the reserve")
    }

    /// The bell alone on iOS 27 (#2601, the edge probe): UIKit keeps the
    /// leading spacing past its margin with nothing trailing, and the budget
    /// that and `edgeSafety` — 296pt on a 402pt bar, 269 on an iPhone SE —
    /// and the bar's width is spent exactly: margin, bell, gap, selector,
    /// gap, margin.
    @Test(arguments: [CGFloat(402), 375, 440])
    func nothingTrailingKeepsTheLeadingSpacingPastTheMargin(barWidth: CGFloat) {
        let budget = BarSelectorBudget(barWidth: barWidth, leadingWidths: [44], interGroupGap: 12)
        #expect(budget.trailingGap == BarSelectorBudget.leadingGap + BarSelectorBudget.edgeSafety)
        #expect(budget.correctsLead)
        let margin = BarSelectorBudget.margin(forBarWidth: barWidth)
        #expect(budget.selectorStart == margin + BarSelectorBudget.platter + BarSelectorBudget.leadingGap)
        let spent = budget.selectorStart + budget.room + budget.trailingGap + margin
        #expect(abs(spent - barWidth) < 0.01, "\(spent) of \(barWidth)")
        if barWidth == 402 { #expect(budget.room == 296) }
        if barWidth == 375 { #expect(budget.room == 269) }
        // Not with a trailing group, nor without a lead, nor on iOS 26.
        #expect(!BarSelectorBudget(barWidth: barWidth, leadingWidths: [44], trailingWidths: [44], interGroupGap: 12)
            .correctsLead)
        #expect(!BarSelectorBudget(barWidth: barWidth, interGroupGap: 12).correctsLead)
        #expect(!BarSelectorBudget(barWidth: barWidth, leadingWidths: [44], interGroupGap: 24).correctsLead)
    }

    /// A trailing group shares one pill: 44, then +27 per item, and iOS 26's
    /// 24pt between the two groups.
    @Test func aTrailingGroupIsChargedAsOnePill() {
        // ⚠️ The expected rooms are stated as typed constants, compared with a
        // tolerance: an arithmetic chain of literals inside `#expect`
        // compared unequal on CI ("246.0" against "246").
        let one = BarSelectorBudget(barWidth: 402, leadingWidths: [44], trailingWidths: [44], interGroupGap: 24)
        let oneRoom: CGFloat = 238 // 402 − 32 − 60 − 48 − 24
        #expect(abs(one.room - oneRoom) < 0.01, "\(one.room)")
        let two = BarSelectorBudget(barWidth: 402, leadingWidths: [44], trailingWidths: [44, 44], interGroupGap: 24)
        let twoRoom: CGFloat = 163 // 402 − 32 − 60 − (48 + 27 + 48) − 24
        #expect(abs(two.room - twoRoom) < 0.01, "\(two.room)")
        // A glyph narrower than a platter still takes one.
        #expect(BarSelectorBudget(barWidth: 402, leadingWidths: [20], interGroupGap: 24).room == 286)
    }

    /// #2577: where UIKit lets the selector run to the leading spacing before
    /// the trailing group (iOS 27, the probe), the budget leaves the SAME gap
    /// on each side of it — and the bar's width is spent exactly: margin,
    /// bell, gap, selector, gap, compose, margin.
    @Test(arguments: [CGFloat(402), 375, 440])
    func theBudgetLeavesTheSameGapOnEachSideOfTheSelector(barWidth: CGFloat) {
        let budget = BarSelectorBudget(
            barWidth: barWidth, leadingWidths: [44], trailingWidths: [44],
            interGroupGap: BarSelectorBudget.leadingGap
        )
        #expect(budget.balancesGaps)
        #expect(budget.trailingGap == BarSelectorBudget.leadingGap)
        let spent = BarSelectorBudget.margin(forBarWidth: barWidth) * 2 + BarSelectorBudget.platter * 2
            + BarSelectorBudget.leadingGap + budget.room + budget.trailingGap
        #expect(abs(spent - barWidth) < 0.01, "\(spent) of \(barWidth)")
    }

    /// The bar's margins (#2591, probed): 16pt a side on the 375 and 402pt
    /// phones, 20pt from 414pt up (the owner's 440pt iPhone).
    @Test func theMarginsFollowTheBarsWidth() {
        #expect(BarSelectorBudget.margin(forBarWidth: 375) == 16)
        #expect(BarSelectorBudget.margin(forBarWidth: 402) == 16)
        #expect(BarSelectorBudget.margin(forBarWidth: 414) == 20)
        #expect(BarSelectorBudget.margin(forBarWidth: 440) == 20)
        let narrow = BarSelectorBudget(barWidth: 402, leadingWidths: [44], trailingWidths: [80])
        let wide = BarSelectorBudget(barWidth: 440, leadingWidths: [44], trailingWidths: [80])
        #expect(abs(wide.room - narrow.room - (38 - 8)) < 0.01, "the wide bar's room: \(wide.room) vs \(narrow.room)")
    }

    /// iOS 26 keeps 24pt before the trailing group (not measured locally):
    /// no balance there, which would sweep the group into a `•••`. Nor
    /// without a bell or a trailing group: there is no second gap.
    @Test func noBalanceWhereUIKitKeepsMoreThanTheLeadingSpacing() {
        #expect(!BarSelectorBudget(barWidth: 402, leadingWidths: [44], trailingWidths: [44], interGroupGap: 24)
            .balancesGaps)
        #expect(!BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 12).balancesGaps)
        #expect(!BarSelectorBudget(barWidth: 402, trailingWidths: [44], interGroupGap: 12).balancesGaps)
        // Without a trailing group the bar's own reserve applies: the
        // leading spacing and a safety on iOS 27 (#2601), August's on iOS 26.
        #expect(BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 12).trailingGap
            == BarSelectorBudget.leadingGap + BarSelectorBudget.edgeSafety)
        #expect(BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 24).trailingGap
            == BarSelectorBudget.trailingReserve)
    }

    /// A titled trailing item (the profile's Select, #2475) is charged its
    /// word and a bubble's inset each side, never less than a platter; a
    /// glyph its bubble.
    @Test func aTitledItemIsChargedItsWord() {
        let select = UIBarButtonItem(title: "Select", primaryAction: nil)
        let width = BarSelectorBudget.width(of: select)
        #expect(width > BarSelectorBudget.platter, "Select charged \(width), a glyph's bubble")
        let ok = UIBarButtonItem(title: "OK", primaryAction: nil)
        #expect(BarSelectorBudget.width(of: ok) >= BarSelectorBudget.platter)
        let glyph = UIBarButtonItem(image: UIImage(systemName: "pencil"), primaryAction: nil)
        #expect(BarSelectorBudget.width(of: glyph) == BarSelectorBudget.platter)
    }

    /// A strip back from another home (the profile's header, #2475) comes
    /// into the bar dressed for it again, in a fresh item under the same
    /// identifier.
    @Test func aStripEnteringTheBarIsDressedAgainInAFreshItem() {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let first = selector.item
        bar.hosting = .container
        bar.fillsWidth = true
        bar.fillsCeiling = false
        let host = UIView()
        host.addSubview(bar)
        selector.enterBar()
        #expect(bar.superview == nil, "the strip stayed in its other home")
        #expect(bar.hosting == .platter && !bar.fillsWidth && bar.fillsCeiling)
        #expect(selector.item !== first && selector.item.identifier == "test.selector")
        #expect(selector.item.customView === bar)
    }

    /// The ceiling leaves the platter's ring out, and never falls below one
    /// bubble — demanding more than the bar has is how a group becomes `•••`.
    @Test func theCeilingNeverFallsBelowABubble() {
        let roomy = BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 24)
        #expect(roomy.selectorCeiling(bubble: 44, ring: 4) == 278)
        let cramped = BarSelectorBudget(barWidth: 160, leadingWidths: [44], trailingWidths: [44, 44])
        #expect(cramped.selectorCeiling(bubble: 44, ring: 4) == 44)
    }

    /// A balance measured under one budget holds under a close one — the
    /// bell's glyph swapped for its badged variant, a point wider — and not
    /// under a new text size (the bell 48 → 88pt) or a new bar width.
    @Test func aBalanceHoldsOnlyWhileTheBudgetStaysClose() {
        let measured = BarSelectorBudget(barWidth: 402, leadingWidths: [48], trailingWidths: [48])
        #expect(measured.isClose(to: BarSelectorBudget(barWidth: 402, leadingWidths: [49], trailingWidths: [48])))
        #expect(!measured.isClose(to: BarSelectorBudget(barWidth: 402, leadingWidths: [88], trailingWidths: [48])))
        #expect(!measured.isClose(to: BarSelectorBudget(barWidth: 375, leadingWidths: [48], trailingWidths: [48])))
        #expect(!measured.isClose(to: BarSelectorBudget(barWidth: 402, leadingWidths: [48])))
    }

    // MARK: - The strip

    /// 13pt is narrower than 15pt, measured without switching.
    @Test func compactTitlesAreNarrower() {
        let bar = strip()
        bar.setBadge(43, at: 0)
        bar.setBadge(6, at: 1)
        let regular = bar.preferredWidth(at: .regular)
        let compact = bar.preferredWidth(at: .compact)
        #expect(compact < regular)
        #expect(bar.titleSize == .regular, "measuring switched the titles")
        #expect(abs(bar.intrinsicContentSize.width - regular) < 0.5)
        bar.titleSize = .compact
        #expect(abs(bar.intrinsicContentSize.width - compact) < 0.5)
    }

    /// A ceiling caps the stated width; the strip scrolls under it.
    @Test func aCeilingCapsTheStatedWidth() {
        let bar = strip()
        let wanted = bar.intrinsicContentSize.width
        bar.widthCeiling = 120
        #expect(bar.intrinsicContentSize.width == 120)
        bar.widthCeiling = nil
        #expect(bar.intrinsicContentSize.width == wanted)
    }

    // MARK: - The item

    /// 15pt when the titles fit, 13pt when only 13pt fits, and past that the
    /// ceiling: the strip scrolls.
    @Test func fitPicksFifteenThenThirteenThenScrolls() {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let ring = bar.hosting.overhang
        let regular = bar.preferredWidth(at: .regular)
        let compact = bar.preferredWidth(at: .compact)

        // Room for 15pt: the platter runs to the room (#2601, the owner
        // 2026-11-29).
        let fixed = BarSelectorBudget.barMargin * 2 + BarSelectorBudget(barWidth: 0).trailingGap
        let roomy = BarSelectorBudget(barWidth: regular + ring * 2 + fixed + 10)
        selector.fit(roomy)
        #expect(bar.titleSize == .regular)
        #expect(abs(bar.intrinsicContentSize.width - selector.ceiling(for: roomy)) < 0.5)
        #expect(bar.intrinsicContentSize.width >= regular)

        // Room for 13pt only.
        let tight = BarSelectorBudget(barWidth: compact + ring * 2 + fixed + 1)
        selector.fit(tight)
        #expect(bar.titleSize == .compact)
        #expect(abs(bar.intrinsicContentSize.width - selector.ceiling(for: tight)) < 0.5)
        #expect(bar.intrinsicContentSize.width >= compact)

        // Not even that: capped, never below a bubble — and the titles hug
        // and scroll under the capsule.
        selector.fit(BarSelectorBudget(barWidth: 120))
        #expect(bar.titleSize == .compact)
        #expect(bar.intrinsicContentSize.width < compact)
        #expect(bar.intrinsicContentSize.width >= bar.intrinsicContentSize.height)
        layOut(bar)
        #expect(bar.debugRowArrangement == "naturalsHug")
        #expect(bar.debugContentWidth > bar.debugViewportWidth + 0.5, "a crowded strip that does not scroll")
    }

    /// ONE item for the strip's life, as For You's: a width change is told
    /// in place (`fit` answers that it moved), never by minting a new item
    /// around the same strip — a strip handed from one item to the next lost
    /// its window (`-pill-drag-probe` read `bar=0`).
    @Test func aWidthChangeKeepsTheOneItem() throws {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let first = selector.item
        let budget = BarSelectorBudget(barWidth: 402, leadingWidths: [44])
        #expect(selector.fit(budget), "the first fit states a width")
        #expect(!selector.fit(budget), "the same room moved the width")

        // The platter fills the room (#2601): a count no longer moves it, a
        // narrower bar does — in place.
        bar.setBadge(43, at: 0)
        #expect(!selector.fit(budget), "a count moved a platter that fills the room")
        let narrower = BarSelectorBudget(barWidth: 375, leadingWidths: [44])
        #expect(selector.fit(narrower), "a narrower bar did not move the width")
        #expect(selector.item === first, "the item was re-minted")
        #expect(selector.item.identifier == "test.selector")
        #expect(selector.item.customView === bar)
    }

    /// A bar that swept the group anyway: each narrowing takes a step off
    /// the ceiling and mints a fresh item under the same identifier around
    /// the same strip, down to one bubble and no further.
    @Test func aSweptSelectorNarrowsDownToABubble() {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let budget = BarSelectorBudget(barWidth: 402, leadingWidths: [44])
        selector.fit(budget)
        #expect(!selector.isHosted, "no window, no bar")
        let first = selector.item
        let before = selector.ceiling(for: budget)
        #expect(selector.narrowAfterOverflow(budget))
        #expect(selector.ceiling(for: budget) == before - BarSelectorItem.trimStep)
        #expect(selector.item !== first)
        #expect(selector.item.identifier == "test.selector" && selector.item.customView === bar)
        var steps = 1
        while selector.narrowAfterOverflow(budget), steps < 50 { steps += 1 }
        #expect(steps < 50, "it never stopped narrowing")
        #expect(abs(selector.ceiling(for: budget) - bar.intrinsicContentSize.height) < 0.5)
        #expect(bar.intrinsicContentSize.width >= bar.intrinsicContentSize.height - 0.5)
    }

    /// A strip coming into the bar from another home (#2601, the owner's
    /// device): laid out at once at the width it states — its arrangement,
    /// its segments and its pill final once fitted, before the bar's first
    /// pass — so the bar's item animation has nothing inside it to move.
    @Test func aStripEnteringTheBarIsLaidOutBeforeTheBarDrawsIt() throws {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        // The header's home: on its own glass, spanning a wider slot.
        bar.hosting = .standalone
        bar.fillsCeiling = false
        bar.widthCeiling = nil
        bar.fillsWidth = true
        bar.frame = CGRect(x: 0, y: 0, width: 370, height: bar.intrinsicContentSize.height)
        bar.layoutIfNeeded()
        let headerFrames = bar.debugSegmentFrames

        selector.enterBar()
        selector.fit(BarSelectorBudget(barWidth: 402, leadingWidths: [44], interGroupGap: 12))
        // No layout pass of the test's own: what the bar finds.
        #expect(abs(bar.bounds.width - bar.intrinsicContentSize.width) < 0.5,
                "the strip keeps its old home's width: \(bar.bounds.width)")
        let frames = bar.debugSegmentFrames
        #expect(frames != headerFrames, "the segments keep the header's layout")
        let pill = try #require(bar.debugLensAlignment)
        #expect(abs(pill.lens.minX - pill.segment.minX) < 0.5 && abs(pill.lens.width - pill.segment.width) < 0.5,
                "the pill is not on its title: \(pill)")
        expectTheRowSpansTheGlass(of: bar)

        // The bar's pass moves nothing.
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
        let moved = zip(bar.debugSegmentFrames, frames)
            .filter { abs($0.minX - $1.minX) > 0.5 || abs($0.width - $1.width) > 0.5 }
        #expect(moved.isEmpty, "a later pass moved the segments: \(moved)")
        #expect(bar.debugLensAlignment.map { abs($0.lens.minX - pill.lens.minX) < 0.5 } == true)
    }

    /// Titles that need less than the room (#2601, the owner 2026-11-29,
    /// reversing #2589's hug): the platter runs to the room and the titles
    /// fill it in equal slots — no dead glass at either end, nothing to
    /// scroll.
    @Test func thePlatterFillsTheRoomAndItsTitlesFillItInEqualSlots() {
        let bar = PagedTabBar(titles: ["Chats", "Requests"], style: .navigationTitle)
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let budget = BarSelectorBudget(barWidth: 402, leadingWidths: [44])
        selector.fit(budget)
        let width = bar.intrinsicContentSize.width
        #expect(abs(width - selector.ceiling(for: budget)) < 0.5, "the platter is not the room")
        #expect(bar.preferredWidth(at: bar.titleSize) < width - 40, "the titles fill the room already")

        layOut(bar)
        #expect(bar.debugRowArrangement == "equalSlots", "\(bar.debugRowArrangement)")
        let frames = bar.debugSegmentFrames
        #expect(frames.count == 2)
        #expect(abs(frames[0].width - frames[1].width) < 0.5, "unequal slots: \(frames)")
        expectTheRowSpansTheGlass(of: bar)
    }

    /// Titles whose equal slots overrun the room while their own widths fit
    /// (#2601): each title at its natural width plus an equal share of the
    /// slack, the row across the whole platter.
    @Test func naturalsThatFitTheRoomShareItsSlack() throws {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        layOut(bar)
        let naturals = bar.debugSegmentNaturalWidths
        let widest = try #require(naturals.max())
        let regular = bar.preferredWidth(at: .regular)
        let slots = regular + widest * CGFloat(naturals.count) - naturals.reduce(0, +)
        // A ceiling midway between the naturals and the equal slots.
        let target = ((regular + slots) / 2).rounded()
        let fixed = BarSelectorBudget.barMargin * 2 + BarSelectorBudget(barWidth: 0).trailingGap
        let budget = BarSelectorBudget(barWidth: target + bar.hosting.overhang * 2 + fixed)
        try #require(budget.barWidth < BarSelectorBudget.wideBarWidth)
        selector.fit(budget)
        #expect(bar.titleSize == .regular)
        let width = bar.intrinsicContentSize.width
        #expect(abs(width - selector.ceiling(for: budget)) < 0.5)

        layOut(bar)
        #expect(bar.debugRowArrangement == "naturalsSpread", "at \(width): \(bar.debugRowArrangement)")
        let frames = bar.debugSegmentFrames
        let shares = zip(frames, bar.debugSegmentNaturalWidths).map { $0.width - $1 }
        #expect(shares.allSatisfy { $0 > 1 }, "a segment took no slack: \(shares)")
        #expect((shares.max() ?? 0) - (shares.min() ?? 0) < 0.5, "unequal shares: \(shares)")
        expectTheRowSpansTheGlass(of: bar)
    }

    /// A strip outside the bar keeps the hug (#2601): with a ceiling and
    /// without `fillsCeiling`, it states its titles' width and the segments
    /// keep the widths they ask for.
    @Test func aStripOutsideTheBarStillHugsItsTitles() {
        let bar = PagedTabBar(titles: ["Chats", "Requests"], style: .navigationTitle)
        #expect(!bar.fillsCeiling, "a strip fills by default")
        bar.widthCeiling = 278
        let width = bar.intrinsicContentSize.width
        #expect(abs(width - bar.preferredWidth(at: bar.titleSize)) < 0.5, "the platter is not its titles' width")
        #expect(width < 278 - 40)

        layOut(bar)
        #expect(bar.debugRowArrangement == "naturalsHug")
        for (frame, natural) in zip(bar.debugSegmentFrames, bar.debugSegmentNaturalWidths) {
            #expect(abs(frame.width - natural) < 0.5, "a stretched segment: \(frame.width) for \(natural)")
        }
    }

    /// The overflow net is unchanged (#2577): a sweep still narrows a strip
    /// held at its ceiling, and the platter follows the narrower ceiling.
    @Test func aSweepStillNarrowsAPlatterAtItsCeiling() {
        let bar = strip()
        let selector = BarSelectorItem(strip: bar, id: "test.selector")
        let budget = BarSelectorBudget(barWidth: 260, leadingWidths: [44], trailingWidths: [44])
        selector.fit(budget)
        let before = bar.intrinsicContentSize.width
        #expect(selector.narrowAfterOverflow(budget))
        #expect(abs(bar.intrinsicContentSize.width - (before - BarSelectorItem.trimStep)) < 0.5)
    }

    /// Lays `bar` out at the width it states.
    private func layOut(_ bar: PagedTabBar) {
        bar.frame = CGRect(origin: .zero, size: bar.intrinsicContentSize)
        bar.setNeedsLayout()
        bar.layoutIfNeeded()
    }

    /// The row runs from one end of the glass to the other — the visible
    /// capsule, the platter's ring past the view at each end — the first
    /// title at its start, the last at its end, nothing to scroll.
    private func expectTheRowSpansTheGlass(of bar: PagedTabBar, sourceLocation: SourceLocation = #_sourceLocation) {
        let frames = bar.debugSegmentFrames
        guard let first = frames.first, let last = frames.last else { return }
        let ring = bar.hosting.overhang
        #expect(abs(first.minX + ring) < 0.5, "dead glass before the row: \(first)", sourceLocation: sourceLocation)
        #expect(abs(last.maxX - (bar.bounds.width + ring)) < 0.5,
                "dead glass after the row: \(last.maxX) of \(bar.bounds.width)", sourceLocation: sourceLocation)
        #expect(bar.debugContentWidth <= bar.debugViewportWidth + 0.5,
                "a strip that fits scrolls: \(bar.debugContentWidth) in \(bar.debugViewportWidth)",
                sourceLocation: sourceLocation)
    }

    /// `[lead][separator][selector]`, or the selector alone; the same
    /// separator every time, so an unchanged group compares identical.
    @Test func theLeadingGroup() {
        let selector = BarSelectorItem(strip: strip(), id: "test.selector")
        let bell = UIBarButtonItem(customView: UIView())
        let group = selector.leadingGroup(after: bell)
        #expect(group.count == 3 && group[0] === bell && group[2] === selector.item)
        #expect(selector.leadingGroup(after: bell)[1] === group[1])
        #expect(selector.leadingGroup(after: nil).count == 1)
        #expect(selector.strip.hosting == .platter)
    }
}
