import UIKit

/// What `FormField` asks of the view that takes the typing.
@MainActor
protocol FormInput: UIView, UITextInput {
    var words: String { get set }
    var takesTyping: Bool { get set }
    func ask(_ keyboard: FormField.Configuration.Keyboard)
}

/// One line, or a code.
final class FormLineInput: UITextField, FormInput {
    private let kind: FormField.Configuration.Kind
    /// Where a code's digits will go: one dot each, until it is typed.
    ///
    /// ⚠️ A layer no view owns animates its own changes: turned off, a dot goes
    /// in the frame its digit comes, and takes a new look's colour at once.
    let dots: CAShapeLayer = {
        let dots = CAShapeLayer()
        dots.actions = ["path": NSNull(), "fillColor": NSNull()]
        return dots
    }()
    private lazy var codeWidth = widthAnchor.constraint(equalToConstant: 0)

    init(_ configuration: FormField.Configuration) {
        kind = configuration.kind
        super.init(frame: .zero)
        borderStyle = .none
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clearButtonMode = configuration.isCode ? .never : .whileEditing
        if digits == nil {
            setPlaceholder(configuration.placeholder)
        } else {
            // ⚠️ Digits are written from the left in every language, over their dots.
            semanticContentAttribute = .forceLeftToRight
            textAlignment = .left
            layer.addSublayer(dots)
        }
        spokenPlaceholder = configuration.placeholder
        if configuration.isCode {
            // Under a narrow card's own room, at the largest text.
            codeWidth.priority = .defaultHigh
            codeWidth.isActive = true
        }
        if kind == .code(.characters) { textAlignment = .center }
        setFont(for: nil)
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (input: FormLineInput, _) in
            input.setFont(for: input.traitCollection)
        }
        registerForTraitChanges(UITraitCollection.systemTraitsAffectingColorAppearance) { (input: FormLineInput, _) in
            input.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private var digits: Int? {
        if case .code(.digits(let count)) = kind { return count }
        return nil
    }

    var words: String {
        get { text ?? "" }
        set { text = newValue; setNeedsLayout() }
    }

    var takesTyping: Bool {
        get { isEnabled }
        set {
            isEnabled = newValue
            textColor = newValue ? .label : .secondaryLabel
        }
    }

    func ask(_ keyboard: FormField.Configuration.Keyboard) {
        keyboardType = keyboard.type
        textContentType = keyboard.content
        autocapitalizationType = keyboard.capitals
        returnKeyType = keyboard.returnKey
        guard !keyboard.corrects else { return }
        autocorrectionType = .no
        spellCheckingType = .no
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
    }

    /// The words UIKit's own placeholder would say: a code's is drawn as dots.
    private var spokenPlaceholder: String?

    override var accessibilityValue: String? {
        get { words.isEmpty ? spokenPlaceholder : super.accessibilityValue }
        set { super.accessibilityValue = newValue }
    }

    // MARK: Size

    private var letterSpacing: CGFloat {
        switch kind {
        case .code(.digits): FormField.Metrics.digitSpacing
        case .code(.characters): FormField.Metrics.characterSpacing
        default: 0
        }
    }

    private var minimumHeight: CGFloat {
        if case .code = kind { return FormField.Metrics.codeHeight }
        return FormField.Metrics.minimumHeight
    }

    private var verticalInset: CGFloat {
        if case .code = kind { return FormField.Metrics.codeVerticalInset }
        return FormField.Metrics.verticalInset
    }

    /// The caret stands after the last digit: room for it.
    private static let caretRoom: CGFloat = 4

    /// `traits` nil: the app's text size, before the field is on a window.
    private func setFont(for traits: UITraitCollection?) {
        let font: UIFont
        switch kind {
        case .code(.digits):
            font = .scaledMonospacedDigitSystemFont(
                ofSize: FormField.Metrics.codeSize, weight: .semibold, relativeTo: .title1, compatibleWith: traits
            )
        case .code(.characters):
            font = .scaled(
                .monospacedSystemFont(ofSize: FormField.Metrics.characterSize, weight: .semibold),
                relativeTo: .title2, compatibleWith: traits
            )
        default:
            font = .appFont(forTextStyle: .body, compatibleWith: traits)
        }
        self.font = font
        if letterSpacing > 0 { defaultTextAttributes[.kern] = letterSpacing }
        switch kind {
        case .code(.digits(let count)): codeWidth.constant = CGFloat(count) * digitPitch + Self.caretRoom
        case .code(.characters):
            // As wide as the code it shows as an example, with the caret at its end.
            let example = (spokenPlaceholder ?? "") as NSString
            codeWidth.constant = example.size(withAttributes: [.font: font, .kern: letterSpacing]).width.rounded(.up)
                + 2 * Self.caretRoom
        default: break
        }
        invalidateIntrinsicContentSize()
        setNeedsLayout()
    }

    /// From one digit's left edge to the next one's.
    var digitPitch: CGFloat {
        guard let font else { return 0 }
        return ("0" as NSString).size(withAttributes: [.font: font]).width + letterSpacing
    }

    /// How far its middle is from the middle of its digits.
    var centreOffset: CGFloat { digits == nil ? 0 : (letterSpacing + Self.caretRoom) / 2 }

    override var intrinsicContentSize: CGSize {
        let line = (font?.lineHeight ?? 0).rounded(.up)
        return CGSize(
            width: super.intrinsicContentSize.width,
            height: max(minimumHeight, line + 2 * verticalInset)
        )
    }

    // MARK: A code's dots

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let digits, let font else { return }
        let side = (font.pointSize * 0.2).rounded()
        let baseline = bounds.midY - font.lineHeight / 2 + font.ascender
        let path = UIBezierPath()
        for index in min(words.count, digits)..<digits {
            let middle = CGFloat(index) * digitPitch + (digitPitch - letterSpacing) / 2
            path.append(UIBezierPath(ovalIn: CGRect(
                x: middle - side / 2, y: baseline - font.capHeight / 2 - side / 2, width: side, height: side
            )))
        }
        dots.path = path.cgPath
        dots.fillColor = PlaceholderInk.color(on: .page).resolvedColor(with: traitCollection).cgColor
    }

