import DesignSystem
import UIKit

/// A post's sheet once someone is selected (#2719): the note — "Add a
/// note…", one line growing to three — and the primary Send, "Send (2)"
/// with several.
///
/// ```
/// ┌──────────────────────────────────────────┐
/// │ Add a note…                              │
/// └──────────────────────────────────────────┘
///                                    [ ➤ Send ]
/// ```
final class ShareSendSection: UIView, UITextViewDelegate {
    /// Send tapped, with the note as typed (trimmed; nil when empty).
    var onSend: ((String?) -> Void)?
    /// The note grew or shrank a line: the sheet re-measures.
    var onHeightChange: (() -> Void)?
    /// The note took (true) or gave up (false) the keyboard.
    var onEditingChange: ((Bool) -> Void)?

    private let field = UITextView()
    private let placeholder = UILabel()
    private let sendButton = AppButton(
        aspect: .pill(.prominent), size: .form,
        content: AppButton.Content(title: ShareSendWording.sendTitle(count: 1), symbol: AppSymbol.send.rawValue)
    )
    private var fieldHeight: NSLayoutConstraint?
    private static let maxLines = 3
    private static let fieldInsets = UIEdgeInsets(top: 11, left: 12, bottom: 11, right: 12)

    /// Fades with its showing and hiding, clipped: in the column's animated
    /// resize, a section only hidden draws its field and Send at full size
    /// over the actions while its frame grows from nothing.
    override var isHidden: Bool {
        didSet { alpha = isHidden ? 0 : 1 }
    }

    init(margin: CGFloat) {
        super.init(frame: .zero)
        clipsToBounds = true
        field.font = .appFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = .label
        field.backgroundColor = .clear
        field.textContainerInset = Self.fieldInsets
        field.textContainer.lineFragmentPadding = 0
        field.isScrollEnabled = false
        field.delegate = self
        field.accessibilityLabel = "Note"

        placeholder.text = "Add a note…"
        placeholder.font = field.font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = .placeholderText
        placeholder.isAccessibilityElement = false

        // Opaque, as the row's Search bubble: semantic colours resolve
        // translucent inside an iOS 26 sheet.
        let well = UIView()
        well.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(1)
        well.layer.cornerRadius = 20
        well.layer.cornerCurve = .continuous
        field.pin(to: well)
        well.addSubview(placeholder)
        placeholder.translatesAutoresizingMaskIntoConstraints = false

        sendButton.addAction(UIAction { [weak self] _ in self?.send() }, for: .primaryActionTriggered)

        let buttonRow = UIStackView(arrangedSubviews: [UIView(), sendButton])
        buttonRow.axis = .horizontal
        let stack = UIStackView(arrangedSubviews: [well, buttonRow])
        stack.axis = .vertical
        stack.spacing = Spacing.md
        stack.constrain(in: self) { parent in
            stack.topAnchor.constraint(equalTo: parent.topAnchor)
            stack.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
            stack.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: margin)
            stack.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -margin)
        }
        let height = field.heightAnchor.constraint(equalToConstant: lineHeight(lines: 1))
        fieldHeight = height
        NSLayoutConstraint.activate([
            height,
            placeholder.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: Self.fieldInsets.left),
            placeholder.trailingAnchor.constraint(
                lessThanOrEqualTo: well.trailingAnchor, constant: -Self.fieldInsets.right
            ),
            placeholder.topAnchor.constraint(equalTo: well.topAnchor, constant: Self.fieldInsets.top)
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The note as typed: trimmed, nil when empty.
    var note: String? {
        let text = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// "Send", or "Send (n)" with several.
    func setCount(_ count: Int) {
        sendButton.setContent(
            AppButton.Content(title: ShareSendWording.sendTitle(count: count), symbol: AppSymbol.send.rawValue),
            animated: window != nil
        )
        sendButton.accessibilityLabel = count > 1 ? "Send to \(count)" : "Send"
    }

    func endEditing() { field.resignFirstResponder() }

    /// The note goes first: the sheet is already closing when the keyboard
    /// leaves, so nothing steps back into it.
    private func send() {
        onSend?(note)
        field.resignFirstResponder()
    }

    // MARK: - Growth

    /// The field's height at `lines` lines of its font.
    private func lineHeight(lines: Int) -> CGFloat {
        let font = field.font ?? .preferredFont(forTextStyle: .body)
        return ceil(font.lineHeight * CGFloat(lines)) + Self.fieldInsets.top + Self.fieldInsets.bottom
    }

    /// One line to three, then it scrolls.
    private func fitField() {
        let width = field.bounds.width
        guard width > 0 else { return }
        let fitted = field.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude)).height
        let capped = min(max(fitted, lineHeight(lines: 1)), lineHeight(lines: Self.maxLines))
        field.isScrollEnabled = fitted > capped
        guard let fieldHeight, abs(fieldHeight.constant - capped) > 0.5 else { return }
        fieldHeight.constant = capped
        onHeightChange?()
    }

    func textViewDidBeginEditing(_ textView: UITextView) { onEditingChange?(true) }

    func textViewDidEndEditing(_ textView: UITextView) { onEditingChange?(false) }

    func textViewDidChange(_ textView: UITextView) {
        placeholder.isHidden = !textView.text.isEmpty
        fitField()
    }

    #if DEBUG
    /// Types `text` as the keyboard would, raising it first if `focusing`.
    /// Tests and QA.
    func debugType(_ text: String, focusing: Bool = false) {
        if focusing { field.becomeFirstResponder() }
        field.text = text
        textViewDidChange(field)
    }

    var debugSendTitle: String? { sendButton.content.title }
    func debugTapSend() { send() }
    #endif
}
