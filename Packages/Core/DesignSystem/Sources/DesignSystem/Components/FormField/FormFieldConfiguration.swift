import UIKit

extension FormField {
    /// What differs from one field to the next, said once. Everything else (the
    /// card, its corner and height, the margins, the inks, the fonts, the error's
    /// place and its voice) is the component's.
    public struct Configuration {
        /// What is typed.
        public enum Kind: Equatable, Sendable {
            /// One line, with a clear button while it is written.
            case line
            /// Several lines: `minimum` of them at rest, growing with the words,
            /// then scrolling once the screen gives no more room, or past
            /// `maximum`. That one is counted at the standard text size: a
            /// larger text scrolls sooner, and never pushes the rest away.
            case lines(minimum: Int = 1, maximum: Int? = nil)
            /// A code: monospaced, centred, with a Paste button.
            case code(Code)
        }

        public enum Code: Equatable, Sendable {
            /// So many digits, filled from Messages or Mail. Only digits stay,
            /// however they were typed or pasted ("482 913").
            case digits(Int)
            /// Letters and digits, as the screen reads them.
            case characters
        }

        /// What the field stands on.
        public enum Ground: Equatable, Sendable {
            /// Its own card, on a grouped (grey) page.
            case card
            /// Its own card, on a plain (white) page.
            case cardOnPlainPage
            /// The row of a list: the row is the ground, never a card in a card.
            case row
            /// The page itself: a screen that is one text (a text post, #3272).
            case page
        }

        /// What a paste longer than the limit does. Typing one character too
        /// many is refused either way.
        public enum LongPaste: Equatable, Sendable {
            /// Nothing goes in: words are never sent without their end.
            case refused
            /// Its beginning goes in, as far as the limit.
            case letsInWhatFits
        }

        /// What it asks of the keyboard.
        public struct Keyboard: Equatable, Sendable {
            public var type: UIKeyboardType
            /// What iOS may fill in (an address, a number, a code).
            public var content: UITextContentType?
            public var capitals: UITextAutocapitalizationType
            /// Correction, spelling and smart punctuation, all together.
            public var corrects: Bool
            public var returnKey: UIReturnKeyType

            public init(
                type: UIKeyboardType = .default, content: UITextContentType? = nil,
                capitals: UITextAutocapitalizationType = .sentences, corrects: Bool = true,
                returnKey: UIReturnKeyType = .default
            ) {
                self.type = type
                self.content = content
                self.capitals = capitals
                self.corrects = corrects
                self.returnKey = returnKey
            }
        }

        public var kind: Kind
        /// What it is, for VoiceOver, and over the card with `showsName`.
        public var name: String
        public var showsName: Bool
        /// The words head what follows them (a post's title): semibold.
        public var isHeading: Bool
        /// The size of the words, in several lines.
        public var textStyle: UIFont.TextStyle
        /// Fixed letters before the typed text ("@").
        public var prefix: String?
        public var placeholder: String?
        /// Under the field, until an error takes its place.
        public var helper: String?
        /// The most characters it takes. What is left is counted under the field.
        public var limit: Int?
        public var longPaste: LongPaste
        public var keyboard: Keyboard
        public var ground: Ground

        public init(
            kind: Kind = .line, name: String, showsName: Bool = false, isHeading: Bool = false,
            textStyle: UIFont.TextStyle = .body, prefix: String? = nil,
            placeholder: String? = nil, helper: String? = nil, limit: Int? = nil,
            longPaste: LongPaste = .refused,
            keyboard: Keyboard = Keyboard(), ground: Ground = .card
        ) {
            self.kind = kind
            self.name = name
            self.showsName = showsName
            self.isHeading = isHeading
            self.textStyle = textStyle
            self.prefix = prefix
            self.placeholder = placeholder
            self.helper = helper
            self.limit = limit
            self.longPaste = longPaste
            self.keyboard = keyboard
            self.ground = ground
        }

        /// A code of digits asks for the number pad and the code iOS received,
        /// whatever the screen says.
        var resolvedKeyboard: Keyboard {
            guard case .code(.digits) = kind else { return keyboard }
            return Keyboard(
                type: .numberPad, content: .oneTimeCode, capitals: .none, corrects: false,
                returnKey: keyboard.returnKey
            )
        }

        var isCode: Bool {
            if case .code = kind { return true }
            return false
        }

        /// `text` as this kind keeps it.
        func cleaned(_ text: String) -> String {
            guard case .code(.digits(let count)) = kind else { return text }
            return String(text.filter(\.isNumber).prefix(count))
        }
    }

    /// The component's numbers, in one place.
    enum Metrics {
        /// The whole field is what a finger taps (#3185).
        static let minimumHeight: CGFloat = 48
        static let codeHeight: CGFloat = 56
        /// The words' margin inside the card. The prefix, the helper, the error
        /// and the count start and end on it.
        static let inset: CGFloat = Spacing.lg
        /// Over and under the words, once the text is larger than 48 pt allows.
        static let verticalInset: CGFloat = 13
        static let codeVerticalInset: CGFloat = 11
        static let prefixGap: CGFloat = 2
        /// After a prefix that ends as a word does ("+33"), which would read on.
        static let wordPrefixGap: CGFloat = Spacing.sm
        static let footGap: CGFloat = Spacing.sm
        /// In a row the message stands on the row too: close under the words,
        /// in the room the row's height left there, then the row's own end.
        static let rowFootGap: CGFloat = -Spacing.sm
        static let rowFootEnd: CGFloat = Spacing.md
        /// A line at the standard text size: what `lines(maximum:)` counts in.
        static let standardLine: CGFloat = 22
        /// The button in the corner of several lines, and its room.
        static let cornerSide: CGFloat = 30
        static let nameGap: CGFloat = Spacing.sm
        static let codeSize: CGFloat = 28
        static let digitSpacing: CGFloat = 7
        static let characterSize: CGFloat = 22
        static let characterSpacing: CGFloat = 2
    }
}

/// How much of what is typed or pasted a limit lets in.
enum FormFieldLimit {
    /// What may go in `range` of `text` for `replacement`: all of it, its
    /// beginning, or nothing. What was already written is never cut.
    static func fitting(_ replacement: String, in range: NSRange, of text: String, limit: Int) -> String {
        let whole = text as NSString
        guard NSMaxRange(range) <= whole.length else { return replacement }
        func count(with words: String) -> Int { whole.replacingCharacters(in: range, with: words).count }
        guard !replacement.isEmpty, count(with: replacement) > limit else { return replacement }
        var kept = replacement.prefix(max(0, limit - count(with: "")))
        // Two characters can join into one, or part: measured, never assumed.
        while !kept.isEmpty, count(with: String(kept)) > limit { kept = kept.dropLast() }
        return String(kept)
    }
}
