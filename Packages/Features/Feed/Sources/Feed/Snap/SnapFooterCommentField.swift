import DesignSystem
import UIKit

/// The media page's resting comment field, at the bottom of the page in the
/// emote strip's place (#3056, behind `-media-actions-beside-follow`): one
/// line reading "Add a comment…", the post's comment count at its end. A tap
/// opens the quick composer over the post (`SnapQuickComment`), as 💬 does
/// in the bottom bar; the field itself never takes the keyboard.
///
/// ```
///   ( 💬 Add a comment…                              2 )   40 pt
///   ↑ the caption's leading edge          the author line's end ↑
/// ```
///
/// - **A quiet field on the dark band**: its own capsule, white at 13 %,
///   never the system's glass (it cannot turn light over the band); the
///   glyph and the words in a placeholder's ink, so it never reads as
///   content. The glyph is a control's (the band is not over media, #2777).
/// - **The count** is `CountFormatter`'s compact form, none at 0.
/// - **VoiceOver**: one button, "Add a comment", the count as its value.
final class SnapFooterCommentField: UIView {
    /// The field's look, in one place.
    enum Style {
        static let height: CGFloat = 40
        static let text = "Add a comment…"
        static let font = UIFont.systemFont(ofSize: 15, weight: .regular)
        static let countFont = UIFont.systemFont(ofSize: 13, weight: .semibold)
        static let ink = UIColor(white: 1, alpha: 0.6)
        static let countInk = UIColor(white: 1, alpha: 0.7)
        /// The capsule: white at 13 % over the dark band.
        static let fill = UIColor(white: 1, alpha: 0.13)
        static let glyphSize: CGFloat = 15
        static let glyphGap: CGFloat = 6
        /// From the capsule's ends to the glyph and to the count.
        static let inset: CGFloat = 14
    }

    /// A tap anywhere on it: the quick composer over the post.
    var onTap: (() -> Void)?

    private let glyph = UIImageView()
    private let words = UILabel()
    private let countLabel = UILabel()
    /// The post's comment count, as drawn.
    private(set) var count: Int?

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.comment-field"
        backgroundColor = Style.fill
        clipsToBounds = true
        layer.cornerCurve = .continuous
        glyph.image = AppSymbol.comment.image(
            role: .control, UIImage.SymbolConfiguration(pointSize: Style.glyphSize, weight: .regular)
        )
        glyph.tintColor = Style.ink
        glyph.contentMode = .scaleAspectFit
        words.text = Style.text
        words.font = Style.font
        words.textColor = Style.ink
        words.lineBreakMode = .byTruncatingTail
        countLabel.font = Style.countFont
        countLabel.textColor = Style.countInk
        countLabel.textAlignment = .right
        for view in [glyph, words, countLabel] as [UIView] {
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            addSubview(view)
        }
        // The whole capsule is the tap and VoiceOver's element.
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Add a comment"
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The post's comment count: compact at its end, none at 0 or nil.
    func setCount(_ count: Int?) {
        let value = count.map { max(0, $0) } ?? 0
        self.count = value
        let text = value > 0 ? CountFormatter.compactString(for: value) : nil
        countLabel.text = text
        accessibilityValue = text.map { value == 1 ? "\($0) comment" : "\($0) comments" }
        setNeedsLayout()
    }

    /// The count as drawn, nil at 0. Tests.
    var countText: String? { countLabel.text }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        let side = Style.glyphSize
        glyph.frame = CGRect(x: Style.inset, y: (bounds.midY - side / 2).rounded(), width: side, height: side)
        let countWidth = countLabel.text == nil ? 0 : ceil(countLabel.intrinsicContentSize.width)
        let countX = bounds.width - Style.inset - countWidth
        countLabel.frame = CGRect(
            x: countX, y: (bounds.midY - Style.countFont.lineHeight / 2).rounded(),
            width: countWidth, height: ceil(Style.countFont.lineHeight)
        )
        // The words' capitals centred on the line, as the glyph is: the
        // line's box centred would sit them high (its descender).
        let font = Style.font
        let x = glyph.frame.maxX + Style.glyphGap
        let end = countWidth > 0 ? countX - Style.glyphGap : bounds.width - Style.inset
        let top = bounds.midY + font.capHeight / 2 - font.ascender
        words.frame = CGRect(x: x, y: top, width: max(0, end - x), height: ceil(font.lineHeight))
    }

    /// Touches start clear of the screen's left edge: the back swipe wins
    /// there, the rest of the field takes the tap.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        return convert(point, to: nil).x >= SnapFooterEmoteStrip.backSwipeEdge
    }

    @objc private func tapped() {
        onTap?()
    }

    override func accessibilityActivate() -> Bool {
        onTap?()
        return true
    }

    #if DEBUG
    /// A tap, as the recogniser delivers it. Tests.
    func debugTap() { onTap?() }
    #endif
}
