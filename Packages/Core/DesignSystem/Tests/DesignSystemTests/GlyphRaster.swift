import UIKit

/// A glyph's ink on the four edges of its own image (#1566, #2876, #2877),
/// read from one bitmap reused for every image: the image drawn at 3× into
/// its own box, then only its first and last rows and columns are read.
@MainActor
final class GlyphRaster {
    /// The pixels of ink, alpha over 40 (#1566), on each edge of the box.
    struct EdgeInk: Equatable, CustomStringConvertible {
        var top = 0, bottom = 0, left = 0, right = 0
        var isClear: Bool { top == 0 && bottom == 0 && left == 0 && right == 0 }
        var description: String { "top \(top), bottom \(bottom), left \(left), right \(right)" }
    }

    static let scale: CGFloat = 3
    static let threshold: UInt8 = 40
    private let width: Int
    private let height: Int
    private let context: CGContext
    private let bytes: UnsafeMutablePointer<UInt8>

    /// Room for an image of up to `side` points square.
    init?(side: CGFloat = 200) {
        width = Int(side * Self.scale)
        height = Int(side * Self.scale)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ),
              let data = context.data else { return nil }
        self.context = context
        bytes = data.bindMemory(to: UInt8.self, capacity: width * height * 4)
        // UIKit's top-left origin: the first row in memory is the image's top.
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: Self.scale, y: -Self.scale)
    }

    /// `image` drawn into its own box, as an image view's bitmap holds it:
    /// the ink on each of the box's edges.
    func edgeInk(_ image: UIImage) -> EdgeInk? {
        let boxWidth = Int((image.size.width * Self.scale).rounded(.up))
        let boxHeight = Int((image.size.height * Self.scale).rounded(.up))
        guard boxWidth > 1, boxHeight > 1, boxWidth <= width, boxHeight <= height else { return nil }
        context.clear(CGRect(x: 0, y: 0, width: CGFloat(width) / Self.scale, height: CGFloat(height) / Self.scale))
        context.saveGState()
        context.clip(to: CGRect(origin: .zero, size: image.size))
        UIGraphicsPushContext(context)
        image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
        UIGraphicsPopContext()
        context.restoreGState()
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[(y * width + x) * 4 + 3] }
        var ink = EdgeInk()
        for x in 0..<boxWidth {
            if alpha(x, 0) > Self.threshold { ink.top += 1 }
            if alpha(x, boxHeight - 1) > Self.threshold { ink.bottom += 1 }
        }
        for y in 0..<boxHeight {
            if alpha(0, y) > Self.threshold { ink.left += 1 }
            if alpha(boxWidth - 1, y) > Self.threshold { ink.right += 1 }
        }
        return ink
    }
}
