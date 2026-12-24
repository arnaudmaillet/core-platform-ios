import UIKit

/// THE ONE INK OF AN INPUT'S PLACEHOLDER (#3136, the owner 2026-12-23): a
/// field asks for it by the ground it stands on, never by a colour. The same
/// words had three greys: black at 70 % in the page's toolbar, which read as
/// typed text; the system's placeholder grey, hard to read (1.7:1), in the
/// composer that opened from it and in the forms; the secondary grey in the
/// search bars.
///
/// | Ground | Ink | On screen |
/// | --- | --- | --- |
/// | `page`: a text post, a conversation, a form, a sheet | the secondary grey, the names' own | (138, 138, 142) on white; about 147 on a white page's glass |
/// | `media`: a photo, a video, the black band under it | the label's ink at 70 % (#2913) | 3:1 at least over a white frame |
///
/// - A hand-drawn placeholder (a label over a text view) takes `color(on:)`.
/// - A text field takes its words through `UITextField.setPlaceholder(_:on:)`.
/// - **A search bar keeps the system's own ink**: it is the secondary grey.
///
/// Both follow the traits: dark mode, and Increase Contrast as the system's
/// greys do. `PlaceholderInkGuardTests` refuses an ink written anywhere else.
public enum PlaceholderInk {
    /// What the input stands on.
    public enum Ground: Equatable, Sendable {
        /// An opaque page, light or dark.
        case page
        /// A picture or a clip, whatever it shows.
        case media
    }

    /// The words' ink on `ground`. Always a step under the typed text.
    public static func color(on ground: Ground) -> UIColor {
        ground == .media ? overMedia : .secondaryLabel
    }

    /// A hint beside the words ("hold for voice", #3014) wears their ink, a
    /// step fainter: the opacity of the VIEW that holds it.
    ///
    /// ⚠️ NOT A FAINTER INK. On glass UIKit draws the secondary grey vibrant,
    /// and every label inside the words' own with it, whatever alpha its ink
    /// has: at 75, 65, 55 or 45 % the hint read as the words did (150 on 253,
    /// the simulator, 2026-12-24).
    public static let hintOpacity: CGFloat = 0.75

    private static let overMedia = UIColor.label.withAlphaComponent(0.7)
}

public extension UITextField {
    /// The field's placeholder, in the one ink (`PlaceholderInk`). Its size
    /// and alignment stay the field's own, set before or after.
    ///
    /// ⚠️ NEVER `placeholder =` AFTER IT, NOR INSTEAD OF IT: UIKit then draws
    /// the words in its own grey again.
    func setPlaceholder(_ words: String?, on ground: PlaceholderInk.Ground = .page) {
        attributedPlaceholder = words.map {
            NSAttributedString(string: $0, attributes: [.foregroundColor: PlaceholderInk.color(on: ground)])
        }
    }
}
