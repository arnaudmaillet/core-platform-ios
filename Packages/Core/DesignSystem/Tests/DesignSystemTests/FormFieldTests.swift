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

    /// What was checked and is right: in the helper's place, said once, under
    /// an error's, and gone with the next letter.
    @Test func aConfirmationTakesTheHelpersPlaceUntilTheNextLetter() {
        let field = FormField(.init(name: "Username", helper: "Letters and numbers."))
        var said: [String] = []
        field.announce = { said.append($0) }
        field.confirmation = "@nora is available"
        #expect(field.message.text == "@nora is available")
        #expect(field.message.textColor == .systemGreen)
        #expect(said == ["@nora is available"])
        field.error = "Couldn't save."
        #expect(field.message.text == "Couldn't save.")
        #expect(field.message.textColor == .systemRed)
        type("a", in: field)
        #expect(field.error == nil)
        #expect(field.confirmation == nil)
        #expect(field.message.text == "Letters and numbers.")
        #expect(field.message.textColor == .secondaryLabel)
    }

    /// A prefix that changes with a choice made elsewhere keeps its place, and
    /// one that ends as a word does stands off the words.
    @Test func aPrefixCanChange() throws {
        onAPage(.init(name: "Phone number", prefix: "@", placeholder: "0")) { field, window in
            for (prefix, gap) in [("+33", 8.0), ("+1", 8), ("@", 2)] {
                field.prefix = prefix
                window.layoutIfNeeded()
                let label = Self.labels(in: field.ground).first { $0.text == prefix }
                #expect(label != nil)
                #expect(abs(Self.frame(field.input, in: field).minX - Self.frame(label, in: field).maxX - gap) < 1)
            }
            field.show(placeholder: "0 00 00")
            #expect((field.input as? UITextField)?.accessibilityValue == "0 00 00")
        }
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

    /// A page that is one text (#3272): no card either, and its own size.
    @Test func aPageIsOneTextAtItsOwnSize() throws {
        onAPage(.init(kind: .lines(minimum: 1), name: "Post", textStyle: .title3, placeholder: "Write", ground: .page)) { field, _ in
            #expect(field.ground.backgroundColor == nil && field.ground.layer.cornerRadius == 0)
            #expect(field.input.frame.minX == 0)
            let lines = field.input as? UITextView
            #expect(lines?.font?.pointSize == UIFont.appFont(forTextStyle: .title3).pointSize)
        }
    }

    /// The page of a form that has a line over the keys ends at that line.
    @Test func aFormEndsAtTheLineOverTheKeyboard() {
        let page = UIView(frame: CGRect(x: 0, y: 0, width: 375, height: 700)), line = UIView()
        line.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(line)
        NSLayoutConstraint.activate([
            line.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            line.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            line.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -300),
            line.heightAnchor.constraint(equalToConstant: 52)
        ])
        let form = FormScrollView()
        form.install(on: page, above: line)
        page.layoutIfNeeded()
        #expect(abs(form.frame.maxY - 348) < 0.5, "\(form.frame)")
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
            #expect(!lines.fit.placeholderLabel.isHidden)
            #expect(abs(lines.fit.placeholderLabel.frame.minY - lines.textContainerInset.top) < 0.5)
            type("One", in: field)
            #expect(lines.fit.placeholderLabel.isHidden)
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

    /// Past its maximum it scrolls on its own, at any text size: the rest of
    /// the form stays where it is.
    @Test(arguments: [UIContentSizeCategory.large, .accessibilityLarge])
    func aMaximumStopsTheGrowth(_ size: UIContentSizeCategory) throws {
        try onAPage(.init(kind: .lines(minimum: 2, maximum: 6), name: "Caption"), size: size) { field, window in
            let lines = try #require(field.input as? FormLinesInput)
            let tallest = 6 * FormField.Metrics.standardLine + 2 * FormField.Metrics.verticalInset
            type("One", in: field)
            #expect(!lines.isScrollEnabled)
            type(String(repeating: "\nAnother", count: 12), in: field)
            window.layoutIfNeeded()
            #expect(abs(field.ground.frame.height - tallest) < 0.5, "\(field.ground.frame.height)")
            #expect(lines.isScrollEnabled)
            field.text = "One"
            window.layoutIfNeeded()
            #expect(field.ground.frame.height < tallest)
            #expect(!lines.isScrollEnabled)
        }
    }

    /// A button in the corner: the words and the placeholder end before it.
    @Test func theWordsWrapShortOfTheCorner() throws {
        let configuration = Config(kind: .lines(minimum: 4), name: "Caption", placeholder: "Write", ground: .row)
        let lines = FormLinesInput(configuration), corner = UIButton()
        let field = FormField(configuration, lines: lines, corner: corner)
        field.frame = CGRect(x: 0, y: 0, width: 320, height: 200)
        field.layoutIfNeeded()
        #expect(corner.frame.maxX == lines.frame.maxX)
        #expect(lines.textContainerInset.right == corner.frame.width)
        #expect(lines.convert(lines.fit.placeholderLabel.frame, to: field).maxX <= corner.frame.minX + 0.5)
        #expect(field.hitTest(CGPoint(x: corner.frame.midX, y: corner.frame.midY), with: nil) === corner)
    }

    // MARK: - In a list

    /// The message stands on the row, close under the words, and the row
    /// grows for it, then gives the room back.
    @Test func aRowGrowsForItsMessage() throws {
        let field = FormField(.init(name: "Username", prefix: "@", ground: .row))
        field.announce = { _ in }
        let table = OneRowTable(field)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
        window.rootViewController = table
        window.isHidden = false
        defer { window.isHidden = true }
        window.layoutIfNeeded()
        // The list may round a row up by a point of its own.
        let rest = table.rowHeight
        #expect(rest >= 48 && rest < 50, "\(rest)")

        field.error = "That username is taken"
        window.layoutIfNeeded()
        let line = field.message.font.lineHeight
        #expect(table.rowHeight > rest + line - 1, "\(table.rowHeight)")
        #expect(table.rowHeight < rest + line + Spacing.md, "\(table.rowHeight)")
        let message = field.message.convert(field.message.bounds, to: field)
        #expect(message.minX == 0, "on the words' line")
        #expect(message.maxY <= field.bounds.maxY - 8)
        #expect(field.hitTest(CGPoint(x: 200, y: message.midY), with: nil) === field.input, "the whole row is the field")

        field.error = nil
        window.layoutIfNeeded()
        #expect(abs(table.rowHeight - rest) < 0.5, "\(table.rowHeight)")
    }

    /// Past its maximum a long text scrolls on its own; the list still brings
    /// the line being written over the keyboard.
    @Test func aRowThatScrollsKeepsItsCaretOverTheKeyboard() async throws {
        let field = FormField(.init(kind: .lines(minimum: 4, maximum: 10), name: "Caption", ground: .row))
        let table = OneRowTable(field)
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 460))
        window.rootViewController = table
        window.isHidden = false
        defer { window.isHidden = true }
        // The keyboard's room.
        table.tableView.contentInset.bottom = 260
        window.layoutIfNeeded()
        field.focus()
        defer { field.leave() }
        try #require(field.isEditing)
        type("One", in: field)
        type(String(repeating: "\nAnother", count: 20), in: field)
        window.layoutIfNeeded()
        let lines = try #require(field.input as? FormLinesInput)
        #expect(lines.isScrollEnabled)
        var end: CGRect { field.convert(field.essentialRect, to: window) }
        // The list moves the turn after its row has grown.
        var writes: Bool {
            lines.bounds.insetBy(dx: 0, dy: -1).contains(lines.caretRect(for: lines.endOfDocument))
        }
        for _ in 0..<400 where end.maxY > 200 || !writes { try await Task.sleep(for: .milliseconds(5)) }
        #expect(end.maxY <= 200, "the caret's line ends at \(end.maxY)")
        #expect(end.minY >= 0)
        #expect(writes, "\(lines.caretRect(for: lines.endOfDocument)) in \(lines.bounds)")
    }

    private final class OneRowTable: UITableViewController {
        private let cell = UITableViewCell()

        init(_ field: FormField) {
            super.init(style: .insetGrouped)
            field.pin(to: cell.contentView)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

        var rowHeight: CGFloat { cell.frame.height }
        override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 1 }
        override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { cell }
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

    /// A growing text on a page the keyboard has shortened, laid out as a
    /// screen does.
    private func onAShortPage(
        size: UIContentSizeCategory, _ body: (FormScrollView, UITextView) throws -> Void
    ) throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 375, height: 700))
        window.traitOverrides.preferredContentSizeCategory = size
        window.isHidden = false
        let page = FormScrollView()
        page.reducesMotion = { true }
        let field = FormField(.init(kind: .lines(), name: "Description"))
        let over = UIView(), under = UIView()
        for view in [over, field, under] {
            view.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(view)
            view.leadingAnchor.constraint(equalTo: page.frameLayoutGuide.leadingAnchor, constant: 16).isActive = true
            view.trailingAnchor.constraint(equalTo: page.frameLayoutGuide.trailingAnchor, constant: -16).isActive = true
        }
        page.translatesAutoresizingMaskIntoConstraints = false
        window.addSubview(page)
        let height = page.heightAnchor.constraint(equalToConstant: 660)
        NSLayoutConstraint.activate([
            page.topAnchor.constraint(equalTo: window.topAnchor),
            page.leadingAnchor.constraint(equalTo: window.leadingAnchor),
            page.trailingAnchor.constraint(equalTo: window.trailingAnchor),
            height,
            over.topAnchor.constraint(equalTo: page.contentLayoutGuide.topAnchor),
            over.heightAnchor.constraint(equalToConstant: 200),
            field.topAnchor.constraint(equalTo: over.bottomAnchor),
            under.topAnchor.constraint(equalTo: field.bottomAnchor),
            under.heightAnchor.constraint(equalToConstant: 120),
            under.bottomAnchor.constraint(equalTo: page.contentLayoutGuide.bottomAnchor),
        ])
        window.updateTraitsIfNeeded()
        window.layoutIfNeeded()
        // A page just laid out measures its space under the bar's fade again
        // on the next turn (`TopFadeClearanceKeeper`): these tests type in the
        // same one, and the page moved under a letter. Measured now.
        page.installTopFadeClearance()
        defer {
            field.leave()
            page.removeFromSuperview()
            window.isHidden = true
        }
        let lines = try #require(field.input as? UITextView)
        // No system keyboard: it would rise in every window of the tests.
        lines.inputView = UIView()
        field.focus()
        try #require(field.isEditing)
        height.constant = 300
        window.layoutIfNeeded()
        try #require(page.bounds.height == 300)
        try body(page, lines)
    }

    /// Where the caret's line stands on the page's visible part, its margin
    /// included: nil when it is all in view.
    private static func hiddenCaret(_ page: FormScrollView, _ lines: UITextView) -> String? {
        guard let end = lines.selectedTextRange?.end else { return "no caret" }
        let caret = lines.convert(lines.caretRect(for: end), to: page)
        let shown = page.bounds.inset(by: page.adjustedContentInset)
        let holds = caret.minY - Spacing.lg >= shown.minY - 1 && caret.maxY + Spacing.lg <= shown.maxY + 1
        return holds ? nil : "the caret is at \(caret.minY)...\(caret.maxY), the page shows \(shown.minY)...\(shown.maxY)"
    }

    /// Line after line, the one being written stays over the keyboard, with
    /// its margin: at once, not one line late.
    @Test(arguments: [UIContentSizeCategory.large, .extraExtraExtraLarge])
    func theLineBeingWrittenStaysInView(_ size: UIContentSizeCategory) throws {
        try onAShortPage(size: size) { page, lines in
            for line in 1...14 {
                lines.insertText(line == 1 ? "Every Friday" : "\nEvery Friday")
                #expect(Self.hiddenCaret(page, lines) == nil, "line \(line)")
            }
            // Words that wrap, as they are typed.
            for word in 1...30 {
                lines.insertText(" harbour")
                #expect(Self.hiddenCaret(page, lines) == nil, "word \(word)")
            }
        }
    }

    /// The caret moved with no word typed, then lines written in the middle.
    @Test func theCaretStaysInViewInTheMiddleOfALongText() throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            #expect(Self.hiddenCaret(page, lines) == nil, "a paste of thirty lines")
            let words = lines.text as NSString
            for place in ["Line 3", "Line 15", "Line 28", "Line 14"] {
                lines.selectedRange = NSRange(location: NSMaxRange(words.range(of: place + "\n")) - 1, length: 0)
                #expect(Self.hiddenCaret(page, lines) == nil, "the caret put after \(place)")
            }
            for line in 1...14 {
                lines.insertText("\nBetween")
                #expect(Self.hiddenCaret(page, lines) == nil, "line \(line) in the middle")
            }
        }
    }

    /// A selection's end out of view is UIKit's to follow: the page is left
    /// alone, and comes back with the next letter.
    @Test func aSelectionIsLeftAlone() throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            let before = page.contentOffset.y
            lines.selectedRange = NSRange(location: 0, length: 6)
            #expect(page.contentOffset.y == before)
            lines.insertText("First")
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// A finger that carries the caret (the loupe) has a page that stands
    /// still: the caret's line comes back however the gesture ends.
    @Test(arguments: [UIGestureRecognizer.State.ended, .cancelled, .failed])
    func thePageStandsStillWhileAFingerCarriesTheCaret(_ end: UIGestureRecognizer.State) throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            // UIKit starts a second one with the loupe, and cancels it at once.
            let finger = HeldFinger(), dropped = HeldFinger()
            for gesture in [finger, dropped] {
                lines.addGestureRecognizer(gesture)
                gesture.turn(.began)
            }
            let before = page.contentOffset.y
            for place in stride(from: lines.textStorage.length, through: 0, by: -7) {
                lines.selectedRange = NSRange(location: place, length: 0)
                finger.turn(.changed)
                dropped.turn(.cancelled)
                #expect(page.contentOffset.y == before, "the caret at \(place)")
            }
            try #require(Self.hiddenCaret(page, lines) != nil)
            finger.turn(end)
            #expect(Self.hiddenCaret(page, lines) == nil)
            // The next one is a tap's or an arrow's.
            lines.selectedRange = NSRange(location: lines.textStorage.length, length: 0)
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// Nothing is kept of a gesture that ends untold: the next caret, and the
    /// next letter, bring the page back.
    @Test func aGestureThatEndsUntoldHoldsNothing() throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            let finger = HeldFinger()
            lines.addGestureRecognizer(finger)
            finger.turn(.began)
            lines.selectedRange = NSRange(location: 0, length: 0)
            try #require(Self.hiddenCaret(page, lines) != nil)
            finger.reset(to: .possible)
            lines.selectedRange = NSRange(location: 1, length: 0)
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// The field left in the middle of a gesture: the page is no longer its
    /// own, and follows the caret again with the field.
    @Test func aFieldLeftInTheMiddleOfAGestureHoldsNothing() throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            let finger = HeldFinger()
            lines.addGestureRecognizer(finger)
            finger.turn(.began)
            lines.selectedRange = NSRange(location: 0, length: 0)
            let before = page.contentOffset.y
            lines.resignFirstResponder()
            try #require(!lines.isFirstResponder)
            finger.turn(.cancelled)
            #expect(page.contentOffset.y == before)
            lines.becomeFirstResponder()
            try #require(lines.isFirstResponder)
            lines.selectedRange = NSRange(location: 1, length: 0)
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// A tap puts the caret on a line half out of view: UIKit moves the caret
    /// while the tap has begun, or as it ends.
    @Test(arguments: [UIGestureRecognizer.State.began, .ended])
    func aTapBringsItsLineBack(_ told: UIGestureRecognizer.State) throws {
        try onAShortPage(size: .large) { page, lines in
            lines.insertText((1...30).map { "Line \($0)" }.joined(separator: "\n"))
            let tap = HeldFinger()
            lines.addGestureRecognizer(tap)
            tap.turn(told)
            lines.selectedRange = NSRange(location: 0, length: 0)
            tap.turn(.ended)
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// Letters still being composed grow the text as the others do.
    @Test func lettersBeingComposedStayInView() throws {
        try onAShortPage(size: .large) { page, lines in
            for count in 1...12 {
                let words = String(repeating: "かな ", count: count * 8)
                lines.setMarkedText(words, selectedRange: NSRange(location: (words as NSString).length, length: 0))
                #expect(lines.markedTextRange != nil)
                #expect(Self.hiddenCaret(page, lines) == nil, "\(count * 8) words being composed")
            }
            lines.unmarkText()
            #expect(Self.hiddenCaret(page, lines) == nil)
        }
    }

    /// A letter moves the page once at most, and not at all on the same line.
    @Test func aLetterMovesThePageOnceAtMost() throws {
        try onAShortPage(size: .large) { page, lines in
            var moves: [CGFloat] = []
            let watch = page.observe(\.contentOffset, options: [.old, .new]) { _, change in
                guard let old = change.oldValue?.y, let new = change.newValue?.y, old != new else { return }
                MainActor.assumeIsolated { moves.append(new) }
            }
            defer { watch.invalidate() }
            let insets = page.adjustedContentInset
            var moved = 0
            for (index, letter) in String(repeating: "harbour ", count: 40).enumerated() {
                moves = []
                let before = page.contentOffset.y
                lines.insertText(String(letter))
                #expect(
                    moves.count <= 1,
                    "letter \(index): \(before) → \(moves), insets \(page.adjustedContentInset), \(page.contentSize)"
                )
                #expect(page.adjustedContentInset == insets, "letter \(index)")
                moved += moves.count
            }
            #expect((1...20).contains(moved), "\(moved) moves for 320 letters")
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

/// A gesture whose state the test sets: no touch reaches a window of the tests.
private final class HeldFinger: UIGestureRecognizer {
    private var told = State.possible
    private var targets: [(NSObject, Selector)] = []
    override var state: State {
        get { told }
        set { told = newValue }
    }

    override func addTarget(_ target: Any, action: Selector) {
        guard let target = target as? NSObject, !targets.contains(where: { $0 == (target, action) }) else { return }
        targets.append((target, action))
    }

    override func removeTarget(_ target: Any?, action: Selector?) {
        targets.removeAll { $0.0 === target as? NSObject && $0.1 == action }
    }

    /// Without a word to its targets.
    func reset(to state: State) { told = state }

    func turn(_ state: State) {
        told = state
        for (target, action) in targets { target.perform(action, with: self) }
    }
}
