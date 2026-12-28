import UIKit

/// The ink of type that stands ON a photograph — white over a dark one, black
/// over a light one, the same in both appearances: no page colour survives an
/// arbitrary picture. Whoever draws the type says which (`Tone`).
///
/// A hero header's banner needs none: its picture melts into the page
/// (`PageFade`) and the type on it wears the page's own ink.
public enum HeroInk {
    /// Which ink a block of type on a picture wears.
    public enum Tone: Equatable, Sendable {
        /// White ink, for a dark picture.
        case light
        /// Black ink, for a light picture.
        case dark

        /// The headline's ink: a name, a counter's value.
        public var primary: UIColor { self == .light ? .white : .black }
        /// A second line's — a handle, a caption: the SAME opaque ink; its
        /// step below the headline is the type's (size, weight), not the
        /// colour's.
        ///
        /// ⚠️ It was the ink at 0.85. Over an even ground, the better of
        /// black and white at 0.85 bottoms out at 3.96:1 (a ground around
        /// sRGB 0.45); only opaque inks keep every ground at or above 4.58:1.
        public var secondary: UIColor { primary }
    }

    /// WCAG relative luminance of an sRGB colour.
    public static func luminance(_ rgb: [CGFloat]) -> CGFloat {
        luminance(red: rgb[0], green: rgb[1], blue: rgb[2])
    }

