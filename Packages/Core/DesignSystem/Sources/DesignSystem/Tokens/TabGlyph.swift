import UIKit

/// A tab's own glyph (#1191): the owner's custom symbols — an outline, a FILL
/// for the selected tab — in place of the system symbols.
///
/// ⚠️ NEVER A `badgeValue`. Messages wears its count cut into its glyph
/// (`TabCountBadge`, #3258), Profile a dot cut into its avatar
/// (`TabAvatarBadge`), Home nothing (the owner, 2027-01-01; #1191 had put a dot
/// in place of every count). The `.badge` variants hold the dot's place and the
/// box every face is drawn in.
public enum TabGlyph: CaseIterable, Sendable {
    /// For You's (`squarePlay`) left with its tab (#2453); its symbols stay in
    /// `AppSymbol` for its return.
    case home, messages

    /// The badge's colour: the accent pink.
    @MainActor public static var badgeTint: UIColor { Palette.tint }

    /// The glyph's size in the tab bar: the body style's at the DEFAULT text
    /// size, fixed.
    ///
    /// ⚠️ NOT THE BODY STYLE (#1692). A stock tab item keeps its glyph's size
    /// at every text size — the system shows the Large Content Viewer instead
    /// — but these glyphs are made (and baked) by the app, and sized by the
    /// body text style they grew with Dynamic Type: at XXXL they drew
    /// oversized over their labels.
    public static let symbolConfiguration = AppSymbol.fixed(17)
        .applying(UIImage.SymbolConfiguration(scale: .large))

    /// The symbol for a tab's state.
    public func symbol(selected: Bool, badged: Bool) -> AppSymbol {
        switch (self, selected, badged) {
        case (.home, false, false): .home
        case (.home, true, false): .homeFill
        case (.home, false, true): .homeBadge
        case (.home, true, true): .homeBadgeFill
        case (.messages, false, false): .tabMessage
        case (.messages, true, false): .tabMessageFill
        case (.messages, false, true): .tabMessageBadge
        case (.messages, true, true): .tabMessageBadgeFill
        }
    }
}
