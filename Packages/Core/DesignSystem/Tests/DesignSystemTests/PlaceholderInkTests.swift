import Testing
import UIKit
@testable import DesignSystem

/// The one ink of an input's placeholder (#3136): by the ground, following
/// the traits, and a text field's words carrying it without losing the
/// field's own size and alignment.
@MainActor
struct PlaceholderInkTests {
    private static let light = UITraitCollection(userInterfaceStyle: .light)
    private static let dark = UITraitCollection(userInterfaceStyle: .dark)

    /// On a page the secondary grey, the names'; over a picture the label's
    /// ink at 70 % (#2913), in both looks.
    @Test func theInkIsTheGrounds() {
        for traits in [Self.light, Self.dark] {
            let page = PlaceholderInk.color(on: .page).resolvedColor(with: traits)
            #expect(page == UIColor.secondaryLabel.resolvedColor(with: traits))
            let media = PlaceholderInk.color(on: .media).resolvedColor(with: traits)
            #expect(media == UIColor.label.resolvedColor(with: traits).withAlphaComponent(0.7))
        }
    }

    /// Readable on its page, and always a step under the typed text: 3:1 or
    /// better, where the system's placeholder grey is at 1.7:1.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func theInkReadsAndStaysUnderTheText(_ style: UIUserInterfaceStyle) {
        let traits = UITraitCollection(userInterfaceStyle: style)
        let words = Self.contrast(PlaceholderInk.color(on: .page), traits)
        #expect(words >= 3, "the placeholder reads at \(words):1")
        #expect(words < Self.contrast(.label, traits) / 2, "it reads as typed text: \(words):1")
        #expect(words > Self.contrast(.placeholderText, traits))
    }

    /// Increase Contrast makes the page's ink stronger, as it does the
    /// system's greys.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func increaseContrastMakesItStronger(_ style: UIUserInterfaceStyle) {
        let normal = UITraitCollection(userInterfaceStyle: style)
        let high = normal.modifyingTraits { $0.accessibilityContrast = .high }
        let before = Self.contrast(PlaceholderInk.color(on: .page), normal)
        let after = Self.contrast(PlaceholderInk.color(on: .page), high)
        #expect(after > before + 0.3, "\(before):1, then \(after):1")
    }

    /// A field's words are drawn as UIKit's own placeholder is — the field's
    /// font and place, set before or after the words, at every text size —
    /// in the one ink.
    @Test(arguments: [true, false])
    func aFieldKeepsItsFontAndAlignment(_ wordsFirst: Bool) throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 300))
        window.isHidden = false
        defer { window.isHidden = true }
        let words = "6-digit code"
        func field(_ y: CGFloat, _ give: (UITextField) -> Void) -> UITextField {
            let field = UITextField(frame: CGRect(x: 16, y: y, width: 320, height: 60))
            if wordsFirst { give(field) }
            field.font = .appFont(forTextStyle: .title3)
            field.adjustsFontForContentSizeCategory = true
            field.textAlignment = .center
            if !wordsFirst { give(field) }
            window.addSubview(field)
            return field
        }
        let plain = field(20) { $0.placeholder = words }
        let inked = field(120) { $0.setPlaceholder(words) }
        #expect(inked.placeholder == words)
        for size in [UIContentSizeCategory.large, .extraExtraExtraLarge] {
            window.traitOverrides.preferredContentSizeCategory = size
            window.updateTraitsIfNeeded()
            window.layoutIfNeeded()
            let expected = try #require(Self.label(words, in: plain))
            let drawn = try #require(Self.label(words, in: inked))
            #expect(drawn.font == expected.font, "\(size.rawValue): \(String(describing: drawn.font))")
            #expect(drawn.frame == expected.frame, "\(size.rawValue): \(drawn.frame) for \(expected.frame)")
            #expect(drawn.textAlignment == expected.textAlignment)
            let ink = drawn.attributedText?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? UIColor
            #expect(ink == PlaceholderInk.color(on: .page))
        }
    }

    @Test func noWordsNoPlaceholder() {
        let field = UITextField()
        field.setPlaceholder("Name")
        field.setPlaceholder(nil)
        #expect(field.placeholder?.isEmpty ?? true)
    }

    // MARK: - Reading

    /// `ink`'s contrast over the page of `traits`, composited.
    private static func contrast(_ ink: UIColor, _ traits: UITraitCollection) -> CGFloat {
        let ground = rgba(.systemBackground, traits)
        let over = rgba(ink, traits)
        let drawn = (0..<3).map { over[$0] * over[3] + ground[$0] * (1 - over[3]) }
        return HeroInk.contrast(HeroInk.luminance(drawn), HeroInk.luminance(Array(ground.prefix(3))))
    }

    private static func rgba(_ colour: UIColor, _ traits: UITraitCollection) -> [CGFloat] {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        colour.resolvedColor(with: traits).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        return [red, green, blue, alpha]
    }

    private static func label(_ words: String, in view: UIView) -> UILabel? {
        if let label = view as? UILabel, label.text == words { return label }
        return view.subviews.lazy.compactMap { Self.label(words, in: $0) }.first
    }
}
