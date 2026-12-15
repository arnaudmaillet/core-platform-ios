import UIKit

/// The glyph for POINTS — what the wallet holds and what a boost spends.
///
/// ⚠️ **A HEART, because points ARE likes** (product decision, 25 September
/// 2026: "boost, j'aime, points sont la même chose"). They were a star, and
/// the star was spelled out at every surface that drew one — the wallet badge,
/// the claim screen, the comment bar's boost and the rail's — so this is the
/// one name they all read. NOT the Save star (#1128), which is not a point.
public enum LikesSymbol {
    /// The glyph on a boost control and beside an amount.
    public static let glyph = AppSymbol.liked.rawValue
    /// The coin: the wallet's balance badge and the claim screen. The
    /// owner's heart in a circle (#2958), filled: a disc the heart is cut from.
    public static let coin = AppSymbol.heartCircle.name(role: .mark)
    /// Points' colour: the pink (#1178, the owner 2026-10-15). It was a
    /// like's red (25 September 2026).
    public static var tint: UIColor { Palette.likesPink }
    /// The heart's fill for an appearance — the pink, solid (#1178; it was
    /// #1124's yellow → orange → pink, then a solid red).
    public static func gradient(for traits: UITraitCollection) -> [UIColor] {
        Palette.likesGradient(for: traits)
    }
    /// The coin as drawn: a white heart on a pink disc — a token that reads at
    /// badge size, where a pink heart alone on the bar's glass would not.
    ///
    /// ⚠️ BAKED INTO A BITMAP for `traits`, never handed over as a palette
    /// symbol: the top bar's glass re-renders a symbol and dropped the
    /// palette's pink, so the disc came out a like's red (the owner, on a
    /// device, 2026-10-15). A bitmap is drawn as it is. Re-bake it when the
    /// appearance changes — the pink is per appearance.
    ///
    /// The owner's coin is one layer, a pink disc with the heart cut out
    /// (#2958): the heart is the white of a smaller disc drawn under it, so
    /// the cut never shows the bar's glass.
    public static func coinImage(
        _ configuration: UIImage.SymbolConfiguration? = nil, traits: UITraitCollection
    ) -> UIImage? {
        guard let symbol = UIImage.symbol(named: coin, configuration: configuration)?
            .withTintColor(tint.resolvedColor(with: traits), renderingMode: .alwaysOriginal) else { return nil }
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        let size = symbol.size
        // The glyph's ink, without the image's margins.
        let ink = CGRect(origin: .zero, size: size).inset(by: symbol.alignmentRectInsets)
        let side = min(ink.width, ink.height) * 0.8
        let under = CGRect(x: ink.midX - side / 2, y: ink.midY - side / 2, width: side, height: side)
        return UIGraphicsImageRenderer(size: size, format: format)
            .image { _ in
                UIColor.white.setFill()
                UIBezierPath(ovalIn: under).fill()
                symbol.draw(at: .zero)
            }
            .withRenderingMode(.alwaysOriginal)
    }
    /// A points glyph that carries its own pink whatever the control's tint.
    public static func glyphImage(_ configuration: UIImage.SymbolConfiguration? = nil) -> UIImage? {
        let image = UIImage.symbol(named: glyph, configuration: configuration)
        return image?.withTintColor(tint, renderingMode: .alwaysOriginal)
    }

    /// The like heart of the snap feed's stake controls.
    ///
    /// - At rest (#680): the OUTLINE heart as a TEMPLATE — the control's own
    ///   foreground draws it, in the content's text ink (white over media, the
    ///   page's ink on a light panel).
    /// - Staked: the points' pink FILL, carrying its own colour.
    ///
    /// A heart either way, never a number (#668).
    /// Over media (#2777, `SymbolRole.overMedia`) the heart at rest is the
    /// fill, a template in the ink: a thin outline gets lost on a busy
    /// picture; the stake's colour still says the state.
    public static func likeImage(
        staked: Bool, overMedia: Bool = false, _ configuration: UIImage.SymbolConfiguration? = nil
    ) -> UIImage? {
        let name = staked || overMedia ? glyph : outlineGlyph
        let image = UIImage.symbol(named: name, configuration: configuration)
        return staked
            ? image?.withTintColor(tint, renderingMode: .alwaysOriginal)
            : image?.withRenderingMode(.alwaysTemplate)
    }

    /// The like heart at rest: an outline.
    public static let outlineGlyph = AppSymbol.like.rawValue
}
