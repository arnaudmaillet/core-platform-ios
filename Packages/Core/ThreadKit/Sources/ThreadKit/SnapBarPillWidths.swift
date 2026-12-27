import CoreGraphics
import UIKit
import DesignSystem

/// The room a navigation bar leaves a pill beside its items, as arithmetic on
/// measured platters.
///
/// ⚠️ THE BARS FOLD, THEY DO NOT SQUEEZE. A run that does not fit is swept into
/// UIKit's `•••` whole (memory `navbar-leading-selector-collapse`), so every
/// figure below is a measured platter and the result leaves slack; there is no
/// floor that could out-argue the bar. Two bars are pinned at 375 / 393 / 402 /
/// 440: the full-screen feed's engaged run — the back arrow, the comments'
/// Popular | Recent selector (#2007), the wallet badge and the day pill that
/// takes what they leave (`SnapBarPillWidthsTests`) — and a conversation's
/// header pill (`navBarLeadingReserve`).
public enum SnapBarPillWidths {
    // MARK: - Navigation bar (measured, iOS 26/27)

    /// The bar's margins, each side.
    static let navBarMargin: CGFloat = 16
    /// The glass UIKit wraps around every custom bar item (not published;
    /// measured: a 170pt pill fit beside an 88pt control on a 390pt bar and
    /// 195 did not).
    static let navItemPadding: CGFloat = 18
    /// The fixed space that keeps two adjacent items two pills.
    static let pillSpacing: CGFloat = Spacing.sm
    /// The back arrow's bubble.
    static let backButtonWidth: CGFloat = 36
    /// What the arithmetic keeps back, so a rounding or an unmeasured point
    /// is never the one that folds the run.
    public static let slack: CGFloat = 8

    /// A stock glyph item's width at the default text size (`BarItems.icon`,
    /// measured on iOS 27, `-dump-bars`, #1679). A bar's symbol scales with the
    /// text size: 49 pt on the iPhone SE at XXXL.
    public static let defaultToolbarIcon: CGFloat = 38

    /// THE LEADING PILL'S BAR (#3041), measured on iOS 27 (the 440 pt
    /// simulator, `-header-audit-current -header-bar-tree`, a DM): the
    /// margins 20 each side; the back button's bubble 44, then 12 to the
    /// pill's glass; the trailing [pin · bell] platter 101 for two glyphs
    /// (the `2 × icon + 31` below gives 107, kept as the bigger figure).
    static let leadingBarMargin: CGFloat = 20
    static let leadingBackBubble: CGFloat = 44
    static let backItemGap: CGFloat = 12
    /// The least room between the leading item's glass and the trailing
    /// platter: the 13pt gap UIKit keeps between two platters.
    static let platterGap: CGFloat = 13

    /// Everything in a NAVIGATION bar but a LEADING person pill (#3041, a
    /// conversation's `[‹] [pill] … [pin · bell]`): the margins, the back
    /// button's bubble and the gap after it, the glass round the pill, and —
    /// for `glyphs` stock items in one trailing platter — the gap before it
    /// and the platter (the glyphs and 31 of its own, as a toolbar's
    /// two-glyph platter measured); the slack. Zero glyphs: a preview's bar, the pill
    /// alone. (#2677's trailing pill paid the same items in another order.)
    public static func navBarLeadingReserve(glyphs: Int, icon: CGFloat) -> CGFloat {
        let platter = glyphs > 0 ? platterGap + CGFloat(glyphs) * icon + 31 : 0
        return 2 * leadingBarMargin + leadingBackBubble + backItemGap + navItemPadding + platter + slack
    }

    /// A stock glyph item's width at `traits`' text size.
    @MainActor
    public static func toolbarIcon(for traits: UITraitCollection) -> CGFloat {
        UIFontMetrics(forTextStyle: .body).scaledValue(for: defaultToolbarIcon, compatibleWith: traits)
    }
}