    /// How many digits are still to type. Tests.
    var dotCount: Int { digits.map { $0 - min(words.count, $0) } ?? 0 }
}

/// Several lines: as tall as its words, down to its minimum, scrolling only
/// once the screen gives it less than they need.
final class FormLinesInput: UITextView, FormInput {
    let placeholderLabel = UILabel()
    private let minimumLines: Int
    private lazy var fittedHeight = heightAnchor.constraint(equalToConstant: FormField.Metrics.minimumHeight)
    private var fittedLength = 0
    /// Its words have the height given for them. Between a letter and
    /// `wordsChanged`, UIKit already tells that the caret moved.
    var isFitted: Bool { textStorage.length == fittedLength }
    /// The fingers on the words: the loupe's, a tap's.
    func gestures(in states: Set<UIGestureRecognizer.State>) -> [UIGestureRecognizer] {
        (gestureRecognizers ?? []).filter { states.contains($0.state) }
    }

    init(_ configuration: FormField.Configuration, minimumLines: Int) {
        self.minimumLines = max(1, minimumLines)
        super.init(frame: .zero, textContainer: nil)
        backgroundColor = .clear
        font = .appFont(forTextStyle: .body)
        adjustsFontForContentSizeCategory = true
        textContainer.lineFragmentPadding = 0
        isScrollEnabled = false
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            setContentCompressionResistancePriority(.fittingSizeLevel, for: axis)
            setContentHuggingPriority(.fittingSizeLevel, for: axis)
        }
        // Under a screen's own limits, and before its words are cut: it then scrolls.
        fittedHeight.priority = .defaultHigh - 10
        let least = heightAnchor.constraint(greaterThanOrEqualToConstant: FormField.Metrics.minimumHeight)
        least.priority = .required - 1
        NSLayoutConstraint.activate([fittedHeight, least])

        placeholderLabel.text = configuration.placeholder
        placeholderLabel.font = font
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textColor = PlaceholderInk.color(on: .page)
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isAccessibilityElement = false
        addSubview(placeholderLabel)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var words: String {
        get { text ?? "" }
        set { text = newValue; wordsChanged() }
    }

    var takesTyping: Bool {
        get { isEditable }
        set {
            isEditable = newValue
            textColor = newValue ? .label : .secondaryLabel
        }
    }

    func ask(_ keyboard: FormField.Configuration.Keyboard) {
        keyboardType = keyboard.type
        textContentType = keyboard.content
        autocapitalizationType = keyboard.capitals
        // Return is a new line.
        guard !keyboard.corrects else { return }
        autocorrectionType = .no
        spellCheckingType = .no
        smartDashesType = .no
        smartQuotesType = .no
        smartInsertDeleteType = .no
    }

    /// ⚠️ THE NEW HEIGHT IS LAID OUT BEFORE THE TURN ENDS: the text view would
    /// otherwise scroll its first line away to show the caret, then grow.
    func wordsChanged() {
        placeholderLabel.isHidden = !words.isEmpty
        setNeedsLayout()
        fittedLength = textStorage.length
        guard window != nil else { return }
        let height = fittedHeight.constant
        fit()
        if fittedHeight.constant != height { FormField.layoutRoot(of: self).layoutIfNeeded() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit()
        let top = textContainerInset.top
        let width = bounds.width
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: 0, y: top, width: width, height: size.height)
    }

    private func fit() {
        guard bounds.width > 0, let font else { return }
        let line = font.lineHeight
        let vertical = max(FormField.Metrics.verticalInset, (FormField.Metrics.minimumHeight - line) / 2)
        let insets = UIEdgeInsets(top: vertical, left: 0, bottom: vertical, right: 0)
        if textContainerInset != insets { textContainerInset = insets }
        let words = sizeThatFits(CGSize(width: bounds.width, height: .greatestFiniteMagnitude)).height.rounded(.up)
        let least = (CGFloat(minimumLines) * line + 2 * vertical).rounded(.up)
        let wanted = max(words, least, FormField.Metrics.minimumHeight)
        guard abs(fittedHeight.constant - wanted) < 0.5 else {
            // Its new height comes with the next pass: too early to say that
            // the screen refuses it.
            fittedHeight.constant = wanted
            setNeedsLayout()
            return
        }
        let overflows = words > bounds.height + 1
        guard isScrollEnabled != overflows else { return }
        isScrollEnabled = overflows
        if !overflows { contentOffset = .zero }
    }
}
