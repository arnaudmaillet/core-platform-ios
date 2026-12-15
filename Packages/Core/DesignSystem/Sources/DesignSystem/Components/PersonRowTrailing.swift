import UIKit

/// The ONE trailing slot of a person row (`PersonListCell`, #2902): what
/// stands at the row's trailing edge, if anything.
///
/// ⚠️ **ONE SLOT, NEVER TWO.** A host gives the row one of these and never
/// writes its `accessories` itself (`PersonListContractGuardTests`): a host
/// that did replaced the row's face along with the old accessory — a row of
/// requests with its Approve and its ✕ and no one to approve — or stacked a
/// second accessory beside the first. A request's two answers are ONE
/// control (`answer`), not two.
public enum PersonRowTrailing {
    /// Nothing.
    case none
    /// The search history's ✕: forget this row. The name is the row's, for
    /// VoiceOver.
    case remove(String, handler: () -> Void)
    /// A search completion's ↖ (#2854): put the text in the field.
    case fill(String, handler: () -> Void)
    /// The viewer's standing with this person: Follow, Follow Back,
    /// Following, Requested (the followers / following / friends lists).
    case relationship(PersonRowRelationship)
    /// A request's two answers, Approve and ✕, as one control.
    case answer(PersonRowAnswer)
    /// Any other glyph action: "View on map" (#2713), a "…" menu.
    case custom(PersonRowTrailingAction)
    /// A picker's tick, its place kept when off so the row's width never moves.
    case checkmark(isOn: Bool)
    /// The row's action is under way (#1775): the kit's loader.
    case busy
    /// The row opens a screen.
    case disclosure

    /// A tap's action, for VoiceOver's custom actions; nil when the slot has
    /// no button or more than one.
    var tapAction: (label: String, handler: () -> Void)? {
        switch self {
        case .remove, .fill, .custom: glyphAction.map { ($0.accessibilityLabel, $0.handler) }
        case .relationship(let relationship): relationship.accessibilityLabel.map { ($0, relationship.handler) }
        case .none, .answer, .checkmark, .busy, .disclosure: nil
        }
    }

    /// The glyph button's description, for the three slots that are one.
    var glyphAction: PersonRowTrailingAction? {
        switch self {
        case .remove(let name, let handler): .remove(name, handler: handler)
        case .fill(let text, let handler): .fillSearch(text, handler: handler)
        case .custom(let action): action
        default: nil
        }
    }
}

/// A person row's one glyph button: the search history's ✕, the search
/// results' "View on map" (#2713), a completion's ↖ (#2854).
public struct PersonRowTrailingAction {
    public var image: UIImage?
    public var tint: UIColor
    public var accessibilityLabel: String
    /// A spinner in the glyph's place while the tap's answer is on its way.
    public var isBusy: Bool
    public var handler: () -> Void

    public init(
        image: UIImage?, tint: UIColor, accessibilityLabel: String, isBusy: Bool = false,
        handler: @escaping () -> Void
    ) {
        self.image = image
        self.tint = tint
        self.accessibilityLabel = accessibilityLabel
        self.isBusy = isBusy
        self.handler = handler
    }

    /// The search history's ✕: forget this person.
    public static func remove(_ displayName: String, handler: @escaping () -> Void) -> Self {
        Self(
            image: AppSymbol.closeMark.image(role: .control), tint: .tertiaryLabel,
            accessibilityLabel: "Remove \(displayName)", handler: handler
        )
    }

    /// A search completion's ↖ (#2854): put `text` in the field to keep
    /// typing from. The ✕'s sibling — the same size, weight and tint, the
    /// same 44 pt target — so the two read as one family of accessories;
    /// the arrow of every large search list, in the owner's drawing (#2955).
    public static func fillSearch(_ text: String, handler: @escaping () -> Void) -> Self {
        Self(
            image: AppSymbol.arrowUpLeft.image(role: .control), tint: .tertiaryLabel,
            accessibilityLabel: "Fill search with “\(text)”", handler: handler
        )
    }
}

/// The viewer's standing with the row's person, on the row action (#2231):
/// an invitation (Follow, Follow Back) on the tinted ground, a fact
/// (Following, Requested) on the quiet, selected one.
public struct PersonRowRelationship {
    /// Who the row shows: the same person changing standing blurs the title
    /// over (#931); a new person — a recycled row — takes theirs at once.
    public var person: String
    public var title: String
    public var isSelected: Bool
    /// The button's own VoiceOver label, naming the person: "Follow" alone
    /// is ambiguous in a list of forty.
    public var accessibilityLabel: String?
    /// Every title this list's button can show. The slot is as wide as the
    /// longest (#726), so a change of standing morphs in place and every
    /// pill keeps one right edge.
    public var titles: [String]
    public var handler: () -> Void

    public init(
        person: String, title: String, isSelected: Bool, accessibilityLabel: String?, titles: [String],
        handler: @escaping () -> Void
    ) {
        self.person = person
        self.title = title
        self.isSelected = isSelected
        self.accessibilityLabel = accessibilityLabel
        self.titles = titles
        self.handler = handler
    }
}

/// A request's two answers (a follow request, a channel's join request):
/// Approve on the row action's tinted ground (#2231 — repeated on every
/// row, so never a solid capsule), then a bare ✕.
public struct PersonRowAnswer {
    /// The person asking, for the buttons' VoiceOver labels.
    public var name: String
    public var onApprove: () -> Void
    public var onDecline: () -> Void

    public init(name: String, onApprove: @escaping () -> Void, onDecline: @escaping () -> Void) {
        self.name = name
        self.onApprove = onApprove
        self.onDecline = onDecline
    }
}

// MARK: - The slot's views

