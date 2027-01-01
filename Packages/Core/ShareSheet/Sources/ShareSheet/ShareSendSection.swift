import DesignSystem
import UIKit

/// A post's sheet once someone is selected (#2719): the note — "Add a
/// message…" (the owner 2026-12-05: message, not note), one line growing to three — and Send at its right, on its
/// bottom line: the app's prominent capsule (`AppButton`) holding the bare
/// arrow, no word, and the number of people beside it once there are
/// several (the owner, 2026-12-05: our button as the container, the arrow
/// without its disc; a badge on the arrow was clipped by the section).
///
/// ```
/// ┌──────────────────────────────────┐
/// │ Add a message…                   │ ( 2 ↑ )
/// └──────────────────────────────────┘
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
        aspect: .pill(.prominent), size: .form, content: ShareSendSection.sendContent(count: 1)
    )
    /// Holds the finger from its touch-down (the owner 2026-12-05: "la
    /// gesture doit rester dans le bouton"): recognised at once, it keeps the
    /// sheet's drag from ever beginning, so a press dragged about on Send
    /// neither moves nor closes the sheet. Never cancels the button's own
    /// tracking: a lift inside is still the tap.
    private let sendHold = UILongPressGestureRecognizer()
    private var count = 1
    private var fieldHeight: NSLayoutConstraint?
    private static let maxLines = 3
    private static let sideInset: CGFloat = 12
    private let well = UIView()
    private var sendSide: [NSLayoutConstraint] = []
    private var placeholderTop: NSLayoutConstraint?

    /// Fades with its showing and hiding, clipped only while it does: in the
    /// column's animated resize, a section only hidden draws its field and
    /// Send at full size over the actions while its frame grows from nothing.
    /// At rest nothing clips, so Send's press swell is drawn whole (the owner
    /// 2026-12-05: the button was cut by its container).
    override var isHidden: Bool {
        didSet {
            alpha = isHidden ? 0 : 1
            clipsToBounds = true
            guard !isHidden else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.resizeSettle) { [weak self] in
                guard let self, !self.isHidden else { return }
                self.clipsToBounds = false
            }
        }
    }
    /// Past the sheet's resize, when the section stops clipping.
    private static let resizeSettle: TimeInterval = 0.6

    init(margin: CGFloat) {
        super.init(frame: .zero)
        clipsToBounds = true
        field.font = .appFont(forTextStyle: .body)
        field.adjustsFontForContentSizeCategory = true
        field.textColor = .label
        field.backgroundColor = .clear
        field.textContainer.lineFragmentPadding = 0
        field.isScrollEnabled = false
        field.delegate = self
        field.accessibilityLabel = "Message"

        placeholder.text = "Add a message…"
        placeholder.font = field.font
        placeholder.adjustsFontForContentSizeCategory = true
        placeholder.textColor = PlaceholderInk.color(on: .page)
        placeholder.isAccessibilityElement = false

        // Opaque, as the row's Search bubble: semantic colours resolve
        // translucent inside an iOS 26 sheet.
        well.backgroundColor = UIColor.secondarySystemBackground.withAlphaComponent(1)
        // A field, not a card (`Surface.dressCard`).
        well.layer.cornerRadius = WriteFieldSize.height / 2
        well.layer.cornerCurve = .continuous
        field.pin(to: well)
        well.addSubview(placeholder)
        placeholder.translatesAutoresizingMaskIntoConstraints = false

        configureSend()
        let stack = UIStackView(arrangedSubviews: [well, sendButton])
        stack.axis = .horizontal
        stack.alignment = .bottom
        stack.spacing = Spacing.sm
        stack.constrain(in: self) { parent in
            stack.topAnchor.constraint(equalTo: parent.topAnchor)
            stack.bottomAnchor.constraint(equalTo: parent.bottomAnchor)
            stack.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: margin)
            stack.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -margin)
        }
        let height = field.heightAnchor.constraint(equalToConstant: WriteFieldSize.height)
        let top = placeholder.topAnchor.constraint(equalTo: well.topAnchor)
        (fieldHeight, placeholderTop) = (height, top)
        NSLayoutConstraint.activate([
            height,
            top,
            placeholder.leadingAnchor.constraint(equalTo: well.leadingAnchor, constant: Self.sideInset),
            placeholder.trailingAnchor.constraint(
                lessThanOrEqualTo: well.trailingAnchor, constant: -Self.sideInset
            )
        ])
        fitLine()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (section: Self, _) in
            section.fitLine()
            section.fitField()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The note as typed: trimmed, nil when empty.
    var note: String? {
        let text = field.text.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }

    /// As tall as the field's one line, so it sits on the note's bottom line
    /// however far the note grows; a short capsule with the arrow alone.
    private func configureSend() {
        sendButton.accessibilityLabel = "Send"
        sendButton.addAction(UIAction { [weak self] _ in self?.send() }, for: .primaryActionTriggered)
        sendButton.setContentHuggingPriority(.required, for: .horizontal)
        sendButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        sendHold.minimumPressDuration = 0
        sendHold.allowableMovement = .greatestFiniteMagnitude
        sendHold.cancelsTouchesInView = false
        sendHold.delaysTouchesEnded = false
        sendButton.addGestureRecognizer(sendHold)
        sendSide = [
            sendButton.heightAnchor.constraint(equalToConstant: WriteFieldSize.height),
            sendButton.widthAnchor.constraint(greaterThanOrEqualToConstant: WriteFieldSize.height)
        ]
        NSLayoutConstraint.activate(sendSide)
    }

    /// The number of people once there are several, then the bare arrow
    /// (the owner 2026-12-05: [count][arrow]), bold: the form size's
    /// headline digits and a bold arrow, so Send reads at a glance.
    private static func sendContent(count: Int) -> AppButton.Content {
        AppButton.Content(
            icon: .image(sendArrow), count: count > 1 ? count : nil, imagePlacement: .trailing
        )
    }

    /// The arrow, bold, in the prominent capsule's ink: the owner's Send
    /// (#2958, `envoi`), filled as the screen's main action (#2777, primary).
    private static let sendArrow: UIImage = {
        let configuration = UIImage.SymbolConfiguration(pointSize: 17, weight: .bold)
        return (AppSymbol.sendMessage.image(role: .primary, configuration) ?? UIImage())
            .withTintColor(.white, renderingMode: .alwaysOriginal)
    }()

    /// The number of people beside the arrow once there are several (the
    /// capsule widens in its own morph); VoiceOver says it.
    func setCount(_ count: Int) {
        guard count != self.count else { return }
        self.count = count
        sendButton.setContent(Self.sendContent(count: count), animated: window != nil)
        sendButton.accessibilityLabel = count > 1 ? "Send to \(count)" : "Send"
    }

    func endEditing() { field.resignFirstResponder() }

    /// Whether the note has the keyboard.
    var isEditingNote: Bool { field.isFirstResponder }

    /// The note goes first: the sheet is already closing when the keyboard
    /// leaves, so nothing steps back into it.
    private func send() {
        onSend?(note)
        field.resignFirstResponder()
    }

    // MARK: - Growth

    /// The field's height at `lines` lines of its font.
    private func lineHeight(lines: Int) -> CGFloat {
        let insets = field.textContainerInset
        return ceil(font.lineHeight * CGFloat(lines)) + insets.top + insets.bottom
    }

    /// From the section's own traits: left alone, the field's font follows a
    /// change of text size after the section has measured it.
    private var font: UIFont { .appFont(forTextStyle: .body, compatibleWith: traitCollection) }

    /// One line at the write bar's height (#3185, `WriteFieldSize`), Send
    /// beside it as tall; a larger text grows both.
    private func fitLine() {
        field.font = font
        let inset = WriteFieldSize.verticalInset(for: font)
        field.textContainerInset = UIEdgeInsets(top: inset, left: Self.sideInset, bottom: inset, right: Self.sideInset)
        placeholderTop?.constant = inset
        let line = lineHeight(lines: 1)
        sendSide.forEach { $0.constant = line }
        if field.text.isEmpty { fieldHeight?.constant = line }
    }

    // MARK: - Touches

    /// 40 pt is under a finger's 44: a touch just over or under the row is
    /// taken as one at its edge.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        bounds.insetBy(dx: 0, dy: -Self.reach).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard self.point(inside: point, with: event) else { return nil }
        let inRow = CGPoint(x: point.x, y: min(max(point.y, bounds.minY), bounds.maxY - 1))
        return super.hitTest(inRow, with: event)
    }

    private static let reach = (WriteFieldSize.touchSide - WriteFieldSize.height) / 2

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

    /// The note's ground and Send, in the section. Tests.
    var debugRow: (note: CGRect, send: CGRect) {
        (well.convert(well.bounds, to: self), sendButton.convert(sendButton.bounds, to: self))
    }

    var debugSendTitle: String? { ShareSendWording.sendTitle(count: count) }
    var debugSendLabel: String? { sendButton.accessibilityLabel }
    var debugCountBadge: String? { sendButton.content.count.map(String.init) }
    func debugTapSend() { send() }
    #endif
}
