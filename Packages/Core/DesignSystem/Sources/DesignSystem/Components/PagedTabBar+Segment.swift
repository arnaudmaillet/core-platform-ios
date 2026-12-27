import UIKit

// MARK: - Segment

/// One segment: a stacked pair of labels (regular and semibold) that crossfade,
/// plus an optional count badge. Its width is pinned to the SEMIBOLD
/// measurement so selection can never reflow the row.
///
/// **A segment with a glyph** (#2953, `SelectorTab`) is its glyph, outline
/// at rest and fill when selected (#2777), and its semibold title UNFOLDS
/// with the selection's strength: the width it pins grows with the title
/// as far as the strength lets it out, so the row reflows on purpose, in
/// step with the pages, and the neighbours slide. Out of `PagedTabBar.swift`,
/// which may not grow (`FileSizeGuardTests`).
final class PagedTabBarSegment: UIButton {
    private let plainLabel = UILabel()
    private let boldLabel = UILabel()
    private let badge: PagedTabBarBadge
    private let content = UIStackView()
    private let title: String
    /// The tab's glyph (#2953): nil for a title-only segment.
    private let symbol: AppSymbol?
    private let outlineGlyph = UIImageView()
    private let fillGlyph = UIImageView()
    private let glyphBox = UIView()
    /// Clips the semibold title to the share the strength lets out.
    private let titleClip = UIView()
    private var titleClipWidth: NSLayoutConstraint?
    private var glyphBoxSize: [NSLayoutConstraint] = []
    /// The glyph as it moves (#3179), made by the first tap or swipe onto it.
    private(set) var animatedGlyph: AnimatedGlyphIcon?
    /// Breathing room added around the measured title; see `Style.segmentPadding`.
    private let titlePadding: CGFloat
    /// How hard this segment insists on its measured width; see where the
    /// constraint is built for why the two hosts differ.
    private let widthPriority: UILayoutPriority
    /// The titles' type ramp, handed down by the host's style — see
    /// `Style.titleTextStyle` for why a title slot runs smaller than a
    /// floating bar.
    private var textStyle: UIFont.TextStyle
    /// Where Dynamic Type stops growing the titles; also from the style.
    private var maximumPointSize: CGFloat
    private var pinnedWidthConstraint: NSLayoutConstraint!

    /// The width this segment has just asked for on its own account — its
    /// title, badge and padding, floored at a disk — readable the instant it
    /// is set, where the resolved frame is a layout pass behind. A hugging
    /// bar sums these to state its own size; a spread one adds `slackShare`.
    private(set) var pinnedWidth: CGFloat = 0

    /// The share of a spread row's slack this segment carries beyond its own
    /// width — see `PagedTabBar.RowArrangement.naturalsSpread`.
    var slackShare: CGFloat = 0 {
        didSet {
            guard slackShare != oldValue else { return }
            pinnedWidthConstraint.constant = pinnedWidth + slackShare
        }
    }

    /// The pill's laid-out size, for a host asserting its margins.
    var badgeSize: CGSize { badge.bounds.size }

    /// The smallest width this segment may take — see `updatePinnedWidth`.
    ///
    /// The lens is the segment inset by the clearance on every side of the
    /// VISIBLE capsule, so it is a disk exactly when the segment is at least as
    /// wide as the capsule is tall. Stated from the style at birth (the
    /// capsule's own height) and re-stated by the bar once the capsule has real
    /// bounds, since a host can stretch the capsule taller than the style says
    /// (an accessory's 48pt container) or reach beyond the bar (a platter).
    var diskFloor: CGFloat {
        didSet { if diskFloor != oldValue { updatePinnedWidth() } }
    }

    /// The gap between the title and its badge, handed down by the style.
    private let badgeSpacing: CGFloat

    /// How far the contents sit from the segment's centre, so that unequal
    /// leading and trailing insets both come out at their stated values.
    private let contentOffset: CGFloat

