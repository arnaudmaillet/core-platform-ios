import ChatInterface
import DesignSystem
import UIKit

/// The inbox's leading entry in the list (#3259): a conversation's row, with a
/// glyph for a face and a dot for a count.
final class InboxLeadingEntryCell: UITableViewCell {
    static let reuseIdentifier = "InboxLeadingEntryCell"

    private let rowView = ConversationRowView()

    override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
        super.init(style: style, reuseIdentifier: reuseIdentifier)
        rowView.pin(to: contentView)
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(with entry: InboxLeadingEntry) {
        accessibilityLabel = rowView.configure(with: entry)
    }

    #if DEBUG
    var debugRow: ConversationRowView { rowView }
    #endif
}

/// The same row where the list is not on screen: while the inbox loads, when it
/// is empty, when it failed. It stands UNDER the list, at the place the list's
/// first row takes, so the list arriving changes nothing there.
final class InboxLeadingEntryControl: UIControl {
    private let rowView = ConversationRowView()
    /// Whether the list stands over it: VoiceOver finds the list's row then,
    /// never both.
    var isCovered: () -> Bool = { false }

    init() {
        super.init(frame: .zero)
        rowView.isUserInteractionEnabled = false
        rowView.pin(to: self)
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isAccessibilityElement: Bool {
        get { !isCovered() }
        set {}
    }

    func configure(with entry: InboxLeadingEntry) {
        accessibilityLabel = rowView.configure(with: entry)
    }

    /// The press wash a table row gives.
    override var isHighlighted: Bool {
        didSet { backgroundColor = isHighlighted ? .systemFill : .clear }
    }
}
