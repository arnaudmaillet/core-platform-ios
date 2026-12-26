import UIKit

public extension UIButton.Configuration {
    /// The configuration of a button that draws no background and no insets:
    /// a glyph, a word or both, to the button's very edges.
    ///
    /// ⚠️ NO ROUNDED CORNER (#2876, #2884): a configured button clips its
    /// content to its background's corner, and the default `.dynamic` corner
    /// style rounds it with the button's height (10.7 pt at the default text
    /// size, 15.7 pt at the app's ceiling). With no insets the glyph sits in
    /// that corner and loses its outer edge on the curve. The background is
    /// clear, so the corner has nothing to round; it is square.
    static func bare() -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = 0
        return configuration
    }

    /// A glyph and a title read as a link in running text, with no insets:
    /// a profile's website (`HeroHeaderView`), the glyph at the footnote
    /// size beside a semibold subheadline title, both in `ink`. Square
    /// corners, or the chain's lower-left end (`core.link`) is cut (`bare`).
    static func inlineLink(symbol: String, ink: UIColor) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.bare()
        configuration.image = UIImage.symbol(named: symbol)
        configuration.imagePadding = Spacing.xs
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        configuration.baseForegroundColor = ink
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
            return attributes
        }
        return configuration
    }
}
