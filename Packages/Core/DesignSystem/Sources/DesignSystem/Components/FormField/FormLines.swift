import UIKit

/// Several lines as `FormField` hosts them: any text view that hands its layout
/// to a `FormLinesFit`. The rest of `FormInput` comes with it.
@MainActor
public protocol FormLines: UITextView, FormInput {
    var fit: FormLinesFit { get }
}

/// As tall as its words, down to its minimum, scrolling only once the screen
/// gives it less than they need, or past its maximum.
final class FormLinesInput: UITextView, FormLines {
    private let configuration: FormField.Configuration
    private(set) lazy var fit = FormLinesFit(self, for: configuration)

    init(_ configuration: FormField.Configuration) {
        self.configuration = configuration
        super.init(frame: .zero, textContainer: nil)
        fit.wordsChanged()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var words: String {
        get { text ?? "" }
        set { text = newValue; fit.wordsChanged() }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fit.layOut()
    }
}

public extension FormLines {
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

    func show(placeholder: String?) { fit.show(placeholder: placeholder) }
}

/// The height, the margins and the placeholder of several lines. The text view
/// calls `layOut()` at the end of its `layoutSubviews`, and `wordsChanged()`
/// when it writes its words itself.
@MainActor
public final class FormLinesFit {
    let placeholderLabel = UILabel()
    private unowned let view: UITextView
    private let minimumLines: Int
    private let tallest: CGFloat
    private let height: NSLayoutConstraint
    private var fittedLength = 0
    /// Lines that scroll on their own were given another height. In a list that
    /// is a turn after the words: the row grows when the list lays itself out.
    var onScrollingHeight: (() -> Void)?
    private var laidOutHeight: CGFloat = 0
    /// Room kept at the end of the lines for the button in the corner.
    var cornerWidth: CGFloat = 0 {
        didSet { view.setNeedsLayout() }
    }

    public init(_ view: UITextView, for configuration: FormField.Configuration) {
        self.view = view
        var lines: (least: Int, most: Int?) = (1, nil)
        if case .lines(let minimum, let maximum) = configuration.kind { lines = (minimum, maximum) }
        minimumLines = max(1, lines.least)
        tallest = lines.most.map { CGFloat($0) * FormField.Metrics.standardLine + 2 * FormField.Metrics.verticalInset }
            ?? .greatestFiniteMagnitude
        height = view.heightAnchor.constraint(equalToConstant: FormField.Metrics.minimumHeight)

        view.backgroundColor = .clear
        view.font = .appFont(forTextStyle: configuration.textStyle)
        view.adjustsFontForContentSizeCategory = true
        view.textContainer.lineFragmentPadding = 0
        view.isScrollEnabled = false
        for axis in [NSLayoutConstraint.Axis.horizontal, .vertical] {
            view.setContentCompressionResistancePriority(.fittingSizeLevel, for: axis)
            view.setContentHuggingPriority(.fittingSizeLevel, for: axis)
        }
        // Under a screen's own limits, and before its words are cut: it then scrolls.
        height.priority = .defaultHigh - 10
        let least = view.heightAnchor.constraint(greaterThanOrEqualToConstant: FormField.Metrics.minimumHeight)
        least.priority = .required - 1
        NSLayoutConstraint.activate([height, least])

        placeholderLabel.text = configuration.placeholder
        placeholderLabel.font = view.font
        placeholderLabel.adjustsFontForContentSizeCategory = true
        placeholderLabel.textColor = PlaceholderInk.color(on: .page)
        placeholderLabel.numberOfLines = 0
        placeholderLabel.isAccessibilityElement = false
        view.addSubview(placeholderLabel)
    }

    /// Its words have the height given for them. Between a letter and
    /// `wordsChanged`, UIKit already tells that the caret moved.
    var isFitted: Bool { view.textStorage.length == fittedLength }

    /// The fingers on the words: the loupe's, a tap's.
    func gestures(in states: Set<UIGestureRecognizer.State>) -> [UIGestureRecognizer] {
        (view.gestureRecognizers ?? []).filter { states.contains($0.state) }
    }

    /// ⚠️ NOT `scrollRangeToVisible`: it moves nothing when the lines have only
    /// just started to scroll (iOS 27).
    func showCaret() {
        guard view.isScrollEnabled, let place = view.selectedTextRange?.end else { return }
        let caret = view.caretRect(for: place)
        guard !caret.isNull, !caret.isInfinite else { return }
        let inset = view.textContainerInset
        var top = max(view.contentOffset.y, caret.maxY + inset.bottom - view.bounds.height)
        top = max(0, min(top, caret.minY - inset.top))
        if abs(top - view.contentOffset.y) > 0.5 { view.contentOffset.y = top }
    }

    func show(placeholder: String?) {
        placeholderLabel.text = placeholder
        view.setNeedsLayout()
    }

    /// ⚠️ THE NEW HEIGHT IS LAID OUT BEFORE THE TURN ENDS: the text view would
    /// otherwise scroll its first line away to show the caret, then grow.
    public func wordsChanged() {
        placeholderLabel.isHidden = view.hasText
        view.setNeedsLayout()
        fittedLength = view.textStorage.length
        guard view.window != nil else { return }
        let before = height.constant
        fit()
        if height.constant != before { FormField.layoutRoot(of: view).layoutIfNeeded() }
    }

    public func layOut() {
        fit()
        let width = view.bounds.width - cornerWidth
        let size = placeholderLabel.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        placeholderLabel.frame = CGRect(x: 0, y: view.textContainerInset.top, width: width, height: size.height)
        guard view.bounds.height != laidOutHeight else { return }
        laidOutHeight = view.bounds.height
        if view.isScrollEnabled { onScrollingHeight?() }
    }

    private func fit() {
        guard view.bounds.width > 0, let font = view.font else { return }
        let line = font.lineHeight
        let vertical = max(FormField.Metrics.verticalInset, (FormField.Metrics.minimumHeight - line) / 2)
        let insets = UIEdgeInsets(top: vertical, left: 0, bottom: vertical, right: cornerWidth)
        if view.textContainerInset != insets { view.textContainerInset = insets }
        let words = view.sizeThatFits(CGSize(width: view.bounds.width, height: .greatestFiniteMagnitude)).height.rounded(.up)
        let least = (CGFloat(minimumLines) * line + 2 * vertical).rounded(.up)
        let wanted = max(min(max(words, least), tallest), FormField.Metrics.minimumHeight)
        guard abs(height.constant - wanted) < 0.5 else {
            // Its new height comes with the next pass: too early to say that
            // the screen refuses it.
            height.constant = wanted
            view.setNeedsLayout()
            FormField.resizeRow(of: view)
            return
        }
        let overflows = words > view.bounds.height + 1
        guard view.isScrollEnabled != overflows else { return }
        view.isScrollEnabled = overflows
        if !overflows { view.contentOffset = .zero }
    }
}
