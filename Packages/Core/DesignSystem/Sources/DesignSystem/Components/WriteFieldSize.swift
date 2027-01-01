import UIKit

/// The size of a field where a message or a comment is WRITTEN, wherever it
/// stands (#3160, the owner 2026-12-26: « Oui prend la B »): the write bar
/// (ThreadKit's `ComposerPlace`) and the share sheet's note (#3185). A form's
/// field is taller (`FormField`): there the whole card is what one taps.
public enum WriteFieldSize {
    /// One line, and the side of the round controls beside it. A larger text
    /// or a second line grows the field.
    public static let height: CGFloat = 40
    /// What a finger may touch round a control drawn smaller.
    public static let touchSide: CGFloat = 44

    /// Over and under the words, so that one line of `font` is `height` tall;
    /// a line too tall for that keeps `least` and grows the field.
    public static func verticalInset(for font: UIFont, least: CGFloat = Spacing.sm) -> CGFloat {
        max(least, (height - ceil(font.lineHeight)) / 2)
    }
}
