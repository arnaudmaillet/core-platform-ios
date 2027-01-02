import DesignSystem
import UIKit

/// A form's several lines with emotes in them (a post's caption, #3185): the
/// one `FormField`, typed in an `EmoteTextView`, with the emote panel's smiley
/// in its corner and the `:query`, `@` and `#` strips of `EmoteKeyboard`.
///
/// `text` is what is SENT: the emoji and `:code:`s as typed, and a link for
/// each person the words mention (#3134).
public extension FormField {
    static func emotes(_ configuration: Configuration) -> FormField {
        let lines = EmoteFormLines(configuration)
        return FormField(configuration, lines: lines, corner: lines.keyboard.toggleButton)
    }

    /// The same field with nothing in its corner: the screen shows the
    /// keyboard's own buttons itself, on a line over the keys (#3272).
    static func emotesWithKeyboard(_ configuration: Configuration) -> (field: FormField, keyboard: EmoteKeyboard) {
        let lines = EmoteFormLines(configuration)
        return (FormField(configuration, lines: lines, corner: nil), lines.keyboard)
    }
}

final class EmoteFormLines: EmoteTextView, FormLines {
    private let configuration: FormField.Configuration
    private(set) lazy var fit = FormLinesFit(self, for: configuration)
    private(set) lazy var keyboard = EmoteKeyboard(textView: self)

    init(_ configuration: FormField.Configuration) {
        self.configuration = configuration
        super.init(frame: .zero, engine: .shared)
        fit.wordsChanged()
    }

    var words: String {
        get { keyboard.caption }
        set {
            keyboard.show(caption: newValue)
            fit.wordsChanged()
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit.layOut()
    }
}
