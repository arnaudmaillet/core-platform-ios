import DesignSystem
import UIKit

/// The footer field's drawing (`SnapFooterCommentInput`, #2651): 💬 and
/// "Add a comment…" in a placeholder's look — regular weight, white at 60 %,
/// the glyph in the same ink — so it never reads as content. No tap and no
/// VoiceOver element of its own: the field's capsule takes both.
///
/// ```
///   💬 Add a comment…       the glyph at x 0, the words' capitals centred
/// ```
final class SnapCommentPlaceholderView: UIView {
    /// The placeholder's look, in one place.
    enum Style {
        static let text = "Add a comment…"
        static let font = UIFont.systemFont(ofSize: 15, weight: .regular)
        static let ink = UIColor(white: 1, alpha: 0.6)
        static let glyphSize: CGFloat = 15
        static let glyphGap: CGFloat = 6
    }

    /// The words' opacity, as the field closes over them; the glyph stays.
    var wordsAlpha: CGFloat {
        get { words.alpha }
        set { words.alpha = newValue }
    }

    private let glyph = UIImageView()
    private let words = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        glyph.image = AppSymbol.comment.image(role: .overMedia, UIImage.SymbolConfiguration(pointSize: Style.glyphSize, weight: .regular))
        glyph.tintColor = Style.ink
        glyph.contentMode = .scaleAspectFit
        words.text = Style.text
        words.font = Style.font
        words.textColor = Style.ink
        words.lineBreakMode = .byClipping
        addSubview(glyph)
        addSubview(words)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The width it draws: the glyph, the gap and the words.
    var drawingWidth: CGFloat {
        Style.glyphSize + Style.glyphGap + ceil(words.sizeThatFits(CGSize(width: 1_000, height: 100)).width)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Style.glyphSize
        glyph.frame = CGRect(x: 0, y: bounds.midY - side / 2, width: side, height: side)
        // The words' capitals centred on the line, as the glyph is: the
        // line's box centred would sit them high (its descender).
        let font = Style.font
        let x = side + Style.glyphGap
        let top = bounds.midY + font.capHeight / 2 - font.ascender
        words.frame = CGRect(x: x, y: top, width: max(0, bounds.width - x), height: ceil(font.lineHeight))
    }
}
