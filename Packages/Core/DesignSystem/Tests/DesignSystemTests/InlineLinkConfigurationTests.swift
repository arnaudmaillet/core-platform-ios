import Testing
import UIKit
@testable import DesignSystem

/// A glyph beside a title with no insets is drawn whole (#2876, the owner
/// 2026-12-12: the profile's website chain "cut flat" at its lower-left end).
///
/// The cause, found here: a configured `UIButton` clips its content to its
/// background's corner, which the default `.dynamic` corner style rounds with
/// the button's height. With no insets the glyph sits in that corner. Each
/// glyph is laid out by UIKit in a button, drawn from the button's layers,
/// and the ink inside its image view's frame compared with the image view
/// drawn alone: a cut glyph loses ink.
@MainActor
struct InlineLinkConfigurationTests {
    nonisolated static let textSizes: [UIContentSizeCategory] = [.large, .extraExtraExtraLarge]

    /// The share of the glyph's ink the button draws: its layers' alpha
    /// inside the image view's frame (2 pt around), over the image view's
    /// own layer drawn alone. 1 when nothing clips it.
    static func drawnShare(of button: UIButton) -> Double? {
        guard let glyph = button.imageView, glyph.image != nil else { return nil }
        func alphaSum(_ view: UIView, crop: CGRect?) -> Double {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 3
            let area = crop ?? glyph.bounds.insetBy(dx: -2, dy: -2)
            let image = UIGraphicsImageRenderer(size: area.size, format: format).image { context in
                context.cgContext.translateBy(x: -area.minX, y: -area.minY)
                view.layer.render(in: context.cgContext)
            }
            guard let cgImage = image.cgImage else { return 0 }
            let width = cgImage.width, height = cgImage.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            guard let context = CGContext(
                data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return 0 }
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            return stride(from: 3, to: pixels.count, by: 4).reduce(0) { $0 + Double(pixels[$1]) }
        }
        let alone = alphaSum(glyph, crop: nil)
        let inPlace = alphaSum(button, crop: glyph.convert(glyph.bounds, to: button).insetBy(dx: -2, dy: -2))
        return alone > 0 ? inPlace / alone : nil
    }

    /// A button holding `configuration` with a title, laid out in `window`.
    static func laidOut(_ configuration: UIButton.Configuration, in window: UIWindow) -> UIButton {
        var configuration = configuration
        configuration.title = "example.com/demo"
        let button = UIButton(configuration: configuration)
        window.addSubview(button)
        button.frame = CGRect(origin: CGPoint(x: 20, y: 100), size: button.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize))
        button.layoutIfNeeded()
        return button
    }

    private func hosting(_ category: UIContentSizeCategory, _ body: (UIWindow) throws -> Void) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.traitOverrides.preferredContentSizeCategory = category
        window.isHidden = false
        defer {
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
            window.layoutIfNeeded()
        }
        try body(window)
    }

    @Test(arguments: textSizes)
    func everyGlyphIsWholeBesideATitle(_ category: UIContentSizeCategory) throws {
        try hosting(category) { window in
            var cut: [String] = []
            for symbol in AppSymbol.allCases {
                let button = Self.laidOut(.inlineLink(symbol: symbol.rawValue, ink: .black), in: window)
                let share = try #require(Self.drawnShare(of: button), "\(symbol.rawValue) draws no glyph")
                if share < 0.995 { cut.append("\(symbol.rawValue) \(share)") }
                button.removeFromSuperview()
            }
            #expect(cut.isEmpty, "at \(category.rawValue), these glyphs are cut beside a title: \(cut)")
        }
    }

    /// The cause, kept as a fact: the same button with UIKit's rounded
    /// corner cuts the chain's end. If UIKit stops clipping there, this
    /// fails, and the square corner can go.
    @Test(arguments: textSizes)
    func aRoundedCornerCutsTheChain(_ category: UIContentSizeCategory) throws {
        try hosting(category) { window in
            var rounded = UIButton.Configuration.inlineLink(symbol: AppSymbol.link.rawValue, ink: .black)
            rounded.cornerStyle = .dynamic
            rounded.background.cornerRadius = UIButton.Configuration.plain().background.cornerRadius
            let button = Self.laidOut(rounded, in: window)
            let share = try #require(Self.drawnShare(of: button))
            #expect(button.layer.cornerRadius > 0 && share < 0.99, "the rounded corner keeps the chain whole: \(share), corner \(button.layer.cornerRadius)")
        }
    }
}
