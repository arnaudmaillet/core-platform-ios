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
    private let prefixLabel = UILabel()
    private lazy var prefixGap = input.leadingAnchor.constraint(equalTo: prefixLabel.trailingAnchor)
    private let foot = UIView()
    private lazy var frozenFoot = foot.heightAnchor.constraint(equalToConstant: 0)
    private lazy var footGap = message.topAnchor.constraint(equalTo: foot.topAnchor)
    /// A row's: up into the words' own margin, and down to the row's end.
    private lazy var footTop = foot.topAnchor.constraint(equalTo: ground.bottomAnchor)
    private lazy var footEnd = bottomAnchor.constraint(equalTo: foot.bottomAnchor)
    private let events = FormFieldEvents()
    private var answeredWhileChanging = false

    /// Says an error aloud. A test listens.
    var announce: @MainActor (String) -> Void = { words in
        let spoken = NSAttributedString(
            string: words, attributes: [.accessibilitySpeechAnnouncementPriority: UIAccessibilityPriority.high]
        )
        UIAccessibility.post(notification: .announcement, argument: spoken)
    }

    public convenience init(_ configuration: Configuration) {
        if case .lines = configuration.kind {
            self.init(configuration, input: FormLinesInput(configuration))
        } else {
            self.init(configuration, input: FormLineInput(configuration))
        }
    }

    /// Several lines typed in a text view of another package (EmoteKit's), and
    /// the button in their bottom corner. Screens ask for that package's own
    /// field: `FormField.emotes`.
    public convenience init(_ configuration: Configuration, lines: any FormLines, corner: UIView?) {
        self.init(configuration, input: lines, corner: corner)
    }

    private init(_ configuration: Configuration, input: any FormInput, corner: UIView? = nil) {
        self.configuration = configuration
        self.input = input
        helper = configuration.helper
        prefix = configuration.prefix
        super.init(frame: .zero)
        input.accessibilityLabel = configuration.name
        input.ask(configuration.resolvedKeyboard)
        layOut()
        if let corner { layOutCorner(corner) }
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
        didSet { if error != oldValue { answered(error) } else { answeredWhileChanging = true } }
    }

    /// What was checked and is right ("@nora is available"), in the helper's
    /// place too, under an error's. It leaves with the next change as well.
    public var confirmation: String? {
        didSet { if confirmation != oldValue { answered(confirmation) } else { answeredWhileChanging = true } }
    }

    private func answered(_ words: String?) {
        answeredWhileChanging = true
        input.accessibilityHint = error ?? confirmation
        showMessage(animated: true)
        if let words { announce(words) }
    }

    /// The letters before the words, when they change with a choice made
    /// elsewhere (a country's "+33"). Declared with the field, or never.
    public var prefix: String? {
        didSet { if prefix != oldValue { showPrefix() } }
    }

    /// Another example than the declared one, when it changes with a choice
    /// made elsewhere.
    public func show(placeholder: String) { input.show(placeholder: placeholder) }

    /// The input's own name: what a UI test looks for is the text field itself.
    public var inputIdentifier: String? {
        get { input.accessibilityIdentifier }
        set { input.accessibilityIdentifier = newValue }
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

    /// The same, the caret after the last word.
    public func focusAtEnd() {
        focus()
        let end = input.endOfDocument
        input.selectedTextRange = input.textRange(from: end, to: end)
    }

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
        } else if let lines = input as? any FormLines {
            lines.delegate = events
            // A page has them at their height already (`wordsChanged`).
            lines.fit.onScrollingHeight = { [weak self] in
                guard let self, page == nil else { return }
                // ⚠️ NEXT TURN: moved in the pass that grows its row, a list
                // puts itself back where it was. The lines first: a long text
                // pasted at once left them on their beginning.
                DispatchQueue.main.async { [weak self] in
                    guard let self, isEditing else { return }
                    (input as? any FormLines)?.fit.showCaret()
                    reveal(animated: false)
                }
            }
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
        (input as? any FormLines)?.fit.wordsChanged()
        // ⚠️ AFTER THE NEW HEIGHT IS LAID OUT, NEVER BEFORE: until then UIKit
        // answers the line above for the caret, or an empty rect at the top of
        // the text, and the line being written stayed under the keyboard.
        reveal(animated: false)
        refresh()
        answeredWhileChanging = false
        onChange?(text)
        guard !answeredWhileChanging else { return }
        error = nil
        confirmation = nil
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
        guard let fit = (input as? any FormLines)?.fit, fit.isFitted, input.selectedTextRange?.isEmpty == true
        else { return }
        let holds = fit.gestures(in: [.began, .changed])
        for hold in holds { hold.addTarget(self, action: #selector(caretCarried)) }
        guard holds.isEmpty else { return }
        // The tap that puts the caret here has the page gliding already; a
        // finger that lifts may move the caret once more.
        reveal(animated: page?.isScrollAnimating == true || !fit.gestures(in: [.ended]).isEmpty)
    }

    @objc private func caretCarried(by hold: UIGestureRecognizer) {
        guard hold.state != .began, hold.state != .changed else { return }
        hold.removeTarget(self, action: #selector(caretCarried))
        // UIKit starts several with the loupe and drops the others at once.
        guard isEditing, input.selectedTextRange?.isEmpty == true,
              (input as? any FormLines)?.fit.gestures(in: [.began, .changed]).isEmpty == true
        else { return }
        reveal(animated: true)
    }

    // MARK: - Touches

    /// ⚠️ THE WHOLE CARD IS THE FIELD: a touch on its margins, its prefix or
    /// beside a centred code is the input's. In a list the whole row is, its
    /// message included.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        let isField = hit === ground || configuration.ground == .row && (hit === self || hit === foot)
        return isField && isEnabled ? input : hit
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
            footTop, footEnd,
            foot.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
            foot.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
        ])
    }

    /// The words' margin: the card's, or none where the row or the page has its own.
    private var inset: CGFloat { [.row, .page].contains(configuration.ground) ? 0 : Metrics.inset }

    private func dressGround() {
        switch configuration.ground {
        case .card: Surface.dressCard(ground)
        case .cardOnPlainPage:
            Surface.dressCard(ground)
            ground.backgroundColor = Surface.cardOnPlainPage
        case .row, .page: break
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
        if configuration.prefix != nil {
            prefixLabel.font = .appFont(forTextStyle: .body)
            prefixLabel.adjustsFontForContentSizeCategory = true
            prefixLabel.textColor = .secondaryLabel
            prefixLabel.isAccessibilityElement = false
            prefixLabel.setContentHuggingPriority(.required, for: .horizontal)
            prefixLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
            prefixLabel.translatesAutoresizingMaskIntoConstraints = false
            ground.addSubview(prefixLabel)
            NSLayoutConstraint.activate([
                prefixLabel.leadingAnchor.constraint(equalTo: ground.leadingAnchor, constant: inset),
                prefixLabel.centerYAnchor.constraint(equalTo: input.centerYAnchor),
            ])
            leading = prefixGap
            showPrefix()
        }
        NSLayoutConstraint.activate([
            leading, input.trailingAnchor.constraint(equalTo: ground.trailingAnchor, constant: -inset),
        ])
    }

    private func showPrefix() {
        prefixLabel.text = prefix
        let endsAsAWord = prefix?.last.map { $0.isLetter || $0.isNumber } == true
        prefixGap.constant = endsAsAWord ? Metrics.wordPrefixGap : Metrics.prefixGap
    }

    /// A button on the last line's end; the words wrap short of it.
    private func layOutCorner(_ corner: UIView) {
        corner.tintColor = .secondaryLabel
        corner.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(corner)
        (input as? any FormLines)?.fit.cornerWidth = Metrics.cornerSide
        NSLayoutConstraint.activate([
            corner.trailingAnchor.constraint(equalTo: input.trailingAnchor),
            corner.bottomAnchor.constraint(equalTo: ground.bottomAnchor, constant: -Spacing.md),
            corner.widthAnchor.constraint(equalToConstant: Metrics.cornerSide),
            corner.heightAnchor.constraint(equalToConstant: Metrics.cornerSide),
        ])
    }

    /// The code in the middle of the card, Paste at its end.
    private func layOutCode() {
        guard let line = input as? FormLineInput else { return }
        let paste = line.makePasteButton()
        pasteButton = paste
        paste.configuration?.contentInsets.trailing = inset
        paste.setContentHuggingPriority(.required, for: .horizontal)
        paste.setContentCompressionResistancePriority(.required, for: .horizontal)
        paste.translatesAutoresizingMaskIntoConstraints = false
        ground.addSubview(paste)
        NSLayoutConstraint.activate([
            paste.trailingAnchor.constraint(equalTo: ground.trailingAnchor),
            paste.topAnchor.constraint(equalTo: ground.topAnchor),
            paste.bottomAnchor.constraint(equalTo: ground.bottomAnchor),
            line.leadingAnchor.constraint(greaterThanOrEqualTo: ground.leadingAnchor, constant: inset),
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

    /// A row's height is its cell's to give again: told each time it changes.
    static func resizeRow(of view: UIView) {
        var above = view.superview
        while let cell = above, !(cell is UIScrollView) {
            if cell is UITableViewCell || cell is UICollectionViewCell { return cell.invalidateIntrinsicContentSize() }
            above = cell.superview
        }
    }

    /// The error, else the confirmation, else the helper. Opening, closing or changing under the
    /// viewer's eyes, it fades in while what is under it makes room; at once
    /// under Reduce Motion.
    private func showMessage(animated: Bool) {
        let words = error ?? confirmation ?? helper
        let show = { [self] in
            message.text = words
            message.textColor = error != nil ? .systemRed : confirmation != nil ? .systemGreen : .secondaryLabel
            let isOpen = words != nil || configuration.limit != nil
            if configuration.ground == .row {
                footTop.constant = isOpen ? Metrics.rowFootGap : 0
                footEnd.constant = isOpen ? Metrics.rowFootEnd : 0
                Self.resizeRow(of: self)
            } else {
                footGap.constant = isOpen ? Metrics.footGap : 0
            }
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
            Self.resizeRow(of: self)
            root.layoutIfNeeded()
            reveal(animated: false)
        }
    }

    // MARK: - Never covered

    /// Brings the field back over the keyboard while it is written in.
    func reveal(animated: Bool) {
        guard isEditing else { return }
        if let page { return page.reveal(self, animated: animated) }
        // In a list UIKit brings the caret back itself, until the lines scroll
        // on their own: it then moves them, and no longer the list.
        guard let lines = input as? any FormLines, lines.isScrollEnabled else { return }
        var above = superview
        while let view = above {
            // ⚠️ THE LIST BY ITS CLASS: a table keeps a scroll view of its own
            // between itself and its rows, which never scrolls.
            if let list = view as? UIScrollView, list is UITableView || list is UICollectionView {
                return list.bringBack(self, animated: animated)
            }
            above = view.superview
        }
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
        guard input is any FormLines, let caret = input.selectedTextRange?.end else { return bounds }
        var line = input.convert(input.caretRect(for: caret), to: self)
        guard !line.isNull, !line.isInfinite else { return bounds }
        // Lines that scroll bring it to their edge a moment later.
        let shown = input.convert(input.bounds, to: self)
        line.origin.y = max(min(line.minY, shown.maxY - line.height), shown.minY)
        return line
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