    /// The selected title's weight, and the unselected one's colour (the
    /// style's: semibold and `secondaryLabel`, or a segmented control's).
    private let selectedWeight: UIFont.Weight
    private let plainColour: UIColor

    init(
        title: String,
        symbol: AppSymbol? = nil,
        titlePadding: CGFloat,
        selectedWeight: UIFont.Weight = .semibold,
        plainColour: UIColor = .secondaryLabel,
        widthPriority: UILayoutPriority,
        textStyle: UIFont.TextStyle,
        maximumPointSize: CGFloat,
        maximumBadgePointSize: CGFloat,
        badgeHeight: CGFloat,
        badgeSpacing: CGFloat,
        contentOffset: CGFloat,
        diskFloor: CGFloat
    ) {
        self.title = title
        self.symbol = symbol
        self.titlePadding = titlePadding
        self.selectedWeight = selectedWeight
        self.plainColour = plainColour
        self.widthPriority = widthPriority
        self.textStyle = textStyle
        self.maximumPointSize = maximumPointSize
        self.badgeSpacing = badgeSpacing
        self.contentOffset = contentOffset
        self.diskFloor = diskFloor
        badge = PagedTabBarBadge(maximumPointSize: maximumBadgePointSize, height: badgeHeight)
        super.init(frame: .zero)

        for (label, weight) in [(plainLabel, UIFont.Weight.regular), (boldLabel, selectedWeight)] {
            label.text = title
            label.font = .preferredFont(forTextStyle: textStyle, weight: weight, maximumPointSize: maximumPointSize)
            label.adjustsFontForContentSizeCategory = true
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            // The TITLE is what gives when there is not enough room. A title
            // that loses its tail is still a title you can read and tap; a
            // badge that loses its tail is a wrong number ("12" cropped to "1"
            // is not a smaller count, it is a lie), and a badge cropped to a
            // sliver is furniture. So the label truncates and the badge, below,
            // refuses to compress at all.
            label.lineBreakMode = .byTruncatingTail
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }
        // Both labels stay opaque; the crossfade lives in their colours — see
        // `setSelectionStrength`.
        plainLabel.textColor = Self.fadedColour(plainColour, to: 1)
        boldLabel.textColor = Self.fadedColour(.label, to: 0)

        // The SEMIBOLD label defines the geometry (it is the wider of the
        // pair); the regular one is centred on top of it and only ever
        // crossfades, so neither weight can move the other's layout.
        if symbol != nil {
            arrangeGlyph()
        } else {
            content.addArrangedSubview(boldLabel)
            content.spacing = badgeSpacing
        }
        content.addArrangedSubview(badge)
        content.axis = .horizontal
        content.alignment = .center
        content.isUserInteractionEnabled = false
        content.constrain(in: self) { parent in
            // Offset, not centred: the two horizontal insets differ, and this
            // half-difference is what makes each of them come out at its stated
            // value. See `Style.contentOffset`.
            content.centerXAnchor.constraint(equalTo: parent.centerXAnchor, constant: contentOffset)
            content.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
            // Bounds the content to its segment, which is what turns "too
            // narrow" into truncation. Centred content with no width bound does
            // not compress — it simply overflows its segment and draws over the
            // neighbouring one, so the compression-resistance priorities above
            // would never come into play at all.
            content.widthAnchor.constraint(lessThanOrEqualTo: parent.widthAnchor)
        }
        plainLabel.constrain(in: self) { _ in
            plainLabel.centerXAnchor.constraint(equalTo: boldLabel.centerXAnchor)
            plainLabel.centerYAnchor.constraint(equalTo: boldLabel.centerYAnchor)
            // Truncation has to reach BOTH weights or it reaches neither: the
            // regular label is centred on the semibold one and otherwise keeps
            // its own intrinsic width, so under compression the semibold would
            // shorten to "Activi…" while the regular kept drawing "Activity"
            // through it at the crossfade's other end.
            //
            // ⚠️ `<=`, NEVER `==`. Equality pulls in both directions, and the
            // regular label is the NARROWER of the pair — its own hugging then
            // drags the semibold label down to the regular measurement and
            // truncates every title with room to spare. Measured: "Activity"
            // laid out at 51.0 needing 54.3, on a bar with 45pt of slack.
            plainLabel.widthAnchor.constraint(lessThanOrEqualTo: boldLabel.widthAnchor)
        }

        // The badge never yields. Required in BOTH directions: compression
        // resistance so it cannot be squeezed into a wrong number, and hugging
        // so a stack with room to spare hands the slack to the title instead of
        // inflating the pill.
        badge.setContentCompressionResistancePriority(.required, for: .horizontal)
        badge.setContentHuggingPriority(.required, for: .horizontal)
        badge.isHidden = true
        isAccessibilityElement = true
        accessibilityLabel = title
        accessibilityTraits = .button

        // A real button with a real configuration, so UIKit owns the control
        // state machine: when a touch is a press, when it is cancelled, when a
        // drag outside un-highlights. Pressed feedback lives on the CONTENT,
        // never on the lens — the lens belongs to the selection, not the touch.
        //
        // `.plain()` carries no title of its own: the regular/semibold pair
        // above is what renders, because selection here is FRACTIONAL and a
        // configuration title can only be one weight at a time. The handler is
        // UIKit's designated place to express appearance per state, which is
        // what replaces the hand-rolled `isHighlighted` observer this had.
        configuration = .plain()
        configurationUpdateHandler = { [weak self] button in
            guard let self else { return }
            // The SELECTED segment does not dim: a press there lifts the lens,
            // which redraws this content — dimmed, the copy read washed out
            // (spike #182). Native dims only the other segments.
            let dimmed = button.isHighlighted && self.strength < 0.5 ? 0.55 : 1
            self.content.alpha = dimmed
            self.plainLabel.alpha = dimmed
            self.onAppearanceChange?()
        }

        // A MINIMUM, not an exact width: `fillEqually` on the row hands every
        // segment the same slot, and this only states how narrow that slot is
        // allowed to get.
        //
        // Its PRIORITY is what decides what happens when the host is too narrow
        // for that minimum, and the two hosts want opposite answers. A floating
        // bar spans the screen and can scroll, so the minimum is required and
        // the strip overflows. A title view cannot scroll out from between two
        // bar buttons without hiding a tab, so its minimum is breakable and the
        // titles truncate in place instead.
        pinnedWidthConstraint = widthAnchor.constraint(greaterThanOrEqualToConstant: 0)
        pinnedWidthConstraint.priority = widthPriority
        pinnedWidthConstraint.isActive = true
        updatePinnedWidth()

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(contentSizeCategoryChanged),
            name: UIContentSizeCategory.didChangeNotification,
            object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private(set) var strength: CGFloat = 0
    /// The pressed dimming changed — the bar's lens redraws its titles.
    var onAppearanceChange: (() -> Void)?

    /// `base` at `fraction` of its own alpha — a dynamic colour, so it keeps
    /// following the appearance (`secondaryLabel` is 60% in light, and
    /// replacing that alpha outright made the resting title opaque grey).
    private static func fadedColour(_ base: UIColor, to fraction: CGFloat) -> UIColor {
        UIColor { traits in
            let resolved = base.resolvedColor(with: traits)
            var alpha: CGFloat = 1
            resolved.getRed(nil, green: nil, blue: nil, alpha: &alpha)
            return resolved.withAlphaComponent(alpha * max(0, min(1, fraction)))
        }
    }

    /// 1 = fully selected, 0 = fully unselected, fractions mid-drag.
    /// ⚠️ **THE CROSSFADE IS IN THE TEXT COLOUR'S ALPHA, NOT THE VIEW'S.** In a
    /// toolbar's platter UIKit renders these labels as vibrant content and
    /// FLATTENS a partial view alpha to opaque: mid-drag both titles stood
    /// fully bold and black, and a tap switched them in one frame, while the
    /// same bar in a tab accessory faded. Filmed on the followers toolbar
    /// with a finger held midway. A colour's alpha survives the platter (and
    /// a container's group opacity does too, which is why the press dim on
    /// `content` still reads).
    func setSelectionStrength(_ strength: CGFloat) {
        self.strength = strength
        boldLabel.textColor = Self.fadedColour(.label, to: strength)
        plainLabel.textColor = Self.fadedColour(plainColour, to: 1 - strength)
        let selected = strength > 0.5
        if selected != accessibilityTraits.contains(.selected) {
            accessibilityTraits = selected ? [.button, .selected] : [.button]
        }
        guard symbol != nil else { return }
        // In the colours' alpha too: a platter flattens a view's.
        outlineGlyph.tintColor = Self.fadedColour(plainColour, to: 1 - strength)
        fillGlyph.tintColor = Self.fadedColour(.label, to: strength)
        titleClipWidth?.constant = strength * (Self.glyphTitleGap + boldTitleWidth(textStyle, maximumPointSize))
        updatePinnedWidth()
    }

    // MARK: The glyph (#2953)

    /// Between the glyph and its title: the header's row's.
    static let glyphTitleGap = UnderlineTabRow.iconTitleGap

    /// The glyph, then the semibold title in a clip as wide as the strength
    /// lets it out; the regular title never shows.
    private func arrangeGlyph() {
        plainLabel.isHidden = true
        for glyph in [outlineGlyph, fillGlyph] {
            glyph.contentMode = .center
            glyph.isUserInteractionEnabled = false
            glyph.translatesAutoresizingMaskIntoConstraints = false
            glyphBox.addSubview(glyph)
            NSLayoutConstraint.activate([
                glyph.centerXAnchor.constraint(equalTo: glyphBox.centerXAnchor),
                glyph.centerYAnchor.constraint(equalTo: glyphBox.centerYAnchor),
            ])
        }
        glyphBox.isUserInteractionEnabled = false
        glyphBox.translatesAutoresizingMaskIntoConstraints = false
        glyphBoxSize = [glyphBox.widthAnchor.constraint(equalToConstant: 0), glyphBox.heightAnchor.constraint(equalToConstant: 0)]
        NSLayoutConstraint.activate(glyphBoxSize)
        titleClip.clipsToBounds = true
        titleClip.isUserInteractionEnabled = false
        titleClip.translatesAutoresizingMaskIntoConstraints = false
        boldLabel.translatesAutoresizingMaskIntoConstraints = false
        boldLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleClip.addSubview(boldLabel)
        let clipWidth = titleClip.widthAnchor.constraint(equalToConstant: 0)
        titleClipWidth = clipWidth
        NSLayoutConstraint.activate([
            clipWidth,
            titleClip.heightAnchor.constraint(equalTo: boldLabel.heightAnchor),
            boldLabel.leadingAnchor.constraint(equalTo: titleClip.leadingAnchor, constant: Self.glyphTitleGap),
            boldLabel.centerYAnchor.constraint(equalTo: titleClip.centerYAnchor),
        ])
        content.addArrangedSubview(glyphBox)
        content.addArrangedSubview(titleClip)
        content.spacing = 0
        content.setCustomSpacing(badgeSpacing, after: titleClip)
        refreshGlyphs()
    }

    /// The glyph's faces at the titles' size now, and the box they sit in.
    private func refreshGlyphs() {
        guard symbol != nil else { return }
        animatedGlyph?.stop()
        showStillGlyphs()
        let size = glyphSize(textStyle, maximumPointSize)
        glyphBoxSize.first?.constant = size.width
        glyphBoxSize.last?.constant = size.height
        setSelectionStrength(strength)
    }

    private func showStillGlyphs() {
        let configuration = Self.glyphConfiguration(textStyle, maximumPointSize)
        outlineGlyph.image = SelectorTab(title: title, symbol: symbol).image(selected: false, configuration)
        fillGlyph.image = SelectorTab(title: title, symbol: symbol).image(selected: true, configuration)
    }

    /// Plays the glyph's own animation (#3179), both faces alike. ⚠️ THE
    /// BAR'S LENS HOLDS A COPY OF THE TITLES: it is drawn again at every
    /// image, laid out first, so the two never show different icons.
    func playIcon() {
        if animatedGlyph == nil, let animation = AnimatedIcon.Symbol(tab: symbol) {
            animatedGlyph = AnimatedGlyphIcon(animation, on: fillGlyph, outline: outlineGlyph, configuration: { [weak self] in
                self.map { Self.glyphConfiguration($0.textStyle, $0.maximumPointSize) } ?? .unspecified
            }, rest: { [weak self] in self?.showStillGlyphs() })
            animatedGlyph?.onImage = { [weak self] in
                self?.glyphBox.layoutIfNeeded()
                self?.onAppearanceChange?()
            }
        }
        animatedGlyph?.tapped()
    }

    private static func glyphConfiguration(_ textStyle: UIFont.TextStyle, _ maximumPointSize: CGFloat) -> UIImage.SymbolConfiguration {
        let font = UIFont.preferredFont(forTextStyle: textStyle, weight: .regular, maximumPointSize: maximumPointSize)
        return UIImage.SymbolConfiguration(font: font, scale: .large)
    }

    /// The glyph's and the semibold title's measures, by ramp and text size:
    /// a folding segment re-pins its width on every frame of a swipe, and
    /// must not draw a glyph or measure a string to do it.
    private var measures: [String: (glyph: CGSize, title: CGFloat)] = [:]

    private func measured(_ textStyle: UIFont.TextStyle, _ maximumPointSize: CGFloat) -> (glyph: CGSize, title: CGFloat) {
        let key = "\(textStyle.rawValue)|\(maximumPointSize)"
        if let known = measures[key] { return known }
        let bold = UIFont.preferredFont(forTextStyle: textStyle, weight: selectedWeight, maximumPointSize: maximumPointSize)
        let title = ceil((self.title as NSString).size(withAttributes: [.font: bold]).width)
        var glyph = CGSize.zero
        if let symbol {
            let configuration = Self.glyphConfiguration(textStyle, maximumPointSize)
            let faces = [false, true].compactMap { SelectorTab(title: "", symbol: symbol).image(selected: $0, configuration)?.size }
            glyph = CGSize(width: ceil(faces.map(\.width).max() ?? 0), height: ceil(faces.map(\.height).max() ?? 0))
        }
        measures[key] = (glyph, title)
        return (glyph, title)
    }

    private func glyphSize(_ textStyle: UIFont.TextStyle, _ maximumPointSize: CGFloat) -> CGSize {
        measured(textStyle, maximumPointSize).glyph
    }

    private func boldTitleWidth(_ textStyle: UIFont.TextStyle, _ maximumPointSize: CGFloat) -> CGFloat {
        measured(textStyle, maximumPointSize).title
    }

    /// The width this segment asks for with its title folded in and out —
    /// what a glyph row's fit is judged on (`PagedTabBar`), whatever the
    /// selection is now.
    func foldWidths(textStyle: UIFont.TextStyle, maximumPointSize: CGFloat) -> (folded: CGFloat, unfolded: CGFloat) {
        (width(textStyle: textStyle, maximumPointSize: maximumPointSize, strength: 0),
         width(textStyle: textStyle, maximumPointSize: maximumPointSize, strength: 1))
    }

    /// Whether this segment folds its title (it has a glyph).
    var folds: Bool { symbol != nil }

    func setBadgeTint(_ color: UIColor) {
        badge.setTint(color)
    }

    func setBadge(_ style: PagedTabBar.BadgeStyle) {
        badge.apply(style)
        badge.isHidden = !style.isVisible
        // The badge is a sibling in the stack, so its own hidden state is what
        // the accessibility label has to carry — VoiceOver reads the segment as
        // one element, and a badge nobody announces is a badge nobody gets. A
        // dot has no number to read out, so it is announced as what it means
        // rather than as what it looks like.
        accessibilityValue = switch style {
        case .count(let value): value > 0 ? "\(value) new" : nil
        case .dot(let visible): visible ? "unread" : nil
        }
        updatePinnedWidth()
    }

    @objc private func contentSizeCategoryChanged() {
        measures = [:]
        refreshGlyphs()
        updatePinnedWidth()
    }

    /// Width = the semibold title plus the badge (when shown) plus breathing
    /// room, so the lens has somewhere to sit and the row never reflows.
    ///
    /// ⚠️ The badge is measured from its own text metrics, NOT through
    /// `systemLayoutSizeFitting`. That call resolves the badge's constraints at
    /// `.fittingSizeLevel` and came back ~10pt short of the pill it actually
    /// draws — invisible while `fillEqually` sized every segment to the widest
    /// one, and the whole bug under `.fill`, where the segment gets exactly the
    /// width stated here: "All 11" was pinned to 41pt, needed 51, and the title
    /// compressed to a bare "…" beside an intact badge.
    private func updatePinnedWidth() {
        // Not before init has built the constraint (a glyph's first faces).
        guard pinnedWidthConstraint != nil else { return }
        pinnedWidth = width(textStyle: textStyle, maximumPointSize: maximumPointSize)
        pinnedWidthConstraint.constant = pinnedWidth + slackShare
    }

    /// Re-fonts both titles — the bar's `titleSize` (#2337) — and re-pins
    /// the width to the new one.
    func setTitleFont(textStyle: UIFont.TextStyle, maximumPointSize: CGFloat) {
        guard textStyle != self.textStyle || maximumPointSize != self.maximumPointSize else { return }
        self.textStyle = textStyle
        self.maximumPointSize = maximumPointSize
        for (label, weight) in [(plainLabel, UIFont.Weight.regular), (boldLabel, selectedWeight)] {
            label.font = .preferredFont(forTextStyle: textStyle, weight: weight, maximumPointSize: maximumPointSize)
        }
        refreshGlyphs()
        updatePinnedWidth()
    }

    /// The width this segment asks for with its title in the given ramp —
    /// `updatePinnedWidth`'s arithmetic, without pinning anything, so the bar
    /// can measure a size it is not wearing (`PagedTabBar.preferredWidth(at:)`).
    /// A glyph's segment asks for its glyph and as much of its title as
    /// `strength` (the selection's now, by default) lets out.
    func width(textStyle: UIFont.TextStyle, maximumPointSize: CGFloat, strength: CGFloat? = nil) -> CGFloat {
        let title = boldTitleWidth(textStyle, maximumPointSize)
        var width = title + titlePadding
        if symbol != nil {
            let share = strength ?? self.strength
            width = glyphSize(textStyle, maximumPointSize).width + share * (Self.glyphTitleGap + title) + titlePadding
        }
        if !badge.isHidden {
            width += badge.measuredWidth + badgeSpacing
        }
        // ⚠️ FLOOR at the capsule's height, which is what makes a short title's
        // selection a DISK rather than a squashed oval. The lens is the segment
        // inset by the same clearance on every side of the visible capsule, so
        // a segment narrower than the capsule is tall cannot draw a round pill
        // at any radius — its own corner rounding (height / 2) exceeds half its
        // width and the shape degenerates. Below the floor the title simply
        // sits in more air.
        return max(diskFloor, width)
    }
}

// MARK: - Badge

/// The pending count beside a segment title: a filled capsule in notification
/// red, the same colour the bottom tab bar badges the app with.
///
/// It does NOT follow its segment's selection — see `applyFill` for why the
/// count stopped being chrome that dims with its title, and for why it matches
/// the bar below rather than the rows it summarises.
///
/// **Its height is given to it, not derived from its text.** The host states one
/// number (`Style.badgeHeight`) and the pill is exactly that tall in both
/// styles, so the clearance above and below it inside the selection lens is
/// equal by construction and stays equal when the font changes. The text only
/// ever decides how WIDE it is.
final class PagedTabBarBadge: UIView {
    private let label = UILabel()