/// Frame-based host for the glyph button (the ✕, "View on map"), sized by a
/// constant rather than by the button inside it.
///
/// ⚠️ **A bare `UIButton` as the accessory looks right and is not
/// tappable.** It shipped that way once and was caught in the simulator: the
/// glyph drew in the correct place, but tapping it selected the row.
/// `UIButton.Configuration` resolves at the button's next update pass, not on
/// assignment, so when the accessory reserves `.actual` width at install time
/// the button still reports no intrinsic size — a zero-width slot, and
/// hit-testing misses a control the eye can plainly see.
final class PersonRowGlyphButtonView: UIView {
    /// A 44pt square: the art is a small glyph, and the tappable area should
    /// be the standard target rather than the size of the drawing.
    static let side: CGFloat = 44

    let button = UIButton(type: .system)
    var onTap: (() -> Void)?

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.side, height: Self.side)
    }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        button.configuration = configuration
        button.pin(to: self)
        button.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
    }

    func apply(_ action: PersonRowTrailingAction) {
        button.configuration?.image = action.image
        button.configuration?.baseForegroundColor = action.tint
        button.configuration?.showsActivityIndicator = action.isBusy
        button.accessibilityLabel = action.accessibilityLabel
        onTap = action.handler
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// Host for the relationship button, as wide as the **longest title the
/// list's button can ever show**, the button inside it pinned to its
/// trailing edge at its own title's width.
///
/// The host's width is the same on every row, so the accessory never has to
/// be resized after it is installed (it reserves `.actual` width once). The
/// button inside resizes freely — springing to its new title's width as the
/// title blurs over (`AppButton`, #931/#932) — and every pill keeps one right
/// edge.
///
/// ⚠️ THE LONGEST OF ALL THE TITLES (#726). The width was once measured from
/// "Following" alone; "Follow Back" (#717) is longer, and wrapped onto two
/// lines inside a host one word too narrow.
final class PersonRowRelationshipView: UIView {
    let button: AppButton = {
        let button = AppButton(aspect: .rowAction, size: .row, content: .title("Follow"))
        button.isToggle = true
        return button
    }()
    var onTap: (() -> Void)?
    private var titles: [String] = []
    /// Who the button last showed, and what: a change for the same person
    /// blurs over, a new person does not.
    private var shown: (person: String, title: String)?

    override var intrinsicContentSize: CGSize {
        CGSize(width: Self.reservedWidth(for: titles, traits: traitCollection), height: UIView.noIntrinsicMetric)
    }

    init() {
        super.init(frame: .zero)
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.trailingAnchor.constraint(equalTo: trailingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            button.leadingAnchor.constraint(greaterThanOrEqualTo: leadingAnchor)
        ])
        button.addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(_ relationship: PersonRowRelationship) {
        if titles != relationship.titles {
            titles = relationship.titles
            invalidateIntrinsicContentSize()
        }
        let changes = shown.map { $0.person == relationship.person && $0.title != relationship.title } ?? false
        button.setContent(.title(relationship.title), selected: relationship.isSelected, animated: changes)
        button.accessibilityLabel = relationship.accessibilityLabel
        onTap = relationship.handler
        shown = (relationship.person, relationship.title)
    }

    /// A recycled row starts with no one shown.
    func forget() { shown = nil }

    /// Measured from real configured buttons — the capsule's content insets
    /// aren't knowable by arithmetic — and memoized per content-size category
    /// and titles, so it costs one probe per title per Dynamic Type setting
    /// rather than per row.
    private static var cached: (category: UIContentSizeCategory, titles: [String], width: CGFloat)?

    static func reservedWidth(for titles: [String], traits: UITraitCollection) -> CGFloat {
        let category = traits.preferredContentSizeCategory
        if let cached, cached.category == category, cached.titles == titles { return cached.width }
        let probe = AppButton(aspect: .rowAction, size: .row, content: .title("Follow"))
        // ⚠️ TYPED BY HAND: Xcode 26 (CI) inferred the closure's result as
        // Double and would not convert it into the cache's CGFloat tuple.
        let widths: [CGFloat] = titles.map { title in
            let fitted: CGFloat = probe.fittingSize(for: .title(title)).width
            return fitted.rounded(.up)
        }
        let width: CGFloat = widths.max() ?? 0
        cached = (category: category, titles: titles, width: width)
        return width
    }
}

/// A request's Approve and ✕, one accessory. Frame-based on the outside, as
/// UIKit asserts a custom accessory must be, laid out by constraints inside.
final class PersonRowAnswerView: UIView {
    let approve = AppButton(aspect: .rowAction, size: .row, content: .title("Approve"))
    let decline: AppIconButton = {
        let button = AppIconButton(style: .glyph, content: .symbol(AppSymbol.closeMark.rawValue))
        button.inkColor = .secondaryLabel
        return button
    }()
    private var onApprove: (() -> Void)?
    private var onDecline: (() -> Void)?
    private let stack: UIStackView

    override var intrinsicContentSize: CGSize {
        let size = stack.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    init() {
        stack = UIStackView(arrangedSubviews: [approve, decline])
        super.init(frame: .zero)
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Spacing.sm
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.centerYAnchor.constraint(equalTo: centerYAnchor)
        ])
        frame.size = intrinsicContentSize
        approve.addAction(UIAction { [weak self] _ in self?.onApprove?() }, for: .primaryActionTriggered)
        decline.addAction(UIAction { [weak self] _ in self?.onDecline?() }, for: .primaryActionTriggered)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func apply(_ answer: PersonRowAnswer) {
        approve.accessibilityLabel = "Approve \(answer.name)"
        decline.accessibilityLabel = "Decline \(answer.name)"
        onApprove = answer.onApprove
        onDecline = answer.onDecline
    }
}
