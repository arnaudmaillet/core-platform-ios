import UIKit

/// THE ONE FIELD OF A FORM (#3185, the owner 2026-12-28): « la carte arrondie
/// partout ». A screen says what is typed (`Configuration`) and answers what is
/// written; it styles nothing.
///
///     Name                          the name, when it is shown
///     ╭──────────────────────────╮
///     │ @nora.martin           ✕ │  48 pt at least, all of it to tap
///     ╰──────────────────────────╯
///       Letters and numbers.  18    the helper or the error, what is left
///
/// - **The error takes the helper's place**, is announced once by VoiceOver and
///   leaves as soon as the words change, unless the screen gives it again.
/// - **The limit never cuts what was written.** A paste too long for it is
///   refused whole, unless the field asks for what fits (`longPaste`).
/// - **The field being typed in is never covered**: its screen scrolls in a
///   `FormScrollView`, or keeps it over the keyboard itself.
///
/// Writing a message is `CommentsInputBar`'s; searching is Apple's field.
/// `FormFieldGuardTests` refuses a text field built anywhere else.
public final class FormField: UIView {
    public let configuration: Configuration

    /// From the card's edge to the typed words: what a screen writes over the
    /// field (a question, an explanation) starts on the same line.
    public static var textInset: CGFloat { Metrics.inset }

    /// The words changed under a finger, a paste or iOS's filling. Never called
    /// for words the screen sets itself.
    public var onChange: ((String) -> Void)?
    /// The return key of a line or a code; the keyboard then leaves, unless
    /// another field took it.
    public var onReturn: (() -> Void)?

    let input: any FormInput
    let ground = UIView()
    let message = UILabel()
    let count = UILabel()
    private(set) var pasteButton: UIButton?
    private let foot = UIView()
    private lazy var frozenFoot = foot.heightAnchor.constraint(equalToConstant: 0)
    private lazy var footGap = message.topAnchor.constraint(equalTo: foot.topAnchor)
    private let events = FormFieldEvents()
    private var gaveErrorWhileChanging = false

