import UIKit

/// A list of person-shaped rows before the list has anything to show: an
/// avatar disc, a line of text, a shorter second line, and optionally a
/// short bone at the trailing edge where a time or a count will sit.
///
/// ⚠️ **THIS REPLACES A SPINNER, NOT A BLANK (charter P8).** An activity
/// indicator centred in an empty screen says only that something is
/// happening; rows laid out where the rows will be say WHAT is coming, and
/// the content lands into them without the layout moving. The row height is
/// the person row's own (`PersonListCell`: avatar + `Spacing.sm` above and
/// below), so a skeleton row and the real row it becomes are the same
/// height to the point.
///
/// Enough rows are built to cover the view's height and no more, rebuilt
/// when that height changes. One for every people list (#1769): the
/// messages inbox wears it with a preview line (`lines: .preview`) and a
/// time bone.
///
/// ⚠️ **ON THE LIST'S OWN GRID, NEVER FLOWN IN ROW BY ROW (#2880).** A host
/// lays it where its list's content starts — below the bars, from the
/// safe area its list is inset by — never from the view's edge. Pinned to
/// the edges in the notifications drawer, its rows ran under the large
/// title and the Mute toolbar, and the bars' edge treatment drew them
/// squeezed onto each other there (the owner's device, 2026-12-12; the
/// trace showed every row frame at its pitch the whole time). And the rows
/// are built and placed outside any animation, so a rebuild in an animated
/// pass never flies them in from a zero frame: only the skeleton as a whole
/// fades (`ScreenLoadingHost`, #1770).
public final class PersonListSkeletonView: UIView {
    /// What stands at the row's trailing edge (#1774): the real row's own
    /// furniture, so the skeleton is the row's shape and not another's.
    public enum Trailing: Equatable, Sendable {
        /// Nothing.
        case none
        /// A short bone on the first line, for a time or a count.
        case timeBone
        /// An action pill (Follow, Accept), centred on the row, and — when
        /// `dismiss` is given — a ✕ disc of that diameter after it.
        case action(pillWidth: CGFloat, dismiss: CGFloat?)

        /// Follow and a quiet ✕ — a suggestion row (`SuggestionCell`).
        public static let followAndDismiss = Trailing.action(pillWidth: 78, dismiss: 22)
        /// Accept and a ✕ bubble — a message request (`MessageRequestCell`).
        public static let acceptAndDismiss = Trailing.action(pillWidth: 78, dismiss: 32)
    }

    /// The two lines' rhythm.
    public enum Lines: Equatable, Sendable {
        /// A name over a shorter handle — a person row.
        case person
        /// A title over a longer preview — a conversation row.
        case preview

        // The shared width rule (#1774).
        var first: [CGFloat] { SkeletonLineWidths.title }
        var second: [CGFloat] {
            switch self {
            case .person: SkeletonLineWidths.detail
            case .preview: SkeletonLineWidths.body
            }
        }
    }

    /// A section header over the rows (#1774): the real list's own heading —
    /// a band `height` tall with a title bone `titleHeight` tall in it,
    /// `titleInset` from the leading edge.
    public struct SectionHeader: Equatable, Sendable {
        public var height: CGFloat
        public var titleHeight: CGFloat
        public var titleInset: CGFloat
        /// The band is `SectionTitleView`'s bar at the text size
        /// (`barHeight(traits:)`) rather than `height`, so the rows under it
        /// start where the list's first row does at every size (#2880).
        var followsSectionTitle = false

        public init(height: CGFloat, titleHeight: CGFloat, titleInset: CGFloat = Spacing.lg) {
            self.height = height
            self.titleHeight = titleHeight
            self.titleInset = titleInset
        }

        /// The band's height at `traits`' text size.
        func bandHeight(traits: UITraitCollection) -> CGFloat {
            followsSectionTitle ? SectionTitleView.barHeight(traits: traits) : height
        }

        /// `SectionTitleView`'s heading (the notifications' sections): its
        /// bar's height and its title's inset.
        public static let sectionTitle: SectionHeader = {
            var header = SectionHeader(
                height: SectionTitleView.Metrics.height, titleHeight: 14,
                titleInset: SectionTitleView.Metrics.surfaceInset
            )
            header.followsSectionTitle = true
            return header
        }()
        /// The inbox's large inline title (`SectionHeaderPillButton`).
        public static let largeTitle = SectionHeader(height: 48, titleHeight: 20)
    }

    private let avatarSize: CGFloat
    private let trailing: Trailing
    private let lines: Lines
    private let header: SectionHeader?
    private let rowPadding: CGFloat
    private let faceLeading: CGFloat
    /// The action pill's height: an `AppButton` at `.row` size.
    static let pillHeight: CGFloat = 30
    private let rows = UIStackView()
    /// What the stack holds now: rebuilt only when one of the two changes.
    private var built: (rowCount: Int, bandHeight: CGFloat)?

