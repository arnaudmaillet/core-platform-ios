import UIKit

/// What a toast leads with: a glyph on its disc, or a post's cover.
extension ToastView {
    static func badge(of content: Content) -> ToastBadge? {
        if let cover = content.cover { return ToastBadge(cover: cover) }
        guard let symbol = content.symbol, let image = markGlyph(symbol) else { return nil }
        let colours = badgeColours(symbol: symbol, style: content.style)
        return ToastBadge(image: image, fill: colours.fill, ink: colours.ink)
    }

    /// A toast's glyph is a mark, not a control (#2777, `SymbolRole.mark`):
    /// the family's glyphs draw filled whichever half the caller names; a
    /// system glyph draws as named.
    static func markGlyph(_ name: String) -> UIImage? {
        AppSymbol(rawValue: name)?.image(role: .mark) ?? UIImage.symbol(named: name)
    }

    /// The leading disc's fill and its glyph's ink (`ToastBadge`): the
    /// glyph's own colour where it has one, else the style's — the app's
    /// primary for what went well.
    static func badgeColours(symbol: String, style: Style) -> (fill: UIColor, ink: UIColor) {
        switch style {
        case .failure: return (.systemRed, .white)
        case .warning: return (Warning.glyphTint, .black)
        case .confirmation, .loading:
            let own = glyphTint(symbol: symbol, style: style)
            return own == style.glyphTint ? (Palette.primaryFill, Palette.onPrimary) : (own, .white)
        }
    }

    /// The ink a toast's glyph is drawn in: a glyph with a colour of its own
    /// keeps it — the Points heart its pink, the saved star its gold (#1190:
    /// a like's toast drew its heart in the label's ink) — on a toast that
    /// says things went well; any other glyph takes the style's ink.
    static func glyphTint(symbol: String, style: Style) -> UIColor {
        guard style == .confirmation else { return style.glyphTint }
        switch symbol {
        case LikesSymbol.glyph: return LikesSymbol.tint
        case SaveStar.glyph: return SaveStar.tint
        default: return style.glyphTint
        }
    }
}
