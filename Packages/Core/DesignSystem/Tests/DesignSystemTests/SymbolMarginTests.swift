import Testing
import UIKit
@testable import DesignSystem

/// ⚠️ A CUSTOM SYMBOL KEEPS ITS INK INSIDE ITS IMAGE, ON ALL FOUR SIDES (#1566,
/// #2876, #2877).
///
/// - #1566 (the owner 2026-10-22: "the comment heart looks clipped"): the
///   SVGs had their margin guides ON the outline's extents, so the outline's
///   anti-aliased edge fell outside the image and the heart's lobes came out
///   flat at 12 pt. Every glyph now keeps a 4-unit side margin.
/// - #2876: the test read only the left and right columns. It reads the top
///   and bottom rows too.
/// - #2877: at the sizes the app asks for: three point sizes (12, 17, 34) at
///   the three scales and the weights the app uses, and the text styles a
///   glyph sits beside (footnote, subheadline, body, headline, and body at
///   the large scale, a bar's) at the default text size and the app's
///   ceiling (XXXL).
///
/// Every case of `AppSymbol` runs, so a glyph added later is held to it with
/// no extra line. One bitmap is reused for every render, and only the edges
/// are read.
@MainActor
struct SymbolMarginTests {
    /// The configurations a glyph is drawn at, by name.
    static let configurations: [(String, UIImage.SymbolConfiguration)] = {
        var all: [(String, UIImage.SymbolConfiguration)] = []
        let scales: [(String, UIImage.SymbolScale)] = [("small", .small), ("medium", .medium), ("large", .large)]
        let weights: [(String, UIImage.SymbolWeight)] = [("regular", .regular), ("semibold", .semibold), ("bold", .bold)]
        for size: CGFloat in [12, 17, 34] {
            for (scaleName, scale) in scales {
                for (weightName, weight) in weights {
                    all.append(("\(Int(size)) pt \(weightName) \(scaleName)", UIImage.SymbolConfiguration(pointSize: size, weight: weight, scale: scale)))
                }
            }
        }
        let styles: [(String, UIFont.TextStyle)] = [("footnote", .footnote), ("subheadline", .subheadline), ("body", .body), ("headline", .headline)]
        let sizes: [(String, UIContentSizeCategory)] = [("default", .large), ("XXXL", .extraExtraExtraLarge)]
        for (sizeName, category) in sizes {
            let traits = UITraitCollection(preferredContentSizeCategory: category)
            for (styleName, style) in styles {
                for (scaleName, scale) in scales {
                    let configuration = UIImage.SymbolConfiguration(textStyle: style, scale: scale).withTraitCollection(traits)
                    all.append(("\(styleName) \(scaleName) at \(sizeName)", configuration))
                }
                // The app's own type scale (`AppSymbol.textStyle`).
                let app = UIImage.SymbolConfiguration(font: .appFont(forTextStyle: style, compatibleWith: traits))
                all.append(("app \(styleName) at \(sizeName)", app))
            }
        }
        return all
    }()

    @Test(arguments: AppSymbol.allCases)
    func noOutlineTouchesAnyEdgeOfItsImage(_ symbol: AppSymbol) throws {
        let raster = try #require(GlyphRaster())
        var clipped: [String] = []
        for (name, configuration) in Self.configurations {
            let image = try #require(symbol.image(configuration), "\(symbol.rawValue) at \(name)")
            let ink = try #require(raster.edgeInk(image), "\(symbol.rawValue) at \(name): \(image.size)")
            if !ink.isClear { clipped.append("\(name) (\(ink))") }
        }
        #expect(clipped.isEmpty, "\(symbol.rawValue) touches its image's edge, so its ink is cut there: \(clipped)")
    }
}