    /// A list of people, queries or hashtags before it has anything to show:
    /// its kind's skeleton rows (`PersonListKind`, #2902), at the loaded
    /// rows' density.
    public convenience init(kind: PersonListKind, trailing: Trailing = .none) {
        self.init(avatarSize: kind.skeletonDensity.slot, trailing: trailing)
    }

    /// - Parameters:
    ///   - avatarSize: the disc the real row draws (56 for a person row, 40
    ///     for an activity row).
    ///   - showsTrailingBone: a short bone at the trailing edge of the first
    ///     line, for rows that carry a time or a count there.
    public convenience init(avatarSize: CGFloat = MonogramAvatarView.rowDiameter, showsTrailingBone: Bool = false) {
        self.init(avatarSize: avatarSize, trailing: showsTrailingBone ? .timeBone : .none)
    }

    /// - Parameters:
    ///   - avatarSize: the disc the real row draws.
    ///   - trailing: the real row's trailing furniture (#1774).
    ///   - lines: the two lines' rhythm (#1769).
    ///   - header: the list's section heading over the rows (#1774).
    ///   - rowPadding: the space above and below the avatar: the real
    ///     row's own, so a skeleton row is its pitch to the point (#2880).
    ///   - faceLeading: where the avatar starts: the real row's own, so the
    ///     content lands on the skeleton without a sideways move (a
    ///     notification's face stands past the unseen dot's column, #2891).
    public init(
        avatarSize: CGFloat = MonogramAvatarView.rowDiameter, trailing: Trailing, lines: Lines = .person,
        header: SectionHeader? = nil, rowPadding: CGFloat = Spacing.sm, faceLeading: CGFloat = Spacing.lg
    ) {
        self.avatarSize = avatarSize
        self.trailing = trailing
        self.lines = lines
        self.header = header
        self.rowPadding = rowPadding
        self.faceLeading = faceLeading
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        clipsToBounds = true
        backgroundColor = .clear

        rows.axis = .vertical
        addSubview(rows)
        rows.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            rows.topAnchor.constraint(equalTo: topAnchor),
            rows.leadingAnchor.constraint(equalTo: leadingAnchor),
            rows.trailingAnchor.constraint(equalTo: trailingAnchor)
        ])
        // The section title's bar grows with the text size: the band follows.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (self: Self, _) in
            self.setNeedsLayout()
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// A row's pitch: the avatar and the padding above and below it.
    var rowHeight: CGFloat { avatarSize + rowPadding * 2 }

    public override func layoutSubviews() {
        guard let needed = neededStack() else { return super.layoutSubviews() }
        // ⚠️ NOT INSIDE THIS PASS'S ANIMATION (#2880): a layout pass run in
        // an animation block (a drawer's slide, a title folding) would
        // animate every new row from its zero frame, the rows flying in one
        // by one from the top and piling up. Built and placed here, the rows
        // stand at their final frames from their first frame on screen.
        UIView.performWithoutAnimation {
            rebuildRows(needed)
            super.layoutSubviews()
            rows.layoutIfNeeded()
        }
    }

    /// The stack this height and text size need, or nil when it is built.
    private func neededStack() -> (rowCount: Int, bandHeight: CGFloat)? {
        let height = bounds.height
        guard height > 0 else { return nil }
        let band = header?.bandHeight(traits: traitCollection) ?? 0
        let count = max(1, Int(((height - band) / rowHeight).rounded(.up)))
        if let built, built.rowCount == count, built.bandHeight == band { return nil }
        return (count, band)
    }

    private func rebuildRows(_ needed: (rowCount: Int, bandHeight: CGFloat)) {
        built = needed
        rows.arrangedSubviews.forEach { $0.removeFromSuperview() }
        if let header { rows.addArrangedSubview(makeHeader(header, height: needed.bandHeight)) }
        (0..<needed.rowCount).forEach { rows.addArrangedSubview(makeRow(at: $0)) }
    }

    /// The section heading's band: a short title bone where the title stands.
    private func makeHeader(_ header: SectionHeader, height: CGFloat) -> UIView {
        let band = UIView()
        let title = SkeletonBoneView(rounding: .capsule)
        title.translatesAutoresizingMaskIntoConstraints = false
        band.addSubview(title)
        NSLayoutConstraint.activate([
            band.heightAnchor.constraint(equalToConstant: height),
            title.leadingAnchor.constraint(equalTo: band.leadingAnchor, constant: header.titleInset),
            title.centerYAnchor.constraint(equalTo: band.centerYAnchor),
            title.heightAnchor.constraint(equalToConstant: header.titleHeight),
            title.widthAnchor.constraint(equalTo: band.widthAnchor, multiplier: SkeletonLineWidths.fraction(SkeletonLineWidths.detail, at: 0)),
        ])
        return band
    }

    private func makeRow(at index: Int) -> UIView {
        // The avatar's own skeleton (#1750, #1774), not a generic bone.
        let avatar = AvatarSkeletonView()
        NSLayoutConstraint.activate([
            avatar.widthAnchor.constraint(equalToConstant: avatarSize),
            avatar.heightAnchor.constraint(equalToConstant: avatarSize)
        ])

        let line = SkeletonBoneView(rounding: .capsule)
        let slack = UIView()
        let timeBone = SkeletonBoneView(rounding: .capsule)
        let firstRow = UIStackView(arrangedSubviews: self.trailing == .timeBone ? [line, slack, timeBone] : [line, slack])
        firstRow.alignment = .center
        firstRow.spacing = Spacing.sm

        let second = SkeletonBoneView(rounding: .capsule)
        let textColumn = UIStackView(arrangedSubviews: [firstRow, second])
        textColumn.axis = .vertical
        textColumn.spacing = 6
        textColumn.alignment = .leading

        var arranged: [UIView] = [avatar, textColumn]
        var actionConstraints: [NSLayoutConstraint] = []
        if case .action(let pillWidth, let dismiss) = self.trailing {
            let pill = SkeletonBoneView(rounding: .capsule)
            arranged.append(pill)
            actionConstraints += [
                pill.widthAnchor.constraint(equalToConstant: pillWidth),
                pill.heightAnchor.constraint(equalToConstant: Self.pillHeight),
            ]
            if let dismiss {
                let disc = SkeletonBoneView(rounding: .capsule)
                arranged.append(disc)
                actionConstraints += [
                    disc.widthAnchor.constraint(equalToConstant: dismiss),
                    disc.heightAnchor.constraint(equalToConstant: dismiss),
                ]
            }
        }
        let row = UIStackView(arrangedSubviews: arranged)
        row.alignment = .center
        row.spacing = Spacing.md
        row.isLayoutMarginsRelativeArrangement = true
        row.directionalLayoutMargins = NSDirectionalEdgeInsets(
            top: rowPadding, leading: faceLeading, bottom: rowPadding, trailing: Spacing.lg
        )

        NSLayoutConstraint.activate([
            firstRow.widthAnchor.constraint(equalTo: textColumn.widthAnchor),
            line.heightAnchor.constraint(equalToConstant: 13),
            line.widthAnchor.constraint(
                equalTo: textColumn.widthAnchor,
                multiplier: lines.first[index % lines.first.count]
            ),
            second.heightAnchor.constraint(equalToConstant: 11),
            second.widthAnchor.constraint(
                equalTo: textColumn.widthAnchor,
                multiplier: lines.second[index % lines.second.count]
            ),
            timeBone.heightAnchor.constraint(equalToConstant: 11),
            timeBone.widthAnchor.constraint(equalToConstant: 34),
            row.heightAnchor.constraint(equalToConstant: rowHeight)
        ] + actionConstraints)
        return row
    }

    #if DEBUG
    /// The bones of the first row — what a test reads.
    var debugFirstRowBoneCount: Int {
        layoutIfNeeded()
        func bones(in view: UIView) -> Int {
            view.subviews.reduce(0) { $0 + ($1 is SkeletonBoneView && !$1.isHidden ? 1 : bones(in: $1)) }
        }
        return rows.arrangedSubviews.dropFirst(header == nil ? 0 : 1).first.map(bones(in:)) ?? 0
    }
    /// Whether the section heading's band leads the rows.
    var debugHasHeader: Bool { header != nil && rows.arrangedSubviews.first?.subviews.first is SkeletonBoneView }
    /// The heading's band (when there is one), then each row, in `space`: what
    /// a host's test lays over its list's header and rows (#2880).
    public func debugBandFrames(in space: UICoordinateSpace) -> [CGRect] {
        layoutIfNeeded()
        return rows.arrangedSubviews.map { $0.convert($0.bounds, to: space) }
    }
    /// Each row's avatar disc in `space`: what a host's test lays over its
    /// rows' faces (#2891).
    public func debugAvatarFrames(in space: UICoordinateSpace) -> [CGRect] {
        layoutIfNeeded()
        return rows.arrangedSubviews.compactMap { row in
            (row as? UIStackView)?.arrangedSubviews.first { $0 is AvatarSkeletonView }
                .map { $0.convert($0.bounds, to: space) }
        }
    }
    /// The stack's views that carry a frame animation: none, whatever the
    /// pass they were built in (#2880).
    var debugFrameAnimationCount: Int {
        func count(in view: UIView) -> Int {
            let keys = view.layer.animationKeys() ?? []
            let own = keys.contains { $0.hasPrefix("position") || $0.hasPrefix("bounds") } ? 1 : 0
            return view.subviews.reduce(own) { $0 + count(in: $1) }
        }
        return count(in: rows)
    }
    #endif
}
