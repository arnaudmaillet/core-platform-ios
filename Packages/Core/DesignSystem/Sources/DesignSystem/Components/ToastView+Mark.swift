import UIKit

extension ToastView {
    /// A toast's glyph is a mark, not a control (#2777, `SymbolRole.mark`):
    /// the family's glyphs draw filled whichever half the caller names; a
    /// system glyph draws as named.
    static func markGlyph(_ name: String) -> UIImage? {
        AppSymbol(rawValue: name)?.image(role: .mark) ?? UIImage.symbol(named: name)
    }
}