    /// The pill's stated height; also its minimum width, so a single digit
    /// draws a circle rather than a squat lozenge.
    private let height: CGFloat

    init(maximumPointSize: CGFloat, height: CGFloat) {
        self.height = height
        super.init(frame: .zero)
        label.font = .preferredFont(forTextStyle: .caption2, weight: .semibold, maximumPointSize: maximumPointSize)
        label.adjustsFontForContentSizeCategory = true
        // ⚠️ **White in both appearances, and stated outright.**
        //
        // This was a dynamic colour — the inverse of `.label`, dark-on-light and
        // light-on-dark — which is the right rule for a fill that FLIPS with the
        // appearance, as `.label` does. The fill is notification red now, and it
        // does not flip: it is red in both, so an inverting text colour put
        // near-black on saturated red every dark-mode night and called it
        // contrast. White is also what the system's own badges use, which is the
        // pairing this is matching.
        //
        // Static rather than semantic on purpose. `.systemBackground` does not
        // survive inside a `UIGlassEffect` content view — it resolved to white
        // in dark mode on a badge whose fill had also resolved to white, erasing
        // the count — and the lesson generalises: a colour the effect can
        // reinterpret is a colour that can disappear.
        label.textColor = .white
        label.textAlignment = .center
        // CENTRED, not pinned by insets. The pill's height is stated below and
        // its width is stated by `countWidth`, so the label's job is only to sit
        // in the middle of both — where pinning it by insets would make the text
        // box the thing that sizes the pill, which is exactly the asymmetry this
        // arrangement removes.
        label.constrain(in: self) { parent in
            label.centerXAnchor.constraint(equalTo: parent.centerXAnchor)
            label.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }
        backgroundColor = .secondaryLabel
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false

        // One pair of constraints, re-pointed per style: a count states the
        // stated height and a text-derived width, a dot states its diameter on
        // both axes. Keeping it to one pair means the two can never both be
        // live and fight.
        pillWidth = widthAnchor.constraint(equalToConstant: Self.dotDiameter)
        pillHeight = heightAnchor.constraint(equalToConstant: Self.dotDiameter)
        pillWidth.isActive = true
        pillHeight.isActive = true
    }

