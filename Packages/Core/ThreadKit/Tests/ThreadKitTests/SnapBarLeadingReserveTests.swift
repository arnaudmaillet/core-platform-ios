import CoreGraphics
import Testing
@testable import ThreadKit

/// THE CONVERSATION'S LEADING PILL (#3041): `[‹] [pill] … [pin · bell]`,
/// against the bar's frames measured on iOS 27 (`navBarLeadingReserve`):
/// the pill's cap leaves the trailing platter its room on every phone, so
/// a long name truncates and nothing folds into `•••`.
struct SnapBarLeadingReserveTests {
    @Test(arguments: [375, 393, 440] as [CGFloat])
    func theLeadingPillLeavesTheTrailingPlatterItsRoom(_ bar: CGFloat) {
        typealias W = SnapBarPillWidths
        let icon = W.defaultToolbarIcon
        for glyphs in [0, 1, 2] {
            let pill = bar - W.navBarLeadingReserve(glyphs: glyphs, icon: icon)
            // Where the pill's glass ends, and where the platter starts.
            let pillEnd = W.leadingBarMargin + W.leadingBackBubble + W.backItemGap + pill + W.navItemPadding
            let platter: CGFloat = glyphs == 0 ? 0 : CGFloat(glyphs) * icon + 31
            let platterStart = bar - W.leadingBarMargin - platter
            let gap: CGFloat = glyphs == 0 ? 0 : W.platterGap
            #expect(pillEnd + gap + W.slack <= platterStart + 0.5,
                    "\(bar) pt, \(glyphs) glyphs: the pill reaches \(pillEnd), the platter starts at \(platterStart)")
            // The pill's face alone is 36 pt.
            #expect(pill > 36, "\(bar) pt leaves the pill nothing")
        }
    }

    /// The measured 440 pt bar (2026-12-19): back 20…64, the pill's glass
    /// from 76, the [pin · bell] platter 319…420. The reserve keeps the pill
    /// inside it.
    @Test func theMeasuredBarHoldsThePill() {
        let pill = 440 - SnapBarPillWidths.navBarLeadingReserve(glyphs: 2, icon: SnapBarPillWidths.defaultToolbarIcon)
        #expect(76 + pill + SnapBarPillWidths.navItemPadding <= 319 - SnapBarPillWidths.platterGap)
    }
}
