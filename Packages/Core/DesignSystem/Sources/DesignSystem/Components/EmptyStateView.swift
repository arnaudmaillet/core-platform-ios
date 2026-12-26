import UIKit

/// What a surface shows when it has nothing to show: a glyph, a headline, an
/// optional line of explanation, and an optional way out.
///
/// **The job is to say "this is an answer", not "this is broken".** A blank
/// region reads as a failure — a request that never returned, a screen that did
/// not finish — and the difference between that and "there is genuinely nothing
/// here" is the whole reason this exists. So the title states the finding and
/// the subtitle is where a surface explains WHY it might be narrower than
/// expected (a filter, a context, a search term), which is what turns a dead end
/// into something the viewer can act on.
///
/// **Centred in its parent, always.** It is pinned to the centre rather than
/// laid out from the top, so it does not drift with content insets, and it takes
/// the readable width so a long sentence wraps rather than running edge to edge.
public final class EmptyStateView: UIView {
    private let icon = UIImageView()
    private let titleLabel = UILabel()
    private let subtitleLabel = UILabel()
    private lazy var actionButton = UIButton(configuration: .borderless())
    private let stack = UIStackView()
    private var actionHandler: (() -> Void)?

    /// The glyph's point size. Large enough to anchor the block, small enough
    /// that it never competes with the words — the sentence is the message.
    private static let iconPointSize: CGFloat = 34

    /// The widest the text is allowed to get. Sentences set much wider than a
    /// paragraph become hard to track back to the next line, and an empty state
    /// on an iPad would otherwise stretch to the full width of the screen.
    private static let readableWidth: CGFloat = 320

    public init() {
        super.init(frame: .zero)

        icon.contentMode = .scaleAspectFit
        icon.tintColor = .tertiaryLabel
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(
            pointSize: Self.iconPointSize, weight: .regular
        )
        icon.setContentHuggingPriority(.required, for: .vertical)

        titleLabel.font = .appFont(forTextStyle: .headline)
        titleLabel.textColor = .label
        subtitleLabel.font = .appFont(forTextStyle: .subheadline)
        subtitleLabel.textColor = .secondaryLabel
        for label in [titleLabel, subtitleLabel] {
            label.adjustsFontForContentSizeCategory = true
            label.textAlignment = .center
            // Unbounded: an empty state that truncates its own explanation is
            // worse than one that is a line taller.
            label.numberOfLines = 0
        }

        actionButton.addAction(
            UIAction { [weak self] _ in self?.actionHandler?() }, for: .primaryActionTriggered
        )

        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = Spacing.sm
        [icon, titleLabel, subtitleLabel, actionButton].forEach(stack.addArrangedSubview)
        // A little more air above the action than between the lines of text, so
        // it reads as a separate offer rather than a third line.
        stack.setCustomSpacing(Spacing.lg, after: subtitleLabel)
        stack.setCustomSpacing(Spacing.md, after: icon)

        // ⚠️ So the view can SAY how tall it is. Centred and nothing more, it
        // fits to ZERO height and its stack simply draws outside the bounds —
        // which reads fine until a host has to know the block's height to place
        // it, and the profile's gallery does: it centres the block between the
        // header's bottom and the bottom chrome, and a block measured as zero
        // was centred in a band it did not fit, putting its glyph behind the tab
        // selector on iPhone SE 3.
        //
        // 999, not required: a host that pins this view into a box shorter than
        // the block keeps the old overflow rather than breaking, and
        // `systemLayoutSizeFitting` reads them either way.
        let spanTop = stack.topAnchor.constraint(greaterThanOrEqualTo: topAnchor)
        let spanBottom = stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor)
        spanTop.priority = UILayoutPriority(999)
        spanBottom.priority = UILayoutPriority(999)

