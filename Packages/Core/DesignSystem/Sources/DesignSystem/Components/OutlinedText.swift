import UIKit

/// Letters readable over any picture or map (#2339, the danmaku's): an
/// outline OUTSIDE their shapes and a light shadow, then the letters whole
/// over it. A media's comments (the danmaku, the stream and "No comments
/// yet", #3151) and the map row's folded name (#2813) draw through it: the
/// numbers below are the only ones.
///
/// - **The outline is outside the letters:** a stroke twice its width, then
///   the letters' fill over it hides the stroke's inner half — the letters
///   keep their full shape (CoreText's plain stroke attribute thins them and
///   closes "e" and "a" at small sizes).
/// - **One shadow for the ring:** the stroke pass is one transparency layer
///   cast with the shadow, so overlapping strokes don't darken it twice.
public enum OutlinedText {
    /// The outline drawn outside the letters: how far it reaches past a
    /// glyph's edge, in points, and its ink.
    public struct Outline: Equatable, Sendable {
        public let width: CGFloat
        public let ink: UIColor

        public init(width: CGFloat, ink: UIColor) {
            self.width = width
            self.ink = ink
        }
    }

    /// About 1 pt for a 12 pt text, as the danmaku libraries draw it
    /// (danmaku-lite 1.25, DanmakuConvert 1.0); 0.75 and 1.25 were compared.
    public static let width: CGFloat = 1
    /// Increased Contrast widens it this much, and makes its ink opaque.
    static let increasedContrastExtraWidth: CGFloat = 0.25
    /// Black at 65 %, measured against an opaque dark grey (#3A3A3C) and
    /// opaque black: over white it reads #595959 (7:1 against the white
    /// letters), over a dark picture it melts into it where it isn't needed,
    /// over a colour it takes a little of it, so it looks less drawn.
    public static let ink = UIColor(white: 0, alpha: 0.65)
    /// The light shadow over the outline: black 30 %, 2 pt blur, no offset.
    /// It softens the outline's edge so the letters don't look cut out.
    public static let shadowColor = UIColor(white: 0, alpha: 0.3)
    public static let shadowBlur: CGFloat = 2
    /// How far the ink reaches past the letters' box: the outline, widened
    /// by Increased Contrast, plus the shadow's blur.
    public static let inkMargin: CGFloat = 4

    /// The outline for a contrast setting.
    public static func outline(increasedContrast: Bool) -> Outline {
        guard increasedContrast else { return Outline(width: width, ink: ink) }
        return Outline(width: width + increasedContrastExtraWidth, ink: ink.withAlphaComponent(1))
    }

    /// Draws `text` (the letters, drawn in their own colour, called twice)
    /// with its outline into `context`, over `rect`.
    public static func draw(
        in context: CGContext, rect: CGRect, outline: Outline, text: () -> Void
    ) {
        guard outline.width > 0 else { return text() }
        // 1. The outline under its shadow.
        context.saveGState()
        context.setShadow(offset: .zero, blur: shadowBlur, color: shadowColor.cgColor)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setTextDrawingMode(.stroke)
        context.setLineWidth(outline.width * 2)
        context.setLineJoin(.round)
        text()
        // The stroke was drawn in the letters' colour: the ink takes its
        // place, keeping its coverage.
        context.setBlendMode(.sourceIn)
        context.setFillColor(outline.ink.cgColor)
        context.fill(rect)
        context.endTransparencyLayer()
        context.restoreGState()
        // 2. The letters, whole, over it.
        text()
    }
}

/// A label drawn with the outline (`OutlinedText`): white letters stay
/// readable on a light map as on a dark picture, more so under Increased
/// Contrast. Its bounds reach `OutlinedText.inkMargin` past the text on every
/// side, so the ink is never cut; `intrinsicContentSize` includes it.
public final class OutlinedLabel: UILabel {
    override public init(frame: CGRect) {
        super.init(frame: frame)
        textColor = .white
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public var intrinsicContentSize: CGSize {
        let size = super.intrinsicContentSize
        let margin = OutlinedText.inkMargin
        return CGSize(width: size.width + margin * 2, height: size.height + margin * 2)
    }

    /// What a bar asks of its title view (#3240): the ink's margin too, or the
    /// last letters give way to "…".
    override public func sizeThatFits(_ size: CGSize) -> CGSize {
        let margin = OutlinedText.inkMargin * 2
        let text = super.sizeThatFits(CGSize(width: max(size.width - margin, 0), height: max(size.height - margin, 0)))
        return CGSize(width: text.width + margin, height: text.height + margin)
    }

    override public func drawText(in rect: CGRect) {
        let textRect = rect.insetBy(dx: OutlinedText.inkMargin, dy: OutlinedText.inkMargin)
        guard let context = UIGraphicsGetCurrentContext() else { return super.drawText(in: textRect) }
        let outline = OutlinedText.outline(increasedContrast: traitCollection.accessibilityContrast == .high)
        OutlinedText.draw(in: context, rect: rect, outline: outline) {
            super.drawText(in: textRect)
        }
    }
}
