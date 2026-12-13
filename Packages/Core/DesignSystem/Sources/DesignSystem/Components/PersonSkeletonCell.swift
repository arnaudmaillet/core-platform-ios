import UIKit

/// One loading row: an identity disc, a name bone and a shorter handle bone —
/// `PersonListCell`'s silhouette with the text taken out.
///
/// A *cell*, not an overlay view. A person list's loading state is rarely
/// all-or-nothing — in the compose picker recents are free and land
/// immediately while the social-graph fan-out is still running — so the
/// shimmer has to begin exactly where the loaded rows stop. Hanging a skeleton
/// view over the list meant computing that boundary by hand — and getting it
/// wrong, because a diffable apply's content
/// size isn't final when the apply returns, so the bones landed *on top of* the
/// rows they were supposed to follow. As collection view items they are placed
/// by the layout, which already knows where the last row ended.
///
/// The one person-row cell (#1769): a relationship list's rows carry their
/// action pill through `configure(at:trailing:)`. Made by its list's kind
/// (`PersonListKind.skeletonRegistration`, #2902), at the kind's density.
public final class PersonSkeletonCell: UICollectionViewListCell {
    private enum Metrics {
        /// The standard density's slot (`PersonRowDensity`): 56 since #2420,
        /// so a loading row stands on the loaded row's 72 pt pitch.
        static let avatarSize: CGFloat = PersonRowDensity.standard.slot
        static let nameHeight: CGFloat = 13
        static let handleHeight: CGFloat = 11
        /// What one row occupies, used to work out how many it takes to reach
        /// the bottom of the screen.
        static let rowHeight: CGFloat = avatarSize + Spacing.sm * 2
    }

    #if DEBUG
    /// The face's side and a row's pitch (#2420). Tests.
    public static var debugAvatarSize: CGFloat { Metrics.avatarSize }
    public static var debugRowHeight: CGFloat { Metrics.rowHeight }
    /// This row's face, as its density set it (#2853). Tests.
    public var debugAvatarSide: CGFloat { avatarSide.constant }
    #endif

    /// How many rows of this height it takes to fill `height`, rounded up so
    /// the last one runs past the bottom edge instead of leaving a gap.
    public static func rowsToFill(_ height: CGFloat) -> Int {
        guard height > 0 else { return 0 }
        return max(1, Int((height / Metrics.rowHeight).rounded(.up)))
    }

    /// The avatar's own skeleton (#1750, #1774), not a generic bone.
    private let avatar = AvatarSkeletonView()
    private let name = SkeletonBoneView(rounding: .capsule)
    private let handle = SkeletonBoneView(rounding: .capsule)
    private let pill = SkeletonBoneView(rounding: .capsule)
    private let dismiss = SkeletonBoneView(rounding: .capsule)
    private var nameWidth: NSLayoutConstraint!
    private var handleWidth: NSLayoutConstraint!
    private lazy var pillWidth = pill.widthAnchor.constraint(equalToConstant: 0)
    private lazy var dismissSide = dismiss.widthAnchor.constraint(equalToConstant: 0)
    /// The face's side: the density's slot (#2853). The row is the face and
    /// 8 pt above and below, the loaded person row's height in both
    /// densities (72 standard, 56 compact, with or without its second line),
    /// so nothing jumps when it lands.
    private lazy var avatarSide = avatar.widthAnchor.constraint(equalToConstant: Metrics.avatarSize)

    public override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false

        let textColumn = UIStackView(arrangedSubviews: [name, handle])
        textColumn.axis = .vertical
        textColumn.spacing = 6
        textColumn.alignment = .leading

        pill.isHidden = true
        dismiss.isHidden = true
        let row = UIStackView(arrangedSubviews: [avatar, textColumn, pill, dismiss])
        row.alignment = .center
        row.spacing = Spacing.md
        row.pin(to: contentView, insets: NSDirectionalEdgeInsets(
            top: Spacing.sm, leading: Spacing.lg, bottom: Spacing.sm, trailing: Spacing.lg
        ))

        nameWidth = name.widthAnchor.constraint(
            equalTo: textColumn.widthAnchor, multiplier: SkeletonLineWidths.fraction(SkeletonLineWidths.title, at: 0)
        )
        handleWidth = handle.widthAnchor.constraint(
            equalTo: textColumn.widthAnchor, multiplier: SkeletonLineWidths.fraction(SkeletonLineWidths.detail, at: 0)
        )
        NSLayoutConstraint.activate([
            avatarSide,
            avatar.heightAnchor.constraint(equalTo: avatar.widthAnchor),
            name.heightAnchor.constraint(equalToConstant: Metrics.nameHeight),
            handle.heightAnchor.constraint(equalToConstant: Metrics.handleHeight),
            nameWidth,
            handleWidth,
            pillWidth,
            pill.heightAnchor.constraint(equalToConstant: PersonListSkeletonView.pillHeight),
            dismissSide,
            dismiss.heightAnchor.constraint(equalTo: dismiss.widthAnchor),
        ])
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The kind of list the row stands in: its skeleton density, the loaded
    /// rows' (#2853). Set by the kind's registration, never by a host.
    public internal(set) var kind = PersonListKind.people

    /// `index` continues the width cycle across the whole run of rows, so the
    /// pattern doesn't restart when the skeleton shrinks as content lands.
    /// `trailing` is the real row's trailing furniture — an action pill and a
    /// ✕ (`PersonListSkeletonView.Trailing`); a time bone is not a cell's.
    public func configure(at index: Int, trailing: PersonListSkeletonView.Trailing = .none) {
        avatarSide.constant = kind.skeletonDensity.slot
        if case .action(let width, let side) = trailing {
            pill.isHidden = false
            pillWidth.constant = width
            dismiss.isHidden = side == nil
            dismissSide.constant = side ?? 0
        } else {
            pill.isHidden = true
            dismiss.isHidden = true
        }
        // Multipliers are immutable, so varying a width means replacing its
        // constraint rather than assigning to it.
        NSLayoutConstraint.deactivate([nameWidth, handleWidth])
        guard let textColumn = name.superview else { return }
        nameWidth = name.widthAnchor.constraint(
            equalTo: textColumn.widthAnchor,
            // The shared width rule (#1774).
            multiplier: SkeletonLineWidths.fraction(SkeletonLineWidths.title, at: index)
        )
        handleWidth = handle.widthAnchor.constraint(
            equalTo: textColumn.widthAnchor,
            multiplier: SkeletonLineWidths.fraction(SkeletonLineWidths.detail, at: index)
        )
        NSLayoutConstraint.activate([nameWidth, handleWidth])
    }

    #if DEBUG
    /// The bones' widths as laid out now, the hidden ones left out.
    public var debugBoneWidths: [CGFloat] {
        [avatar, name, handle, pill, dismiss].filter { !$0.isHidden }.map(\.bounds.width)
    }
    #endif
}
