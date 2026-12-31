import UIKit

/// What `FormField` asks of the view that takes the typing: its own two, and
/// EmoteKit's, whose words hold emotes (`FormField.emotes`).
@MainActor
public protocol FormInput: UIView, UITextInput {
    /// The words as the screen reads and sets them.
    var words: String { get set }
    var takesTyping: Bool { get set }
    func ask(_ keyboard: FormField.Configuration.Keyboard)
    func show(placeholder: String?)
}

/// One line, or a code.
final class FormLineInput: UITextField, FormInput {
    private let kind: FormField.Configuration.Kind
    private let isHeading: Bool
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
        isHeading = configuration.isHeading
        super.init(frame: .zero)
        borderStyle = .none
        setContentHuggingPriority(.defaultLow, for: .horizontal)
        setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        clearButtonMode = configuration.isCode ? .never : .whileEditing
        show(placeholder: configuration.placeholder)
        if digits != nil {
            // ⚠️ Digits are written from the left in every language, over their dots.
            semanticContentAttribute = .forceLeftToRight
            textAlignment = .left
            layer.addSublayer(dots)
        }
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

    func show(placeholder: String?) {
        if digits == nil { setPlaceholder(placeholder) }
        spokenPlaceholder = placeholder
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
            font = .appFont(forTextStyle: isHeading ? .headline : .body, compatibleWith: traits)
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
