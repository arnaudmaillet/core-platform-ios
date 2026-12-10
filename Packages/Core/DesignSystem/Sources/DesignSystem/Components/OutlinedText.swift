import UIKit

/// Letters readable over any picture or map (#2339, the danmaku's): an
/// outline OUTSIDE their shapes and a light shadow, then the letters whole
/// over it. The danmaku stream (`OutlinedTickerLabel`) and the map row's
/// folded name (#2813) draw through it.
///
/// - **The outline is outside the letters:** a stroke twice its width, then
///   the letters' fill over it hides the stroke's inner half — the letters
///   keep their full shape (CoreText's plain stroke attribute thins them and
///   closes "e" and "a" at small sizes).
/// - **One shadow for the ring:** the stroke pass is one transparency layer
///   cast with the shadow, so overlapping strokes don't darken it twice.
public enum OutlinedText {
    /// The danmaku's numbers (#2339), what a caller with no reason to differ
    /// uses: 1 pt of black at 65 % outside the letters, a 2 pt shadow of
    /// black at 30 %.
    public static let width: CGFloat = 1
    public static let ink = UIColor(white: 0, alpha: 0.65)
    public static let shadowColor = UIColor(white: 0, alpha: 0.3)
    public static let shadowBlur: CGFloat = 2
    /// How far the ink reaches past the letters' box: the outline, widened
    /// by Increased Contrast, plus the shadow's blur.
    public static let inkMargin: CGFloat = 4

    /// Draws `text` (the letters, drawn in their own colour, called twice)
    /// with its outline into `context`, over `rect`.
    public static func draw(
        in context: CGContext, rect: CGRect, width: CGFloat = width, ink: UIColor = ink,
        shadowColor: UIColor = shadowColor, shadowBlur: CGFloat = shadowBlur, text: () -> Void
    ) {
        guard width > 0 else { return text() }
        // 1. The outline under its shadow.
        context.saveGState()
        context.setShadow(offset: .zero, blur: shadowBlur, color: shadowColor.cgColor)
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.setTextDrawingMode(.stroke)
        context.setLineWidth(width * 2)
        context.setLineJoin(.round)
        text()
        // The stroke was drawn in the letters' colour: the ink takes its
        // place, keeping its coverage.
        context.setBlendMode(.sourceIn)
        context.setFillColor(ink.cgColor)
        context.fill(rect)
        context.endTransparencyLayer()
        context.restoreGState()
        // 2. The letters, whole, over it.
        text()
    }
}

/// A label drawn with the danmaku's outline (`OutlinedText`): white letters
/// stay readable on a light map as on a dark picture. Its bounds reach
/// `OutlinedText.inkMargin` past the text on every side, so the ink is
/// never cut; `intrinsicContentSize` includes it.
public final class OutlinedLabel: UILabel {
    /// The outline's width; Increased Contrast widens it and makes its ink
    /// opaque, as the danmaku's does.
    public var outlineWidth: CGFloat = OutlinedText.width {
        didSet { if outlineWidth != oldValue { setNeedsDisplay() } }
    }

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

    override public func drawText(in rect: CGRect) {
        let textRect = rect.insetBy(dx: OutlinedText.inkMargin, dy: OutlinedText.inkMargin)
        guard let context = UIGraphicsGetCurrentContext() else { return super.drawText(in: textRect) }
        let contrast = traitCollection.accessibilityContrast == .high
        OutlinedText.draw(
            in: context, rect: rect, width: outlineWidth + (contrast ? 0.25 : 0),
            ink: contrast ? OutlinedText.ink.withAlphaComponent(1) : OutlinedText.ink
        ) {
            super.drawText(in: textRect)
        }
    }
}