    /// Says an error aloud. A test listens.
    var announce: @MainActor (String) -> Void = { words in
        let spoken = NSAttributedString(
            string: words, attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high]
        )
        UIAccessibility.post(notification: .announcement, argument: spoken)
    }

    public init(_ configuration: Configuration) {
        self.configuration = configuration
        input = if case .lines(let minimum) = configuration.kind {
            FormLinesInput(configuration, minimumLines: minimum)
        } else {
            FormLineInput(configuration)
        }
        helper = configuration.helper
        super.init(frame: .zero)
        input.accessibilityLabel = configuration.name
        input.ask(configuration.resolvedKeyboard)
        layOut()
        listen()
        refresh()
        showMessage(animated: false)
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - What it holds

    public var text: String {
        get { input.words }
        set {
            input.words = configuration.cleaned(newValue)
            refresh()
            reveal(animated: false)
        }
    }

    /// Under the field while there is no error.
    public var helper: String? {
        didSet { if helper != oldValue { showMessage(animated: false) } }
    }

    /// What is wrong with the words, in the helper's place, or nil.
    public var error: String? {
        didSet {
            gaveErrorWhileChanging = true
            guard error != oldValue else { return }
            input.accessibilityHint = error
            showMessage(animated: true)
            if let error { announce(error) }
        }
    }

    public var isEnabled: Bool {
        get { input.takesTyping }
        set {
            input.takesTyping = newValue
            pasteButton?.isEnabled = newValue
        }
    }

    /// The caret is in it.
    public var isEditing: Bool { input.isFirstResponder }

    /// Puts the caret in it, and raises the keyboard.
    public func focus() { input.becomeFirstResponder() }

    /// Takes the caret out of it.
    public func leave() { input.resignFirstResponder() }

    // MARK: - Set-up

    private func listen() {
        events.field = self
        if let line = input as? FormLineInput {
            line.delegate = events
            line.addAction(UIAction { [weak self] _ in self?.wordsChanged() }, for: .editingChanged)
            line.addAction(UIAction { [weak self] _ in self?.reveal(animated: true) }, for: .editingDidBegin)
            // ⚠️ `editingDidEndOnExit`, and not the delegate's return: UIKit then
            // takes the keyboard away by itself, unless the action moved it.
            line.addAction(UIAction { [weak self] _ in self?.onReturn?() }, for: .editingDidEndOnExit)
        } else if let lines = input as? FormLinesInput {
            lines.delegate = events
        }
    }

    // MARK: - The words change

    func wordsChanged() {
        // Letters still being composed (Japanese, an accent) are not final.
        if input.markedTextRange == nil {
            var kept = configuration.cleaned(input.words)
            // What came in without asking (dictation, an automatic filling).
            if let limit = configuration.limit, kept.count > limit { kept = String(kept.prefix(limit)) }
            if kept != input.words { input.words = kept }
        }
        (input as? FormLinesInput)?.wordsChanged()
        // ⚠️ AFTER THE NEW HEIGHT IS LAID OUT, NEVER BEFORE: until then UIKit
        // answers the line above for the caret, or an empty rect at the top of
        // the text, and the line being written stayed under the keyboard.
        reveal(animated: false)
        refresh()
        gaveErrorWhileChanging = false
        onChange?(text)
        if !gaveErrorWhileChanging { error = nil }
    }

    /// Whether `replacement` goes in as it is. What fits of it is written here,
    /// when the field asks for it (`longPaste`).
    func letsIn(_ replacement: String, in range: NSRange) -> Bool {
        guard let limit = configuration.limit, input.markedTextRange == nil else { return true }
        let fitting = FormFieldLimit.fitting(replacement, in: range, of: input.words, limit: limit)
        guard fitting != replacement else { return true }
        if configuration.longPaste == .letsInWhatFits, !fitting.isEmpty {
            input.words = (input.words as NSString).replacingCharacters(in: range, with: fitting)
            let end = range.location + (fitting as NSString).length
            if let caret = input.position(from: input.beginningOfDocument, offset: end) {
                input.selectedTextRange = input.textRange(from: caret, to: caret)
            }
            wordsChanged()
        }
        return false
    }

    private func refresh() {
        guard let limit = configuration.limit else { return }
        let left = max(0, limit - text.count)
        count.text = left.formatted()
        count.accessibilityLabel = left == 1 ? "1 character left" : "\(left) characters left"
    }

    /// The caret changed place without a letter: a tap, the space bar held, an
    /// arrow. A selection is UIKit's: it scrolls to the end being dragged.
    ///
    /// ⚠️ THE PAGE STANDS STILL WHILE A FINGER CARRIES THE CARET (the loupe):
    /// moved under the finger, it would put the caret on a further line, which
    /// would move it again. The caret's line comes back once the finger lifts.
    func caretMoved() {
        guard let lines = input as? FormLinesInput, lines.isFitted, lines.selectedTextRange?.isEmpty == true
        else { return }
        let holds = lines.gestures(in: [.began, .changed])
        for hold in holds { hold.addTarget(self, action: #selector(caretCarried)) }
        guard holds.isEmpty else { return }
        // The tap that puts the caret here has the page gliding already; a
        // finger that lifts may move the caret once more.
        reveal(animated: page?.isScrollAnimating == true || !lines.gestures(in: [.ended]).isEmpty)
    }

    @objc private func caretCarried(by hold: UIGestureRecognizer) {
        guard hold.state != .began, hold.state != .changed else { return }
        hold.removeTarget(self, action: #selector(caretCarried))
        // UIKit starts several with the loupe and drops the others at once.
        guard isEditing, input.selectedTextRange?.isEmpty == true,
              (input as? FormLinesInput)?.gestures(in: [.began, .changed]).isEmpty == true
        else { return }
        reveal(animated: true)
    }

    // MARK: - Touches

    /// ⚠️ THE WHOLE CARD IS THE FIELD: a touch on its margins, its prefix or
    /// beside a centred code is the input's.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === ground && isEnabled ? input : hit
    }
}

// MARK: - Layout

extension FormField {
    private func layOut() {
        dressGround()
        let name = nameLabel()
        for view in [name, ground, foot].compactMap({ $0 }) {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        layOutRow()
        layOutFoot()
        if let name {
            NSLayoutConstraint.activate([
                name.topAnchor.constraint(equalTo: topAnchor),
                name.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Metrics.inset),
                name.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Metrics.inset),
                ground.topAnchor.constraint(equalTo: name.bottomAnchor, constant: Metrics.nameGap),
            ])
        } else {
            ground.topAnchor.constraint(equalTo: topAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            ground.leadingAnchor.constraint(equalTo: leadingAnchor),
            ground.trailingAnchor.constraint(equalTo: trailingAnchor),
            foot.topAnchor.constraint(equalTo: ground.bottomAnchor),
            foot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            foot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
            foot.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    /// The words' margin: the card's, or none where the row has its own.
    private var inset: CGFloat { configuration.ground == .row ? 0 : Metrics.inset }

    private func dressGround() {
        switch configuration.ground {
        case .card: Surface.dressCard(ground)
        case .cardOnPlainPage:
            Surface.dressCard(ground)
            ground.backgroundColor = Surface.cardOnPlainPage
        case .row: break
        }
    }

    private func nameLabel() -> UILabel? {
        guard configuration.showsName else { return nil }
        let label = UILabel()
        label.font = .appFont(forTextStyle: .footnote)
        label.adjustsFontForContentSizeCategory = true
        label.text = configuration.name
        label.textColor = .secondaryLabel
        label.numberOfLines = 0
        // The input says it already.
        label.isAccessibilityElement = false
        return label
    }

    /// The prefix, the input and a code's Paste, on the ground.
    private func layOutRow() {
        input.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(input)
        NSLayoutConstraint.activate([
            input.topAnchor.constraint(equalTo: ground.topAnchor),
            input.bottomAnchor.constraint(equalTo: ground.bottomAnchor),
        ])
        guard !configuration.isCode else { return layOutCode() }
        var leading = input.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: inset)
        if let words = configuration.prefix {
            let prefix = UILabel()
            prefix.text = words
            prefix.font = .appFont(forTextStyle: .body)
            prefix.adjustsFontForContentSizeCategory = true
            prefix.textColor = .secondaryLabel
            prefix.isAccessibilityElement = false
            prefix.setContentHuggingPriority(.required, for: .horizontal)
            prefix.setContentCompressionResistancePriority(.required, for: .horizontal)
            prefix.translatesAutoresizingMaskIntoConstraints = false
            ground.addSubview(prefix)
            NSLayoutConstraint.activate([
                prefix.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: inset),
                prefix.centerYAnchor.constraint(equalTo: input.centerYAnchor),
            ])
            leading = input.leadingAnchor.constraint(equalTo: prefix.trailingAnchor, constant: Metrics.prefixGap)
        }
        NSLayoutConstraint.activate([
            leading, input.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -inset),
        ])
    }

    /// The code in the middle of the card, Paste at its end.
    private func layOutCode() {
        guard let line = input as? FormLineInput else { return }
        let paste = line.makePasteButton()
        pasteButton = paste
        paste.configuration?.contentInsets.trailing = Metrics.inset
        paste.setContentHuggingPriority(.required, for: .horizontal)
        paste.setContentCompressionResistancePriority(.required, for: .horizontal)
        paste.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(paste)
        NSLayoutConstraint.activate([
            paste.trailingAnchor.constraint(equalTo: ground.trailingAnchor),
            paste.topAnchor.constraint(equalTo: ground.topAnchor),
            paste.bottomAnchor.constraint(equalTo: ground.bottomAnchor),
            line.leadingAnchor.constraint(greaterThanOrEqualTo: ground.leadingAnchor, constant: Metrics.inset),
            line.trailingAnchor.constraint(lessThanOrEqualTo: paste.leadingAnchor, constant: line.centreOffset),
        ])
        // In the middle, unless Paste leaves too little room there.
        let centre = line.centerXAnchor.constraint(equalTo: ground.centerXAnchor, constant: line.centreOffset)
        centre.priority = .defaultHigh - 1
        centre.isActive = true
    }

    /// The message and the count under the field, closed when neither has words.
    private func layOutFoot() {
        foot.clipsToBounds = true
        let centred = configuration.isCode
        message.numberOfLines = 0
        message.font = .appFont(forTextStyle: .footnote)
        message.adjustsFontForContentSizeCategory = true
        message.textAlignment = centred ? .center : .natural
        message.setContentCompressionResistancePriority(.required, for: .vertical)
        count.font = .appFont(forTextStyle: .footnote)
        count.adjustsFontForContentSizeCategory = true
        count.textColor = .secondaryLabel
        count.isHidden = configuration.limit == nil
        count.setContentHuggingPriority(.required, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .horizontal)
        count.setContentCompressionResistancePriority(.required, for: .vertical)
        for label in [message, count] {
            label.translatesAutoresizingMaskIntoConstraints = false
            foot.addSubview(label)
        }
        // It opens on words already in place, so its bottom gives way.
        let ends = [message, count].filter { $0 !== count || configuration.limit != nil }.map { label in
            let end = foot.bottomAnchor.constraint(greaterThanOrEqualTo: label.bottomAnchor)
            end.priority = .required - 1
            return end
        }
        let closes = foot.heightAnchor.constraint(equalToConstant: 0)
        closes.priority = .fittingSizeLevel
        NSLayoutConstraint.activate(ends + [
            closes, footGap,
            message.leadingAnchor.constraint(equalTo: foot.leadingAnchor),
            count.trailingAnchor.constraint(equalTo: foot.trailingAnchor),
            count.topAnchor.constraint(equalTo: message.topAnchor),
            configuration.limit == nil
                ? message.trailingAnchor.constraint(equalTo: foot.trailingAnchor)
                : message.trailingAnchor.constraint(equalTo: count.leadingAnchor, constant: -Spacing.md),
        ])
    }

    // MARK: - The message

    /// The highest view whose layout this field's height can move.
    static func layoutRoot(of view: UIView) -> UIView {
        var root = view
        while let above = root.superview, !(above is UIWindow) {
            root = above
            if above is UIScrollView { break }
        }
        return root
    }

    /// The error, else the helper. Opening, closing or changing under the
    /// viewer's eyes, it fades in while what is under it makes room; at once
    /// under Reduce Motion.
    private func showMessage(animated: Bool) {
        let words = error ?? helper
        let show = { [self] in
            message.text = words
            message.textColor = error == nil ? .secondaryLabel : .systemRed
            footGap.constant = words == nil && configuration.limit == nil ? 0 : Metrics.footGap
        }
        guard animated, window != nil else { return show() }
        let root = Self.layoutRoot(of: self)
        root.layoutIfNeeded()
        // The new words take their place under the closed foot, then it opens.
        frozenFoot.constant = foot.bounds.height
        frozenFoot.isActive = true
        show()
        message.alpha = 0
        root.layoutIfNeeded()
        frozenFoot.isActive = false
        MotionPace.animate(.element, words == nil ? .leaving : .arriving, today: .ease(0.2)) { [self] in
            message.alpha = 1
            root.layoutIfNeeded()
            reveal(animated: false)
        }
    }

    // MARK: - Never covered

    /// Brings the field back over the keyboard while it is written in.
    func reveal(animated: Bool) {
        guard isEditing else { return }
        page?.reveal(self, animated: animated)
    }

    private var page: FormScrollView? {
        var above = superview
        while let view = above {
            if let page = view as? FormScrollView { return page }
            above = view.superview
        }
        return nil
    }

    /// What must be seen of it: the whole field and its message, or the caret
    /// of a long text.
    var essentialRect: CGRect {
        guard input is FormLinesInput, let caret = input.selectedTextRange?.end else { return bounds }
        let line = input.convert(input.caretRect(for: caret), to: self)
        return line.isNull || line.isInfinite ? bounds : line
    }
}

/// UIKit's questions, answered away from the field's public face.
private final class FormFieldEvents: NSObject, UITextFieldDelegate, UITextViewDelegate {
    weak var field: FormField?

    func textField(
        _ textField: UITextField, shouldChangeCharactersIn range: NSRange, replacementString string: String
    ) -> Bool {
        field?.letsIn(string, in: range) ?? true
    }

    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        field?.letsIn(text, in: range) ?? true
    }

    func textViewDidChange(_ textView: UITextView) { field?.wordsChanged() }

    func textViewDidChangeSelection(_ textView: UITextView) { field?.caretMoved() }

    func textViewDidBeginEditing(_ textView: UITextView) { field?.reveal(animated: true) }
}