        stack.constrain(in: self) { parent in
            stack.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            stack.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            stack.widthAnchor.constraint(lessThanOrEqualToConstant: Self.readableWidth)
            spanTop
            spanBottom
            // The margins win when the screen is narrower than the readable
            // width; `<=` on both means neither has to know about the other.
            stack.leadingAnchor.constraint(
                greaterThanOrEqualTo: parent.layoutMarginsGuide.leadingAnchor
            )
            stack.trailingAnchor.constraint(
                lessThanOrEqualTo: parent.layoutMarginsGuide.trailingAnchor
            )
        }

        // The whole block reads as one statement to VoiceOver rather than three
        // fragments; the action keeps its own element, because it is the one
        // part that DOES something.
        isAccessibilityElement = false
        accessibilityContainerType = .semanticGroup
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// ⚠️ ONLY THE ACTION TAKES A TOUCH (#797). The block is often laid over a
    /// whole screen — a failed thread under its composer, a failed profile
    /// under its bar — and its empty background must not swallow the touches
    /// meant for what is around it.
    public override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === stack ? nil : hit
    }

    /// Sets the whole state at once.
    ///
    /// One call rather than four properties, because these are facets of a
    /// single message and setting them independently invites a half-updated
    /// state — a title from one condition beside a subtitle from another.
    /// Absent parts are hidden, so a caller supplies only what it can say.
    public func configure(
        symbolName: String? = nil,
        title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        actionMenu: UIMenu? = nil,
        actionHandler: (() -> Void)? = nil
    ) {
        configure(
            image: symbolName.flatMap { UIImage.symbol(named: $0) },
            title: title,
            subtitle: subtitle,
            actionTitle: actionTitle,
            actionMenu: actionMenu,
            actionHandler: actionHandler
        )
    }

    /// Shows the action working — a spinner in the button, which stops taking
    /// taps — until the next `configure` (#797): a Try Again whose retry fails
    /// again would otherwise look like a dead tap.
    public func setActionBusy(_ busy: Bool) {
        actionButton.configuration?.showsActivityIndicator = busy
        actionButton.isEnabled = !busy
    }

    /// The image-taking form, for a caller whose glyph is not an SF Symbol.
    ///
    /// `actionMenu` makes the action a menu's button: a tap opens it, in
    /// place of `actionHandler` (the profile's first post, #3115).
    public func configure(
        image: UIImage?,
        title: String,
        subtitle: String? = nil,
        actionTitle: String? = nil,
        actionMenu: UIMenu? = nil,
        actionHandler: (() -> Void)? = nil
    ) {
        icon.image = image
        icon.isHidden = image == nil

        titleLabel.text = title
        titleLabel.isHidden = title.isEmpty

        subtitleLabel.text = subtitle
        // Emptiness counts as absence: a caller that computes a subtitle and
        // sometimes gets "" should not leave a blank line in the middle of the
        // block.
        subtitleLabel.isHidden = subtitle?.isEmpty ?? true

        // The handler, or the menu, is what makes the button real. A title
        // with nothing behind it would be an offer the view cannot keep.
        self.actionHandler = actionHandler
        actionButton.menu = actionMenu
        actionButton.showsMenuAsPrimaryAction = actionMenu != nil
        let showsAction = actionTitle?.isEmpty == false && (actionHandler != nil || actionMenu != nil)
        actionButton.isHidden = !showsAction
        actionButton.configuration?.title = showsAction ? actionTitle : nil
        setActionBusy(false)

        accessibilityLabel = [title, subtitle].compactMap { $0 }.joined(separator: ". ")
    }

    #if DEBUG
    /// The title shown — what a test reads.
    public var debugTitle: String? { titleLabel.isHidden ? nil : titleLabel.text }
    /// The action as it shows, nil with none.
    public var debugActionTitle: String? { actionButton.isHidden ? nil : actionButton.configuration?.title }
    /// The menu a tap on the action opens, nil when it runs its handler.
    public var debugActionMenu: UIMenu? { actionButton.showsMenuAsPrimaryAction ? actionButton.menu : nil }
    /// Taps the action, as a finger would.
    public func debugTapAction() { actionHandler?() }
    #endif
}