    /// A dot small enough to read as punctuation beside the title rather than
    /// as a second element competing with it — the point of choosing presence
    /// over a number is that it should barely interrupt the word.
    private static let dotDiameter: CGFloat = 8

    /// Clearance between the count and the pill's end caps, per side. Only ever
    /// widens the pill — a one-digit count is already round at the stated
    /// height, so this decides how a two- or three-digit one grows.
    private static let labelInset: CGFloat = 5

    /// The width this badge draws at, derived from its own text the instant the
    /// text is set — where `systemLayoutSizeFitting` answers from constraints
    /// that have not been resolved yet and under-reports by the label's whole
    /// width. The segment that hosts it pins itself from this, so it has to be
    /// right on the same turn of the run loop, not after a layout pass.
    ///
    /// Never narrower than the pill is tall: at that floor it is a circle, which
    /// is what a single digit should look like beside a title.
    var measuredWidth: CGFloat {
        switch style {
        case .count:
            let text = label.text ?? ""
            let width = (text as NSString).size(withAttributes: [.font: label.font as Any]).width
            return max(height, ceil(width) + Self.labelInset * 2)
        case .dot:
            return Self.dotDiameter
        }
    }

    /// The pill's own size, re-pointed between the stated count geometry and
    /// the dot's diameter by `apply`.
    private var pillWidth: NSLayoutConstraint!
    private var pillHeight: NSLayoutConstraint!

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
    }

