import Testing
import UIKit
@testable import DesignSystem

/// ⚠️ A CUSTOM SYMBOL KEEPS ITS INK INSIDE ITS IMAGE (#1566, #2876). Their
/// SVGs had their margin guides ON the outline's extents, so the outline's
/// anti-aliased edge fell outside the rendered image and was lost: at 12 pt
/// the heart's lobes came out flat (the owner 2026-10-22: "the comment heart
/// looks clipped"). Apple's symbols keep a margin; ours now do.
///
/// #2876: the test read only the left and right columns, so a glyph cut at
/// its top or bottom passed. It reads all four edges.
@MainActor
struct SymbolMarginTests {
    /// Pixels of ink on the image's first and last rows and columns, rendered at 3×.
    private func edgeInk(_ image: UIImage) -> (top: Int, bottom: Int, left: Int, right: Int) {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 3
        let rendered = UIGraphicsImageRenderer(size: image.size, format: format).image { _ in
            image.withTintColor(.black, renderingMode: .alwaysOriginal).draw(at: .zero)
        }
        guard let cg = rendered.cgImage, let data = cg.dataProvider?.data,
              let bytes = CFDataGetBytePtr(data) else { return (0, 0, 0, 0) }
        let bytesPerPixel = cg.bitsPerPixel / 8
        func alpha(_ x: Int, _ y: Int) -> UInt8 { bytes[y * cg.bytesPerRow + x * bytesPerPixel + 3] }
        var top = 0, bottom = 0, left = 0, right = 0
        for y in 0..<cg.height {
            if alpha(0, y) > 40 { left += 1 }
            if alpha(cg.width - 1, y) > 40 { right += 1 }
        }
        for x in 0..<cg.width {
            if alpha(x, 0) > 40 { top += 1 }
            if alpha(x, cg.height - 1) > 40 { bottom += 1 }
        }
        return (top, bottom, left, right)
    }

    @Test(arguments: AppSymbol.allCases)
    func noOutlineTouchesAnyEdgeOfItsImage(_ symbol: AppSymbol) throws {
        let configurations: [(String, UIImage.SymbolConfiguration)] = [
            ("12 pt regular", UIImage.SymbolConfiguration(pointSize: 12, weight: .regular)),
            ("12 pt semibold", UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)),
            // The profile's website (#2876): a footnote glyph at a button's large scale.
            ("footnote large", UIImage.SymbolConfiguration(textStyle: .footnote, scale: .large)),
        ]
        for (name, configuration) in configurations {
            let image = try #require(symbol.image(configuration))
            let ink = edgeInk(image)
            #expect(ink.top == 0 && ink.bottom == 0 && ink.left == 0 && ink.right == 0, "\(symbol.rawValue) at \(name) is clipped: \(ink)")
        }
    }
}
