import UIKit

/// One tab of a page selector: its title and, when it has one, its glyph
/// (#2953, the owner 2026-12-15, X's profile pattern).
///
/// - **A tab with a glyph is its glyph; the selected one adds its title**,
///   on one line, never cut. The glyph is a control's (#2777): outline at
///   rest, fill when selected.
/// - **The title unfolds with the pages** (`labelShare(of:at:)`): while
///   they are swiped, the title of the tab they leave folds and the one of
///   the tab they head for unfolds, in step with the pager, so the
///   neighbours slide and nothing jumps.
/// - **A tab with no glyph keeps its title** at every moment, as every
///   selector did before.
/// - **VoiceOver reads the title** whether it shows or not.
///
/// The header's row at rest (`UnderlineTabRow`) and the bar's strip
/// (`PagedTabBar`) take the same tabs (`HeroPageSelector.setTabs`).
public struct SelectorTab: Equatable, Sendable {
    public let title: String
    public let symbol: AppSymbol?

    public init(title: String, symbol: AppSymbol? = nil) {
        self.title = title
        self.symbol = symbol
    }

    /// How much of tab `index`'s title shows with the pager at `progress`
    /// (in pages: `1.3` is three tenths of the way from the second tab to
    /// the third): all of it on its own page, none a page away, the share
    /// in between. Two neighbours' shares add up to one, so the row's
    /// width changes only by the difference between their titles.
    public static func labelShare(of index: Int, at progress: CGFloat) -> CGFloat {
        min(1, max(0, 1 - abs(progress - CGFloat(index))))
    }

    /// The glyph's image for a selector: a control's (#2777), outline at
    /// rest and fill when selected, at `configuration`.
    func image(selected: Bool, _ configuration: UIImage.SymbolConfiguration) -> UIImage? {
        symbol?.image(role: .control, isOn: selected, configuration)
    }

    /// Title-only tabs, for the hosts that have no glyphs.
    public static func titled(_ titles: [String]) -> [SelectorTab] {
        titles.map { SelectorTab(title: $0) }
    }
}