    /// The style currently rendered, because the FILL depends on it and the
    /// fill is also re-derived on every selection change.
    private var style: PagedTabBar.BadgeStyle = .count(0)

    /// The fill, which the host may state. Notification red by default, because
    /// that is what the two hosts this was written for are saying: something is
    /// waiting for you. A host counting things that are merely THERE — the
    /// photographs in an album — wants a different colour, and says so.
    private var tint: UIColor = Palette.counter

    func setTint(_ color: UIColor) {
        tint = color
        applyFill()
    }

    func apply(_ style: PagedTabBar.BadgeStyle) {
        self.style = style
        defer { applyFill() }
        switch style {
        case .count(let count):
            // Past 99 the pill would out-measure its own segment title.
            label.text = count > 99 ? "99+" : String(count)
            label.isHidden = false
            // Height first, then width — `measuredWidth` reads the height as its
            // floor, so a stale height would round a one-digit pill to the wrong
            // size for one layout pass.
            pillHeight.constant = height
            pillWidth.constant = measuredWidth
        case .dot:
            // ⚠️ The label is hidden AND the size is stated. A hidden view
            // still participates in Auto Layout outside a stack view, so a
            // pill sized by its label would keep sizing to a number nobody can
            // see — a "dot" as wide as the count it replaced.
            label.isHidden = true
            pillWidth.constant = Self.dotDiameter
            pillHeight.constant = Self.dotDiameter
        }
        invalidateIntrinsicContentSize()
    }

