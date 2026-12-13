import UIKit

/// The app's person row: identity disc, display name (with its seal), handle.
///
/// A plain `UICollectionViewListCell` carrying a system content configuration,
/// with the identity disc hung off it as a *leading accessory* rather than
/// laid out by hand. That is what keeps the row vanilla: the list cell keeps
/// ownership of its separators (inset past the accessory automatically), its
/// selection and highlight states, and its Dynamic Type metrics — none of
/// which a custom content view gets for free.
///
/// Lives here rather than in Chat, where it was written, because three
/// features now render the same row: the compose picker, the inbox's search
/// results, and the search screen. It reads `PersonRowContent` — four strings
/// and a flag — rather than any feature's display model, which is what let it
/// move at all: the old signature took a type carrying a `ProfileID`, and
/// DesignSystem depends on nothing.
public final class PersonListCell: UICollectionViewListCell {
    /// Created once per cell and handed back to the accessory on every
    /// configure — accessories replace their custom view wholesale, and
    /// allocating a fresh disc per reuse would churn a view per scrolled row.
    /// `MonogramAccessoryHost` documents why the disc needs a host at all.
    private let avatarHost = MonogramAccessoryHost()

    // Stated even though the body is empty: declaring ANY initializer suppresses
    // inheritance of the superclass's designated ones, so without this the
    // `init?(coder:)` below leaves `init(frame:)` an unimplemented stub — which
    // compiles cleanly and traps the first time the list dequeues a cell.
    public override init(frame: CGRect) {
        super.init(frame: frame)
        buildTextColumn()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The row height the app's people lists breathe at: two lines of type
    /// with a generous margin above and below.
    ///
    /// Computed from the fonts rather than fixed, so it tracks Dynamic Type —
    /// a constant would clip the text at the larger sizes.
    /// The height EVERY row of this cell takes, everywhere.
    ///
    /// ⚠️ **THE FACE PLUS 8 PT ABOVE AND BELOW, OR THE TEXT IF IT IS TALLER
    /// (#2420).** At the default text size that is 72 pt round the 56 pt face,
    /// Instagram's and TikTok's pitch; at the larger sizes two lines of type
    /// outgrow it and the row grows with them, as it always has.
    ///
    /// **Every row lands on it, whatever it holds.** A person's row is two
    /// lines and a remembered query's is one, so identical margins leave them
    /// ~16pt apart and the shorter rows read as a denser list. The only lever
    /// that reaches a one-line row is its own margin. `configure` computes
    /// that margin PER ROW: whatever it takes to land here.
    ///
    /// ⚠️ Three things that look like the fix and are not, all tried: a `>=`
    /// height constraint on `contentView` (the cell owns that frame and
    /// ignores it), the same on the text column (broken to fit below required,
    /// fighting UIKit's encapsulated height at required), and a taller leading
    /// accessory (accessories lay out INSIDE the row's height, they do not set
    /// it).
    ///
    /// It was briefly a per-host opt-in, on the theory that a list of only
    /// people is already uniform and should not pay for a problem it does not
    /// have. Every host wanted it in the end, so the knob is gone. Search's
    /// resting and typing lists pick the second named density, `compact`
    /// (#2853): a density, never a height (`PersonRowDensity`).
    ///
    /// ⚠️ Expressed in the SAME metrics the layout uses, so the two cannot
    /// drift. The gap between the lines counts — it used to be hidden inside
    /// `UIListContentConfiguration`, and leaving it out of this sum quietly
    /// shortened every row by exactly that gap.
    public static var comfortableRowHeight: CGFloat {
        rowHeight(compatibleWith: nil)
    }

    /// `comfortableRowHeight` at `traits`' text size (nil: the app's).
    static func rowHeight(compatibleWith traits: UITraitCollection?) -> CGFloat {
        PersonRowDensity.standard.rowHeight(lines: 2, compatibleWith: traits)
    }

    /// The face's own pitch: the 56 pt disc and its air above and below.
    static var faceRowHeight: CGFloat {
        MonogramAvatarView.rowDiameter + PersonRowDensity.standard.slotAir(lines: 2) * 2
    }

    /// Fires when the trailing button is tapped. Passed to `configure` rather
    /// than assigned afterwards: whether the row HAS a button is decided while
    /// its accessories are being built, and a handler set a line later would
    /// arrive after that decision had already been made without it.
    private var onTrailingTap: (() -> Void)?

    /// Frame-based host for the trailing button (the ✕, "View on map"), sized
    /// by a constant rather than by the button inside it.
    ///
    /// ⚠️ **A bare `UIButton` as the accessory looks right and is not
    /// tappable.** It shipped that way once and was caught in the simulator:
    /// the glyph drew in the correct place, but tapping it selected the row.
    /// `UIButton.Configuration` resolves at the button's next update pass, not
    /// on assignment, so when the accessory reserves `.actual` width at
    /// install time the button still reports no intrinsic size — a zero-width
    /// slot, and hit-testing misses a control the eye can plainly see.
    private final class TrailingButtonView: UIView {
        /// A 44pt square: the art is a small glyph, and the tappable area
        /// should be the standard target rather than the size of the drawing.
        static let side: CGFloat = 44

        let button = UIButton(type: .system)

        override var intrinsicContentSize: CGSize {
            CGSize(width: Self.side, height: Self.side)
        }

        init() {
            super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
            var configuration = UIButton.Configuration.plain()
            configuration.contentInsets = .zero
            button.configuration = configuration
            button.pin(to: self)
        }

        func apply(_ action: PersonRowTrailingAction) {
            button.configuration?.image = action.image
            button.configuration?.baseForegroundColor = action.tint
            button.configuration?.showsActivityIndicator = action.isBusy
            button.accessibilityLabel = action.accessibilityLabel
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
    }

    /// The row's text, laid out by hand rather than by
    /// `UIListContentConfiguration`.
    ///
    /// ⚠️ **The second line needs two labels that truncate independently**, and
    /// a content configuration has exactly one `secondaryText`. Put the context
    /// in that string and it shares the handle's truncation: a long handle on a
    /// narrow screen swallows it. Put it in a trailing ACCESSORY instead — the
    /// first thing tried — and it is correct but detached, sitting at the row's
    /// outer edge like a timestamp rather than reading as part of the handle
    /// line. Owning the column is what buys "handle gives way, context stays,
    /// both on the same line".
    ///
    /// What that costs, and is paid for below: the system's type ramp, its
    /// margins, and its self-sizing all become this cell's job.
    private let nameLabel = UILabel()
    private let handleLabel = UILabel()
    private let separatorLabel = UILabel()
    private let contextLabel = UILabel()
    private lazy var subtitleRow = SteadyStackView(
        arrangedSubviews: [handleLabel, separatorLabel, contextLabel]
    )
    private lazy var textColumn = SteadyStackView(arrangedSubviews: [nameLabel, subtitleRow])
    /// The text column's top and bottom pins, held so the row's height can be
    /// set by widening them.
    ///
    /// ⚠️ **A `>=` height constraint does not work here**, on the content view
    /// OR on the column: the content view is frame-driven, so anything below
    /// required gets broken to fit it and anything at required fights UIKit's
    /// own encapsulated height. Growing the MARGINS is unambiguous — every
    /// constraint stays required, and the row is exactly as tall as the
    /// arithmetic says.
    private var topPin: NSLayoutConstraint?
    private var bottomPin: NSLayoutConstraint?
    /// From the slot to the text: the density's (#2853).
    private var leadingPin: NSLayoutConstraint?

    private func buildTextColumn() {
        nameLabel.font = .appFont(forTextStyle: .headline)
        nameLabel.textColor = .label
        handleLabel.font = .appFont(forTextStyle: .subheadline)
        handleLabel.textColor = .secondaryLabel
        // Same size and weight as the handle, one step quieter in colour: the
        // context is a peer of the handle, not a second subtitle competing
        // with it, and not something the eye should land on first.
        contextLabel.font = .appFont(forTextStyle: .subheadline)
        contextLabel.textColor = .tertiaryLabel
        separatorLabel.font = .appFont(forTextStyle: .subheadline)
        separatorLabel.textColor = .tertiaryLabel
        separatorLabel.text = "•"

        for label in [nameLabel, handleLabel, separatorLabel, contextLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
        // The handle is the only thing on the line that may lose characters.
        handleLabel.lineBreakMode = .byTruncatingTail
        handleLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for label in [separatorLabel, contextLabel] {
            label.setContentCompressionResistancePriority(.required, for: .horizontal)
            label.setContentHuggingPriority(.required, for: .horizontal)
        }

        subtitleRow.axis = .horizontal
        // ⚠️ `.fill`, not `.firstBaseline`: the three labels share one font,
        // so their baselines meet either way, and a first-baseline stack
        // holding the context alone came out a pixel taller than its label
        // (49.33 for 49 at XXXL) — a row one pixel off its pitch (#2853).
        subtitleRow.alignment = .fill
        subtitleRow.spacing = Spacing.xs
        textColumn.axis = .vertical
        textColumn.alignment = .leading
        textColumn.spacing = PersonRowDensity.lineSpacing
        // ⚠️ The leading inset is the gap to the DISC. UIKit already insets
        // `contentView` past a leading accessory, but it leaves no air between
        // them — without this the name starts hard against the avatar.
        let margin = PersonRowDensity.standard.textMargin
        let top = textColumn.topAnchor.constraint(equalTo: contentView.topAnchor, constant: margin)
        let bottom = contentView.bottomAnchor.constraint(equalTo: textColumn.bottomAnchor, constant: margin)
        let leading = textColumn.leadingAnchor.constraint(
            equalTo: contentView.leadingAnchor, constant: PersonRowDensity.standard.textGap
        )
        topPin = top
        bottomPin = bottom
        leadingPin = leading
        textColumn.constrain(in: contentView) { parent in
            top
            bottom
            leading
            textColumn.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
        }
        // ⚠️ And the separator follows the TEXT, not the cell. A list cell
        // aligns its separator to whatever the content configuration drew;
        // with a hand-built column it has nothing to follow and runs the full
        // width, under the avatar, which reads as a different list. This is
        // the documented hook for saying where the text starts.
        separatorLayoutGuide.leadingAnchor.constraint(
            equalTo: textColumn.leadingAnchor
        ).isActive = true
    }

    private lazy var trailingHost: TrailingButtonView = {
        let host = TrailingButtonView()
        host.button.addAction(
            UIAction { [weak self] _ in self?.onTrailingTap?() }, for: .primaryActionTriggered
        )
        return host
    }()

    /// What the text column was last laid out for — its line count and the
    /// row's height — so a reconfigure that only adds or drops the second
    /// line can glide the name instead of snapping it. Nil on a fresh or
    /// recycled cell: a row's first configure never animates.
    private var shownText: (lines: Int, rowHeight: CGFloat)?

    /// The name glides between the centre and the top line, and the second
    /// line fades in, when THE SAME ROW gains or loses that line (#2853, the
    /// owner 2026-12-12): the row's height and the face stay put, so this is
    /// the only thing that moves.
    ///
    /// ⚠️ **Only a reconfigure of a row on screen.** A fresh dequeue and a
    /// recycled cell have no `shownText` (`prepareForReuse`), a row off
    /// screen has no window, and a row whose height changes with the line (a
    /// compact query, which never has one) is the list's to move: none of
    /// them glides. ⚠️ A TRANSFORM, not the pins: `layoutSubviews` lays the
    /// column out without animation (see there), so the pins jump to their
    /// new values and the transform carries the eye from the old place to the
    /// new one over 0.2 s. Reduce Motion: no glide, the line still fades in.
    private func glideText(from previousMargin: CGFloat, to margin: CGFloat, lines: Int, rowHeight: CGFloat) {
        defer { shownText = (lines, rowHeight) }
        guard let shown = shownText, shown.lines != lines, abs(shown.rowHeight - rowHeight) < 0.5,
              window != nil else { return }
        // Where the column is drawn now, mid-glide included, relative to where
        // the new pins put it.
        let drawnOffset = textColumn.layer.presentation()?.affineTransform().ty ?? textColumn.transform.ty
        let offset = UIAccessibility.isReduceMotionEnabled ? 0 : previousMargin + drawnOffset - margin
        UIView.performWithoutAnimation {
            contentView.layoutIfNeeded()
            textColumn.transform = CGAffineTransform(translationX: 0, y: offset)
            if lines > 1 { subtitleRow.alpha = 0 }
        }
        UIView.animate(
            withDuration: Self.textGlideDuration, delay: 0,
            options: [.beginFromCurrentState, .overrideInheritedDuration, .overrideInheritedCurve,
                      .curveEaseInOut, .allowUserInteraction]
        ) {
            self.textColumn.transform = .identity
            self.subtitleRow.alpha = 1
        }
    }

    /// The name's glide and the second line's fade (#2853).
    static let textGlideDuration: TimeInterval = 0.2

    private func pixelCeiled(_ value: CGFloat) -> CGFloat {
        let scale = max(traitCollection.displayScale, 1)
        return (value * scale).rounded(.up) / scale
    }

    public override func prepareForReuse() {
        super.prepareForReuse()
        // A recycled row starts still: no glide carried over, nothing to glide from.
        shownText = nil
        textColumn.layer.removeAllAnimations()
        subtitleRow.layer.removeAllAnimations()
        textColumn.transform = .identity
        subtitleRow.alpha = 1
        // A recycled row must not wear the previous person's face for the
        // moment before its own picture arrives — or forever, if it has none.
        avatarHost.reset()
        onTrailingTap = nil
        accessibilityCustomActions = nil
    }

    /// The picture for this row, once its caller has one. Rows without an
    /// avatar simply never call it and keep their initials.
    /// ⚠️ **THE ROW'S INSIDES NEVER ANIMATE; THE ROW DOES.** A cell inserted by
    /// an animated snapshot apply — the search screen's skeleton giving way to
    /// people — is laid out INSIDE the collection view's animation block, and
    /// every frame the layout engine hands a label there becomes an implicit
    /// animation. Filmed: the context label revealed itself left to right
    /// ("Follow", "Followi", "Following") over ~15 frames while the name and
    /// the handle stood still. Traced with a display link: `bounds.size` and
    /// `position` animations on the subtitle row and its context label, none
    /// on the column, the content view or the cell — the stack's own layout
    /// pass, not the cell's, which is why a flush at configure time changed
    /// nothing. So the layout passes themselves run with animations off: this
    /// one for the cell's direct subviews, `SteadyStackView`'s for the labels
    /// the stacks place. The cell's FRAME is still set by the collection view
    /// outside these passes, so a row that moves still slides, and a row that
    /// arrives still fades — whole.
    override public func layoutSubviews() {
        UIView.performWithoutAnimation { super.layoutSubviews() }
    }

    /// The app's avatar in the row's disc (#1750): set once per cell by
    /// MediaCore's `PersonListCell.avatar`, which then loads the picture with
    /// its skeleton. DesignSystem cannot load a URL itself.
    public var avatarSlot: AvatarSlotView? {
        get { avatarHost.avatar }
        set { if let newValue { avatarHost.install(newValue) } }
    }

    /// `onDelete` non-nil is what puts a ✕ on the row: the search history's.
    /// `density`: the list's (#2853) — `standard` but in Search's resting and
    /// typing lists.
    public func configure(
        with model: PersonRowContent, onDelete: (() -> Void)? = nil, density: PersonRowDensity = .standard
    ) {
        configure(with: model, trailing: onDelete.map { .remove(model.displayName, handler: $0) }, density: density)
    }

    /// The row with one trailing button, or none: the history's ✕, the
    /// search results' "View on map" (#2713), a completion's ↖ (#2854).
    public func configure(
        with model: PersonRowContent, trailing: PersonRowTrailingAction?, density: PersonRowDensity = .standard
    ) {
        onTrailingTap = trailing?.handler
        avatarHost.setDensity(density)
        leadingPin?.constant = density.textGap
        switch model.subject {
        case .person: avatarHost.setMonogram(model.monogram)
        case .symbol(let systemName): avatarHost.setSymbol(systemName)
        }

        nameLabel.attributedText = Self.nameText(for: model)
        handleLabel.text = model.handle
        // Hidden, not empty: a stack view skips a hidden arranged subview
        // entirely, so a handle-less row collapses to one line and a
        // context-less row shows no stray bullet.
        handleLabel.isHidden = model.handle.isEmpty
        contextLabel.text = model.context.label
        contextLabel.isHidden = model.context.label == nil
        // The bullet only earns its place between two things.
        separatorLabel.isHidden = handleLabel.isHidden || contextLabel.isHidden
        subtitleRow.isHidden = handleLabel.isHidden && contextLabel.isHidden

        // Whatever margin it takes to reach the target from THIS row's text —
        // more for a one-line row than a two-line one, which is exactly what
        // makes the two land on the same height: every row in `standard`, a
        // person's in `compact` (56, its name centred until the second line
        // lands, #2853), the rest on the density's one-line height (48).
        // ⚠️ THE LABELS' OWN HEIGHTS, not the fonts' line heights: a label
        // rounds its height up to the pixel, so the arithmetic landed every
        // row a pixel or two over its pitch (72.67, 56.67 on a 3× screen).
        // The TARGET is the same sum for every state of the row — the name
        // and a pixel-rounded line of the subtitle's type — so a row lands on
        // one height with and without its second line at every text size.
        let lines = subtitleRow.isHidden ? 1 : 2
        let reserved = density.reservedLines(lines, for: model.subject)
        let nameHeight = nameLabel.intrinsicContentSize.height
        let secondLine = pixelCeiled(handleLabel.font.lineHeight)
        let subtitleHeight = [handleLabel, contextLabel].filter { !$0.isHidden }
            .map(\.intrinsicContentSize.height).max() ?? secondLine
        let columnHeight = nameHeight + (lines > 1 ? textColumn.spacing + subtitleHeight : 0)
        let reservedColumn = nameHeight + (reserved > 1 ? textColumn.spacing + secondLine : 0)
        let rowHeight = max(density.rowHeight(lines: reserved), reservedColumn + density.textMargin * 2)
        let previousMargin = topPin?.constant ?? 0
        let margin = (rowHeight - columnHeight) / 2
        topPin?.constant = margin
        bottomPin?.constant = margin
        glideText(from: previousMargin, to: margin, lines: lines, rowHeight: rowHeight)

        // The disc, and a button only where the host asked for one. A row
        // that needs a whole action COLUMN is not this row — see
        // `RelationshipListCell`, which is this anatomy with a follow button
        // and stays its own type because of it.
        if let trailing { trailingHost.apply(trailing) }
        accessories = trailing == nil ? [avatarHost.leadingAccessory] : [
            avatarHost.leadingAccessory,
            .customView(configuration: .init(
                customView: trailingHost,
                placement: .trailing(displayed: .always),
                reservedLayoutWidth: .actual
            ))
        ]

        accessibilityLabel = [model.displayName, model.handle, model.context.label]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")
        // The button is small: the row carries it as a custom action too, so
        // a VoiceOver user does not have to find it (#2854).
        accessibilityCustomActions = trailing.map { trailing in
            [UIAccessibilityCustomAction(name: trailing.accessibilityLabel) { [weak self] _ in
                guard let tap = self?.onTrailingTap else { return false }
                tap()
                return true
            }]
        }
    }

    #if DEBUG
    /// The trailing button's label, nil without one, and a tap on it. Tests.
    public var debugTrailingLabel: String? { onTrailingTap == nil ? nil : trailingHost.button.accessibilityLabel }
    public func debugTapTrailing() { onTrailingTap?() }
    /// The density's geometry as configured: the slot and the gap to the
    /// text. Tests.
    public var debugSlot: CGFloat { avatarHost.intrinsicContentSize.width }
    public var debugTextGap: CGFloat { leadingPin?.constant ?? 0 }
    /// The face's frame in the row, and the name's (as laid out, the glide's
    /// transform left out). Tests.
    public var debugFaceFrame: CGRect { avatarHost.convert(avatarHost.bounds, to: self) }
    public var debugNameFrame: CGRect {
        let size = textColumn.bounds.size
        let column = CGPoint(x: textColumn.center.x - size.width / 2, y: textColumn.center.y - size.height / 2)
        return contentView.convert(nameLabel.frame.offsetBy(dx: column.x, dy: column.y), to: self)
    }
    /// Whether the name is gliding between the centre and the top line. Tests.
    public var debugIsGliding: Bool { textColumn.layer.animationKeys()?.isEmpty == false }
    #endif

    /// The name, with the verification seal inline after it.
    ///
    /// An attachment rather than a second accessory: the badge belongs to the
    /// name — it should sit against the last letter and move with it when the
    /// text wraps or scales — where a trailing accessory would pin it to the
    /// far edge of the row, next to the progress spinner.
    private static func nameText(for model: PersonRowContent) -> NSAttributedString {
        let font = UIFont.appFont(forTextStyle: .headline)
        let name = NSMutableAttributedString(
            string: model.displayName,
            attributes: [.font: font, .foregroundColor: UIColor.label]
        )
        guard model.isVerified else { return name }

        let seal = NSTextAttachment()
        seal.image = UIImage.symbol(named: "checkmark.seal.fill", configuration: UIImage.SymbolConfiguration(font: font))?.withTintColor(.systemBlue, renderingMode: .alwaysOriginal)
        name.append(NSAttributedString(string: "\u{00A0}"))
        name.append(NSAttributedString(attachment: seal))
        return name
    }
}

/// A stack view whose layout pass never animates the frames it hands out —
/// see `PersonListCell.layoutSubviews`.
private final class SteadyStackView: UIStackView {
    override func layoutSubviews() {
        UIView.performWithoutAnimation { super.layoutSubviews() }
    }
}

/// A person row's one trailing button (#2713): the search history's ✕, the
/// search results' "View on map". One at most: a row that needs a column of
/// actions is `RelationshipListCell`.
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
            image: UIImage.symbol(named: "xmark"), tint: .tertiaryLabel,
            accessibilityLabel: "Remove \(displayName)", handler: handler
        )
    }

    /// A search completion's ↖ (#2854): put `text` in the field to keep
    /// typing from. The ✕'s sibling — the same size, weight and tint, the
    /// same 44 pt target — so the two read as one family of accessories;
    /// the system's arrow, the convention of every large search list.
    public static func fillSearch(_ text: String, handler: @escaping () -> Void) -> Self {
        Self(
            image: UIImage.symbol(named: "arrow.up.left"), tint: .tertiaryLabel,
            accessibilityLabel: "Fill search with “\(text)”", handler: handler
        )
    }
}
