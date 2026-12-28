import Testing
import UIKit
@testable import DesignSystem

/// The one field of a form (#3185): what it keeps, what it says and where its
/// parts stand.
@MainActor
struct FormFieldTests {
    typealias Config = FormField.Configuration

    /// `field` on a page `width` wide, at a text size, laid out.
    private func onAPage(
        _ configuration: Config, width: CGFloat = 375, size: UIContentSizeCategory = .large,
        _ body: (FormField, UIWindow) throws -> Void
    ) rethrows {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: width, height: 700))
        window.traitOverrides.preferredContentSizeCategory = size
        window.isHidden = false
        let field = FormField(configuration)
        field.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(field)
        NSLayoutConstraint.activate([
            field.topAnchor.constraint(equalTo: window.topAnchor, constant: 40),
            field.leadingAnchor.constraint(equalTo: window.leadingAnchor, constant: 16),
            field.trailingAnchor.constraint(equalTo: window.trailingAnchor, constant: -16),
        ])
        window.updateTraitsIfNeeded()
        window.layoutIfNeeded()
        defer {
            field.removeFromSuperview()
            window.isHidden = true
        }
        try body(field, window)
    }

    /// Types `words` at the end, as UIKit does: it asks first.
    private func type(_ words: String, in field: FormField, at place: Int? = nil) {
        let start = place ?? (field.text as NSString).length
        let range = NSRange(location: start, length: 0)
        guard field.letsIn(words, in: range) else { return }
        field.input.words = (field.input.words as NSString).replacingCharacters(in: range, with: words)
        field.wordsChanged()
    }

    // MARK: - What it keeps

    @Test func aWordTypedIsToldOnceAndOneSetByTheScreenIsNot() {
        let field = FormField(.init(name: "Name"))
        var told: [String] = []
        field.onChange = { told.append($0) }
        field.text = "Nora"
        #expect(told.isEmpty)
        type("!", in: field)
        #expect(told == ["Nora!"])
    }

    /// UIKit's own events reach the screen: typing, the clear button and a
    /// paste send `editingChanged`, the return key `editingDidEndOnExit`.
    @Test func theInputsEventsReachTheScreen() throws {
        let field = FormField(.init(name: "Name"))
        let line = try #require(field.input as? UITextField)
        var told: [String] = []
        var returned = 0
        field.onChange = { told.append($0) }
        field.onReturn = { returned += 1 }
        line.text = "Nora"
        line.sendActions(for: .editingChanged)
        line.sendActions(for: .editingDidEndOnExit)
        #expect(told == ["Nora"])
        #expect(returned == 1)
    }

    @Test(arguments: [("482 913", "482913"), ("48a29", "4829"), ("48291377", "482913"), ("", "")])
    func aCodeKeepsItsDigitsOnly(typed: String, kept: String) {
        let field = FormField(.init(kind: .code(.digits(6)), name: "Code"))
        type(typed, in: field)
        #expect(field.text == kept)
        field.text = typed
        #expect(field.text == kept, "set by the screen")
    }

    @Test func aPasteThroughTheButtonIsCleanedToo() throws {
        let field = FormField(.init(kind: .code(.digits(6)), name: "Code"))
        var told: [String] = []
        field.onChange = { told.append($0) }
        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        pasteboard.string = " 482 913\n"
        try #require(field.input as? UITextField).paste(from: pasteboard)
        #expect(told == ["482913"])
        #expect(field.pasteButton?.accessibilityLabel == "Paste")
    }

    // MARK: - Its limit

    @Test(arguments: [
        ("abc", NSRange(location: 3, length: 0), "de", 5, "de"),
        ("abc", NSRange(location: 3, length: 0), "def", 5, "de"),
        ("abcde", NSRange(location: 2, length: 0), "x", 5, ""),
        ("abcde", NSRange(location: 1, length: 2), "xyz", 5, "xy"),
        ("abcde", NSRange(location: 1, length: 2), "", 5, ""),
        ("ab", NSRange(location: 2, length: 0), "👨‍👩‍👧👍👍", 4, "👨‍👩‍👧👍"),
        // Already over: words can leave it, none can come in.
        ("abcdef", NSRange(location: 6, length: 0), "g", 5, ""),
    ])
    func aLimitLetsInWhatFits(text: String, range: NSRange, typed: String, limit: Int, kept: String) {
        #expect(FormFieldLimit.fitting(typed, in: range, of: text, limit: limit) == kept)
    }

    /// Unless the field asks for what fits, words are never sent without
    /// their end: a paste too long changes nothing.
    @Test(arguments: [Config.Kind.line, .lines()])
    func aPasteTooLongIsRefusedWhole(_ kind: Config.Kind) {
        let field = FormField(.init(kind: kind, name: "Bio", limit: 5))
        var told: [String] = []
        field.onChange = { told.append($0) }
        type("abc", in: field)
        type("XYZ", in: field, at: 1)
        type("XYZ", in: field)
        #expect(field.text == "abc")
        #expect(field.count.text == "2")
        type("de", in: field)
        type("f", in: field)
        #expect(field.text == "abcde")
        #expect(told == ["abc", "abcde"])
    }

    /// In the middle of a full text nothing goes in, and its end stays.
    @Test(arguments: [Config.Kind.line, .lines()])
    func aFullFieldLosesNothing(_ kind: Config.Kind) {
        let field = FormField(.init(kind: kind, name: "Bio", limit: 5, longPaste: .letsInWhatFits))
        var told: [String] = []
        field.onChange = { told.append($0) }
        type("abc", in: field)
        #expect(field.count.text == "2")
        type("XYZ", in: field, at: 1)
        #expect(field.text == "aXYbc", "what fits of a paste, where it was pasted")
        type("Z", in: field, at: 0)
        #expect(field.text == "aXYbc")
        #expect(told == ["abc", "aXYbc"])
        #expect(field.count.text == "0")
        #expect(field.count.accessibilityLabel == "0 characters left")
    }

    // MARK: - Its error

    /// Under the field in the helper's place, in the input's words for
    /// VoiceOver, and said once however often it is given again.
    @Test func anErrorTakesTheHelpersPlaceAndIsSaidOnce() {
        let field = FormField(.init(name: "Email", helper: "We send a code."))
        var said: [String] = []
        field.announce = { said.append($0) }
        #expect(field.message.text == "We send a code.")
        field.error = "Taken."
        field.error = "Taken."
        #expect(field.message.text == "Taken.")
        #expect(field.message.textColor == .systemRed)
        #expect(field.input.accessibilityHint == "Taken.")
        #expect(said == ["Taken."])
        field.error = nil
        #expect(field.message.text == "We send a code.")
        #expect(field.message.textColor == .secondaryLabel)
        #expect(field.input.accessibilityHint == nil)
    }

    /// Typing takes it away, unless the screen gives it again: then nothing
    /// moves and nothing is said twice.
    @Test func typingTakesTheErrorAwayUnlessItStillHolds() {
        let field = FormField(.init(name: "Username"))
        var said: [String] = []
        field.announce = { said.append($0) }
        field.onChange = { [weak field] words in
            if words.contains("!") { field?.error = "Letters only." }
        }
        type("a!", in: field)
        type("!", in: field)
        #expect(field.error == "Letters only.")
        #expect(said == ["Letters only."])
        field.text = "a"
        #expect(field.error == "Letters only.", "the screen's own change is not a correction")
        type("b", in: field)
        #expect(field.error == nil)
    }

    // MARK: - The keyboard

    @Test func theKeyboardIsTheOneAskedFor() throws {
        let field = FormField(.init(
            name: "Email", keyboard: .init(
                type: .emailAddress, content: .emailAddress, capitals: .none, corrects: false, returnKey: .next
            )
        ))
        let line = try #require(field.input as? UITextField)
        #expect(line.keyboardType == .emailAddress)
        #expect(line.textContentType == .emailAddress)
        #expect(line.autocapitalizationType == .none)
        #expect(line.autocorrectionType == .no)
        #expect(line.returnKeyType == .next)
        let words = try #require(FormField(.init(kind: .lines(), name: "Bio")).input as? UITextView)
        #expect(words.autocorrectionType == .default)
        #expect(words.autocapitalizationType == .sentences)
        let code = try #require(FormField(.init(kind: .code(.digits(6)), name: "Code")).input as? UITextField)
        #expect(code.keyboardType == .numberPad)
        #expect(code.textContentType == .oneTimeCode)
    }

    // MARK: - Its look

    /// 48 pt at least, a code 56, and taller with the text.
    @Test func itsHeightHasAFloorAndFollowsTheText() {
        for (kind, floor) in [(Config.Kind.line, 48.0), (.lines(), 48), (.code(.digits(6)), 56), (.code(.characters), 56)] {
            onAPage(.init(kind: kind, name: "Field")) { field, _ in
                #expect(abs(field.ground.frame.height - floor) < 0.5, "\(kind): \(field.ground.frame.height)")
                #expect(abs(field.bounds.height - floor) < 0.5, "an empty foot takes room: \(field.bounds.height)")
            }
            onAPage(.init(kind: kind, name: "Field"), size: .extraExtraExtraLarge) { field, _ in
                #expect(field.ground.frame.height > floor - 0.5)
                #expect(field.input.frame.height >= Self.lineHeight(field) + 20, "\(kind) is tight")
            }
        }
    }

    /// The prefix, the name, the helper and the count on the typed words' lines.
    @Test(arguments: [320.0, 375, 440])
    func everythingStartsAndEndsOnTheWordsMargin(_ width: CGFloat) throws {
        let configuration = Config(
            name: "Username", showsName: true, prefix: "@", helper: "Letters, numbers, dots and underscores only.",
            limit: 30
        )
        onAPage(configuration, width: width) { field, _ in
            let inset = FormField.textInset
            let prefix = Self.labels(in: field.ground).first { $0.text == "@" }
            let name = Self.labels(in: field).first { $0.text == "Username" }
            for label in [prefix, name, field.message] {
                #expect(abs(Self.frame(label, in: field).minX - inset) < 0.5, "\(label?.text ?? "none")")
            }
            #expect(abs(Self.frame(field.count, in: field).maxX - (field.bounds.width - inset)) < 0.5)
            #expect(abs(Self.frame(field.input, in: field).minX - Self.frame(prefix, in: field).maxX) <= 2.5)
            #expect(field.message.frame.maxX < field.count.frame.minX)
        }
        // Without a prefix, the words themselves.
        onAPage(.init(name: "Name"), width: width) { field, _ in
            #expect(field.input.frame.minX == FormField.textInset)
        }
    }

    /// In a list the row is the ground: no card, no margin of its own.
    @Test func aRowWearsNoCard() {
        onAPage(.init(name: "Word", ground: .row)) { field, _ in
            #expect(field.ground.backgroundColor == nil)
            #expect(field.ground.layer.cornerRadius == 0)
            #expect(field.input.frame.minX == 0)
            #expect(field.bounds.height == 48)
        }
        onAPage(.init(name: "Word")) { field, _ in
            #expect(field.ground.backgroundColor == Surface.card)
            #expect(field.ground.layer.cornerRadius > 20)
        }
    }

    /// The digits stand in the middle of the card, over one dot each, and all
    /// six fit beside Paste on the narrowest screen at the largest text.
    @Test(arguments: [320.0, 375], [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func aCodesDigitsAreCentredOverTheirDots(_ width: CGFloat, _ size: UIContentSizeCategory) throws {
        try onAPage(.init(kind: .code(.digits(6)), name: "Code"), width: width, size: size) { field, window in
            let line = try #require(field.input as? FormLineInput)
            let written = 6 * line.digitPitch - FormField.Metrics.digitSpacing
            #expect(abs(line.frame.minX + written / 2 - field.ground.bounds.midX) < 1)
            let paste = try #require(field.pasteButton)
            #expect(line.frame.minX + written < paste.frame.minX + 4, "\(line.frame) under Paste \(paste.frame)")
            #expect(line.dotCount == 6)
            field.text = "482"
            window.layoutIfNeeded()
            #expect(line.dotCount == 3)
            // The text is as wide as the dots say.
            let typed = ("482" as NSString).size(withAttributes: line.defaultTextAttributes).width
            #expect(abs(typed - 3 * line.digitPitch) < 0.5, "\(typed) for \(3 * line.digitPitch)")
        }
    }

    /// A dot goes in the frame its digit comes: nothing of the dots moves.
    @Test func aDigitTypedAnimatesNoDot() throws {
        try onAPage(.init(kind: .code(.digits(6)), name: "Code")) { field, window in
            let line = try #require(field.input as? FormLineInput)
            // On screen first: a layer never shown animates nothing.
            CATransaction.flush()
            for (typed, left) in [("4", 5), ("8", 4), ("2913", 0)] {
                type(typed, in: field)
                window.layoutIfNeeded()
                #expect(line.dotCount == left)
                #expect((line.dots.animationKeys() ?? []) == [])
            }
            // The colour changes with the page's look.
            window.overrideUserInterfaceStyle = window.traitCollection.userInterfaceStyle == .dark ? .light : .dark
            window.updateTraitsIfNeeded()
            window.layoutIfNeeded()
            #expect((line.dots.animationKeys() ?? []) == [])
        }
    }

    @Test func anInviteCodeFitsTheNarrowestScreen() throws {
        try onAPage(
            .init(kind: .code(.characters), name: "Invite code", placeholder: "XXXXX-XXXXX"),
            width: 320, size: .extraExtraExtraLarge
        ) { field, _ in
            let line = try #require(field.input as? FormLineInput)
            let code = ("K7M2Q-9XRTD" as NSString).size(withAttributes: line.defaultTextAttributes).width
            #expect(code <= line.bounds.width, "\(code) in \(line.bounds.width)")
            let paste = try #require(field.pasteButton)
            #expect(line.frame.maxX <= paste.frame.minX + 0.5)
            #expect(abs(paste.frame.maxX - field.ground.bounds.maxX) < 0.5)
        }
        try onAPage(.init(kind: .code(.characters), name: "Invite code", placeholder: "XXXXX-XXXXX")) { field, _ in
            let line = try #require(field.input as? FormLineInput)
            #expect(abs(line.frame.midX - field.ground.bounds.midX) < 1, "off the middle where there is room")
        }
    }

    // MARK: - Several lines

    /// It grows with its words, keeps its placeholder on the first line, then
    /// scrolls where the screen gives no more.
    @Test func severalLinesGrowThenScroll() throws {
        try onAPage(.init(kind: .lines(minimum: 3), name: "Bio", placeholder: "About you")) { field, window in
            let lines = try #require(field.input as? FormLinesInput)
            let rest = field.ground.frame.height
            #expect(rest >= 3 * Self.lineHeight(field) + 25)
            #expect(!lines.placeholderLabel.isHidden)
            #expect(abs(lines.placeholderLabel.frame.minY - lines.textContainerInset.top) < 0.5)
            type("One", in: field)
            #expect(lines.placeholderLabel.isHidden)
            #expect(field.ground.frame.height == rest)
            type(String(repeating: "\nAnother", count: 6), in: field)
            window.layoutIfNeeded()
            let grown = field.ground.frame.height
            #expect(grown > rest + 3 * Self.lineHeight(field))
            #expect(!lines.isScrollEnabled)

            field.bottomAnchor.constraint(lessThanOrEqualTo: field.topAnchor, constant: 100).isActive = true
            window.layoutIfNeeded()
            lines.setNeedsLayout()
            window.layoutIfNeeded()
            #expect(field.ground.frame.height <= 100.5)
            #expect(lines.isScrollEnabled)
        }
    }

    // MARK: - Touches

    @Test func theWholeCardIsTheField() {
        onAPage(.init(kind: .code(.digits(6)), name: "Code")) { field, _ in
            #expect(field.hitTest(CGPoint(x: 4, y: 28), with: nil) === field.input)
            #expect(field.hitTest(CGPoint(x: field.bounds.width - 20, y: 28), with: nil) === field.pasteButton)
            field.isEnabled = false
            #expect(field.hitTest(CGPoint(x: 4, y: 28), with: nil) !== field.input)
        }
    }

    // MARK: - Never covered

    /// The page grows shorter under a field being typed in: the field comes
    /// back in view; one that is not typed in moves nothing.
    @Test func thePageBringsTheEditedFieldBack() {
        for edits in [false, true] {
            let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
            window.isHidden = false
            let page = FormScrollView(frame: window.bounds)
            let field = FormField(.init(name: "Name", helper: "Under it"))
            field.frame = CGRect(x: 16, y: 560, width: 343, height: 90)
            page.addSubview(field)
            page.contentSize = CGSize(width: 375, height: 700)
            window.addSubview(page)
            window.layoutIfNeeded()
            defer {
                field.leave()
                page.removeFromSuperview()
                window.isHidden = true
            }
            // No system keyboard: it would rise in every window of the tests.
            (field.input as? UITextField)?.inputView = UIView()
            if edits { field.focus() }
            #expect(field.isEditing == edits)
            page.frame.size.height = 400
            page.layoutIfNeeded()
            let bottom = page.contentOffset.y + page.bounds.height
            #expect((bottom >= field.frame.maxY) == edits, "the page ends at \(bottom), the field at \(field.frame.maxY)")
        }
    }

    // MARK: - Reading

    private static func lineHeight(_ field: FormField) -> CGFloat {
        (field.input as? UITextField)?.font?.lineHeight ?? (field.input as? UITextView)?.font?.lineHeight ?? 0
    }

    private static func labels(in view: UIView) -> [UILabel] {
        view.subviews.flatMap { ($0 as? UILabel).map { [$0] } ?? labels(in: $0) }
    }

    private static func frame(_ view: UIView?, in field: FormField) -> CGRect {
        guard let view else { return .null }
        return view.convert(view.bounds, to: field)
    }
}