    /// The badge's fill: notification red, whichever mark it is.
    ///
    /// **Red is what this app already calls "a number of things waiting".** The
    /// bottom tab bar's badges are the system's own red. A tab capsule sitting a
    /// finger's width above that bar, saying the same kind of thing in a
    /// different colour, made the viewer resolve two palettes to learn one
    /// fact.
    ///
    /// ⚠️ **This was the accent for one revision, on the argument that the same
    /// number appears on the avatar of every row it counts and those badges are
    /// the accent.** That argument is real and it lost: matching DOWN to the
    /// bar the tabs live on beats matching ACROSS to the rows they summarise,
    /// because the bar is the thing a viewer sees in the same glance. The cost
    /// is stated rather than hidden — a count is red on the tab and blue on the
    /// row it counts, and the rows' `UnreadCountPill` (Chat, under a row's
    /// time or a request's actions since #2049 and #2088) is where that would
    /// be reconciled if it ever should be.
    ///
    /// ⚠️ **A count used to be chrome** — it followed its segment's selection,
    /// brightening from `secondaryLabel` to `label` alongside the title it
    /// belonged to, so a row of counts read as one control. It is not chrome any
    /// more, and what goes with it is deliberate: an unselected tab no longer
    /// dims its count, because a count on the tab you are NOT looking at is
    /// exactly the one worth noticing. That is the argument the dot has always
    /// made for itself, and both marks now make it together.
    ///
    /// ⚠️ A semantic colour inside a `UIGlassEffect` content view — the
    /// arrangement that once resolved `.systemBackground` to the wrong end of
    /// the spectrum in dark mode (see the type comment) — so it was checked in
    /// both appearances rather than reasoned about.
    /// Both styles wear the same fill — a dot is a count with the number taken
    /// away, not a quieter thing — so there is one statement rather than a
    /// switch whose arms had become identical.
    private func applyFill() {
        backgroundColor = tint
    }
}

private extension UIFont {
    /// Scales with Dynamic Type but stops growing past `maximumPointSize`.
    ///
    /// The capsule is fixed chrome holding up to four segments side by side —
    /// at accessibility sizes unbounded scaling makes the titles collide and
    /// clip off the edge. Capping is what the system itself does for tab bar
    /// item titles: the row stays legible and stays a row.
    static func preferredFont(
        forTextStyle style: TextStyle,
        weight: Weight,
        maximumPointSize: CGFloat
    ) -> UIFont {
        let metrics = UIFontMetrics(forTextStyle: style)
        // The DEFAULT-size baseline: `preferredFont(forTextStyle:)` is already
        // scaled, and the metrics would scale it a second time (#482).
        let base = UIFont.systemFont(ofSize: UIFont.defaultPointSize(for: style), weight: weight)
        return metrics.scaledFont(for: base, maximumPointSize: maximumPointSize)
    }
}