    /// The same, channel by channel — no array to build per pixel.
    @inline(__always)
    public static func luminance(red: CGFloat, green: CGFloat, blue: CGFloat) -> CGFloat {
        func linear(_ channel: CGFloat) -> CGFloat {
            let c = max(0, min(channel, 1))
            return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// WCAG contrast ratio of two relative luminances.
    public static func contrast(_ a: CGFloat, _ b: CGFloat) -> CGFloat {
        (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    /// `page` at 0, `picture` at 1, blended in between — for type whose
    /// picture fades away under it on a scroll (white kept over a light page
    /// would vanish). Resolved per appearance, so a mid-fade colour still
    /// follows a style flip; the ends are the colours themselves.
    public static func blend(page: UIColor, picture: UIColor, onPicture t: CGFloat) -> UIColor {
        if t <= 0 { return page }
        if t >= 1 { return picture }
        return UIColor { traits in
            var from = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
            var to = from
            page.resolvedColor(with: traits).getRed(&from.r, green: &from.g, blue: &from.b, alpha: &from.a)
            picture.resolvedColor(with: traits).getRed(&to.r, green: &to.g, blue: &to.b, alpha: &to.a)
            return UIColor(
                red: from.r + (to.r - from.r) * t,
                green: from.g + (to.g - from.g) * t,
                blue: from.b + (to.b - from.b) * t,
                alpha: from.a + (to.a - from.a) * t
            )
        }
    }

    /// A soft shadow of the OPPOSITE tone under the type: black under white,
    /// a lighter touch of white under black (a dark halo reads as a glow, a
    /// light one as an engraving, so it is kept fainter). It holds a glyph's
    /// edge where the picture puts its own tone right behind it. Scaled by
    /// how much of the ink is the picture's; none at all on the page. (The
    /// contrast instrument hides the labels, shadows and all, so it never
    /// counts in the numbers.)
    ///
    /// ⚠️ RASTERIZED WHILE IT CASTS. A text shadow has no `shadowPath` to
    /// give: its shape is the glyphs' alpha, which the render server draws
    /// OFFSCREEN for every frame the label is composited — and a scroll
    /// moves the label on every frame. Each is a
    /// render pass of its own per frame (`HeroScrollFrameProbe` counts
    /// them). Rasterized,
    /// the label and its shadow are drawn offscreen once and moved as a
    /// bitmap until the text or its ink changes — at the screen's own
    /// scale, kept in step with the label's traits so it is never drawn
    /// soft.
    @MainActor public static func applyShadow(to label: UILabel, tone: Tone, onPicture t: CGFloat) {
        label.layer.shadowColor = (tone == .light ? UIColor.black : UIColor.white).cgColor
        label.layer.shadowOffset = CGSize(width: 0, height: tone == .light ? 1 : 0.5)
        label.layer.shadowRadius = 3
        let strength: CGFloat = tone == .light ? 0.3 : 0.2
        label.layer.shadowOpacity = Float(strength * max(0, min(t, 1)))
        let casts = label.layer.shadowOpacity > 0
        label.layer.shouldRasterize = casts
        guard casts else { return }
        rasterizeAtDisplayScale(label)
    }

    /// Keeps `label`'s rasterization at its screen's scale — read now, and
    /// again whenever its traits say the scale changed (off a window a view
    /// reports no scale; it learns it on the way in).
    @MainActor private static func rasterizeAtDisplayScale(_ label: UILabel) {
        func apply(_ label: UILabel) {
            let scale = label.traitCollection.displayScale
            label.layer.rasterizationScale = scale > 0 ? scale : UITraitCollection.current.displayScale
        }
        apply(label)
        // Once per label: the layer carries the mark (a key-value slot any
        // `CALayer` has), so no global table is needed.
        let mark = "heroInk.rasterizationFollowsScale"
        guard label.layer.value(forKey: mark) == nil else { return }
        label.layer.setValue(true, forKey: mark)
        label.registerForTraitChanges([UITraitDisplayScale.self]) { (label: UILabel, _) in
            apply(label)
        }
    }
}

#if DEBUG
/// WCAG contrast of a label against what is actually drawn behind it.
public struct HeroInkContrast: CustomStringConvertible, Sendable {
    /// The worst pixel — the number a guideline asks about.
    public var min: CGFloat
    /// The typical pixel.
    public var median: CGFloat
    public var description: String { String(format: "min %.2f median %.2f", min, median) }
}

extension HeroInk {
    /// Measures each of `labels` against the pixels `container` renders
    /// behind it: the container is drawn over `background` with the labels
    /// hidden, and every pixel under a label's TEXT (not its full frame) is
    /// compared with the label's ink composited over that pixel. Used by the
    /// headers' tests and their `-…-ink-audit` launch arguments.
    @MainActor public static func debugContrast(
        of labels: [UILabel], in container: UIView, over background: UIColor
    ) -> [HeroInkContrast]? {
        container.layoutIfNeeded()
        let size = container.bounds.size
        guard size.width > 0, size.height > 0 else { return nil }
        let alphas = labels.map { $0.alpha }
        labels.forEach { $0.alpha = 0 }
        defer { zip(labels, alphas).forEach { $0.alpha = $1 } }

        let width = Int(size.width.rounded(.up))
        let height = Int(size.height.rounded(.up))
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }
        // UIKit's top-left origin, so a pixel's row is its y in points.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let traits = container.traitCollection
        context.setFillColor(background.resolvedColor(with: traits).cgColor)
        context.fill(CGRect(origin: .zero, size: size))
        container.layer.render(in: context)
        guard let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return nil }

        func luminance(_ rgb: [CGFloat]) -> CGFloat {
            let linear = rgb.map { channel -> CGFloat in
                let c = Swift.max(0, Swift.min(channel, 1))
                return c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear[0] + 0.7152 * linear[1] + 0.0722 * linear[2]
        }

        return labels.map { label in
            let text = label.textRect(forBounds: label.bounds, limitedToNumberOfLines: label.numberOfLines)
            let rect = label.convert(text, to: container).integral
                .intersection(CGRect(x: 0, y: 0, width: width, height: height))
            var ink = (r: CGFloat(0), g: CGFloat(0), b: CGFloat(0), a: CGFloat(0))
            label.textColor.resolvedColor(with: traits).getRed(&ink.r, green: &ink.g, blue: &ink.b, alpha: &ink.a)
            var ratios: [CGFloat] = []
            if !rect.isNull {
                for y in Int(rect.minY)..<Int(rect.maxY) {
                    for x in Int(rect.minX)..<Int(rect.maxX) {
                        let offset = y * width * 4 + x * 4
                        let back = (0..<3).map { CGFloat(data[offset + $0]) / 255 }
                        let front = zip([ink.r, ink.g, ink.b], back).map { $0 * ink.a + $1 * (1 - ink.a) }
                        let a = luminance(front)
                        let b = luminance(back)
                        ratios.append((Swift.max(a, b) + 0.05) / (Swift.min(a, b) + 0.05))
                    }
                }
            }
            ratios.sort()
            guard let worst = ratios.first else { return HeroInkContrast(min: 0, median: 0) }
            return HeroInkContrast(min: worst, median: ratios[ratios.count / 2])
        }
    }
}
#endif
