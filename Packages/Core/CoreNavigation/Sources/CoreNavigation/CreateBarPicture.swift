import DesignSystem
import UIKit

/// The "+" as the map's bar draws it (#3139): the plus and, in the light
/// appearance, the pink of its own bubble behind it.
///
/// ⚠️ **What the pink is for.** A menu closed before it has finished opening
/// (a tap outside within about 0.6 s) leaves a second tinted layer in the
/// middle of any TINTED glass it unfolds from: a darker pink that stays 0.8 s,
/// then goes at once (the owner's recording of 2026-12-24; iOS 27.2). It is
/// UIKit's: a stock prominent item, the same without a tint of ours and a
/// `prominentGlass()` button all show it, and untinted glass does not. The
/// picture stands above the glass, so the same pink there covers it, and the
/// bar keeps its glass, its touch and its morph.
///
/// Light only. In the dark appearance the tint lets the ground through: the
/// leftover hardly shows, and a flat pink in the middle would, all the time.
enum CreateBarPicture {
    /// What the picture is drawn in; the bar fits it into `shown`.
    private static let side: CGFloat = 44
    private static let shown: CGFloat = 36
    /// Where the pink starts to melt into the glass, so no edge shows.
    private static let solid: CGFloat = 0.8

    /// ⚠️ Registered with its scale: with the appearance alone, the asset
    /// hands it back at 1x, three times as large, and the bubble grows to a
    /// pill 116 pt wide.
    @MainActor static let image: UIImage = {
        let asset = UIImageAsset()
        for style in [UIUserInterfaceStyle.light, .dark] {
            let picture = draw(for: style)
            asset.register(picture, with: UITraitCollection {
                $0.userInterfaceStyle = style
                $0.displayScale = picture.scale
            })
        }
        return asset.image(with: .current)
    }()

    static func draw(for style: UIUserInterfaceStyle) -> UIImage {
        let centre = CGPoint(x: side / 2, y: side / 2)
        let margin = (side - 24) / 2
        return UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { context in
            if style == .light {
                let pink = Palette.prominentGlassTint.resolvedColor(with: UITraitCollection(userInterfaceStyle: style))
                let colors = [pink.cgColor, pink.cgColor, pink.withAlphaComponent(0).cgColor] as CFArray
                if let melt = CGGradient(colorsSpace: nil, colors: colors, locations: [0, solid, 1]) {
                    context.cgContext.drawRadialGradient(
                        melt, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: side / 2, options: []
                    )
                }
            }
            // The size a bar gives its icons, once fitted.
            let size = UIImage.SymbolConfiguration(pointSize: 17 * side / shown, weight: .regular, scale: .large)
            guard let plus = UIImage.symbol(named: "core.plus")?.applyingSymbolConfiguration(size)?
                .withTintColor(.white, renderingMode: .alwaysOriginal) else { return }
            plus.draw(at: CGPoint(x: centre.x - plus.size.width / 2, y: centre.y - plus.size.height / 2))
        }
        .withRenderingMode(.alwaysOriginal)
        .withAlignmentRectInsets(UIEdgeInsets(top: margin, left: margin, bottom: margin, right: margin))
    }
}
