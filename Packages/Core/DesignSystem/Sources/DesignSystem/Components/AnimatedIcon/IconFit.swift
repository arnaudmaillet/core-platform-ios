import UIKit

/// Where a symbol stands in its image, in the owner's 64 grid (#3179): what
/// puts an animation's first and last image exactly on today's symbol, at
/// whatever size a site draws it.
///
/// Measured, never typed: the ink's area gives the scale and its centre of
/// mass the place, so a symbol the system snaps to its own pixels is followed
/// to a hundredth of a point, and a redrawn symbol needs no new number.
struct IconFit {
    /// The symbol's image size.
    let size: CGSize
    let insets: UIEdgeInsets
    /// From the grid to the image.
    let place: CGAffineTransform

    @MainActor private static var known: [String: IconFit] = [:]

    @MainActor
    static func of(
        _ symbol: AnimatedIcon.Symbol, outline: Bool = false, _ configuration: UIImage.SymbolConfiguration, traits: UITraitCollection
    ) -> IconFit? {
        guard let motion = IconMotion.of(symbol),
              let image = (outline ? symbol.drawing : symbol.still).image(configuration.withTraitCollection(traits) as? UIImage.SymbolConfiguration ?? configuration)
        else { return nil }
        let scale = max(traits.displayScale, 1)
        let key = "\(symbol.rawValue) \(outline) \(image.size) \(image.symbolConfiguration.map(String.init(describing:)) ?? "") \(scale)"
        if let fit = known[key] { return fit }
        // The still symbol's own drawing in the animation: "on" at its end,
        // or a plain motion at its start.
        guard let (still, at) = (outline ? motion.motions["tapOutline"].map { ($0, 0) } : nil) ?? motion.motions["fill"].map({ ($0, $0.frames) }) ?? motion.motions["tap"].map({ ($0, 0) }),
              let drawn = Ink.measured(size: image.size, scale: scale, { _ in
                  image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
              }),
              let grid = Ink.measured(size: CGSize(width: 64, height: 64), scale: 6, { context in
                  let black = UIColor.black.cgColor
                  motion.draw(still, image: at, rest: black, on: black, in: context)
              })
        else { return nil }
        let unit = (drawn.area / grid.area).squareRoot()
        let fit = IconFit(
            size: image.size, insets: image.alignmentRectInsets,
            place: CGAffineTransform(
                a: unit, b: 0, c: 0, d: unit, tx: drawn.centre.x - unit * grid.centre.x, ty: drawn.centre.y - unit * grid.centre.y
            )
        )
        known[key] = fit
        return fit
    }

    /// How much ink a drawing has, and its centre of mass, in points.
    private struct Ink {
        let area: CGFloat
        let centre: CGPoint

        static func measured(size: CGSize, scale: CGFloat, _ draw: (CGContext) -> Void) -> Ink? {
            let width = Int((size.width * scale).rounded(.up)), height = Int((size.height * scale).rounded(.up))
            guard width > 0, height > 0, let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ), let data = context.data else { return nil }
            context.translateBy(x: 0, y: CGFloat(height))
            context.scaleBy(x: scale, y: -scale)
            UIGraphicsPushContext(context)
            draw(context)
            UIGraphicsPopContext()
            let bytes = data.assumingMemoryBound(to: UInt8.self)
            var sum = 0, across = 0, down = 0
            for y in 0 ..< height {
                for x in 0 ..< width {
                    let alpha = Int(bytes[(y * width + x) * 4 + 3])
                    sum += alpha
                    across += alpha * (2 * x + 1)
                    down += alpha * (2 * y + 1)
                }
            }
            guard sum > 0 else { return nil }
            let half = 2 * scale * CGFloat(sum)
            return Ink(area: CGFloat(sum) / 255 / (scale * scale), centre: CGPoint(x: CGFloat(across) / half, y: CGFloat(down) / half))
        }
    }
}
