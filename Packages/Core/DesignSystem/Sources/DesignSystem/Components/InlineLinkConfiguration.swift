import UIKit

public extension UIButton.Configuration {
    /// A glyph and a title read as a link in running text, with no insets:
    /// a profile's website (`HeroHeaderView`), the glyph at the footnote
    /// size beside a semibold subheadline title, both in `ink`.
    ///
    /// ⚠️ NO ROUNDED CORNER (#2876): a configured button clips its content to
    /// its background's corner, and the default `.dynamic` corner style rounds
    /// it with the button's height (10.7 pt at the default text size, 15.7 pt
    /// at the app's ceiling). With no insets the glyph sits in that corner:
    /// the chain's lower-left end (`core.link`) was cut on the curve. The
    /// background is clear, so the corner has nothing to round; it is square.
    static func inlineLink(symbol: String, ink: UIColor) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.image = UIImage.symbol(named: symbol)
        configuration.imagePadding = Spacing.xs
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(textStyle: .footnote)
        configuration.baseForegroundColor = ink
        configuration.contentInsets = .zero
        configuration.cornerStyle = .fixed
        configuration.background.cornerRadius = 0
        configuration.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { attributes in
            var attributes = attributes
            attributes.font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
            return attributes
        }
        return configuration
    }
}
