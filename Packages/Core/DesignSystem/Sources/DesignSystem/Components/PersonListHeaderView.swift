import UIKit

/// The section header of a list of people, queries or hashtags
/// (`PersonListKind`, #2902): the app's pinned title pill, and an optional
/// action on its trailing edge — "Recent" and the "Clear all" that empties it.
///
/// Composes `SectionHeaderPillButton` rather than extending it: the pill
/// keeps owning how a header looks (the app's one section title,
/// `SectionTitleView`) and how it morphs when it pins; this owns what sits
/// beside it. A pinned capsule cannot carry a trailing accessory the way a
/// flow title can (`SectionTitleView.trailingAccessory`), so the action
/// stays a sibling of the pill, on the same surface inset from the far edge.
/// With no action it is `SectionHeaderCapsuleView` to the point.
///
/// ⚠️ **The action scrolls with the list; only the title pins** (the owner,
/// 2026-12-12, #2853: "Clear all" is not sticky, it stays in the scroll
/// view). A plain list pins the WHOLE header, so the action is translated back
/// by however far the pin has carried the header past its natural place.
public final class PersonListHeaderView: UICollectionReusableView {
    private let pill = SectionHeaderPillButton()
    private let actionButton = UIButton(type: .system)
    private var actionTrailing: NSLayoutConstraint?
    /// Fires when the trailing action is tapped: the configured header's.
    private var onAction: (() -> Void)?
    /// The section this header names, for its natural (unpinned) place.
    private var section: Int?
    private var scrollObservation: NSKeyValueObservation?

    public override init(frame: CGRect) {
        super.init(frame: frame)
        pill.pinAsHeader(in: self)

        var configuration = UIButton.Configuration.plain()
        configuration.contentInsets = .zero
        actionButton.configuration = configuration
        actionButton.isHidden = true
        actionButton.addAction(
            UIAction { [weak self] _ in self?.onAction?() }, for: .primaryActionTriggered
        )
        // Centred on the PILL, not on this view: the pill floats from the
        // header's top, and the header's bottom carries the title-to-rows
        // gap — centring on the container would leave the action riding low.
        let trailing = trailingAnchor.constraint(
            equalTo: actionButton.trailingAnchor, constant: SectionTitleView.Metrics.surfaceInset
        )
        actionTrailing = trailing
        actionButton.constrain(in: self) { _ in
            trailing
            actionButton.centerYAnchor.constraint(equalTo: pill.centerYAnchor)
            actionButton.leadingAnchor.constraint(
                greaterThanOrEqualTo: pill.trailingAnchor, constant: Spacing.sm
            )
        }
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func prepareForReuse() {
        super.prepareForReuse()
        onAction = nil
        pill.onTap = nil
        actionButton.transform = .identity
        // A recycled header starts as a title: its shape is re-read only when
        // the list's offset moves (`SectionHeaderCapsuleView`, #2170).
        if pill.presentation != .inline { pill.setPresentation(.inline, animated: false) }
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        scrollObservation = nil
        guard window != nil, let list = enclosingList() else { return }
        scrollObservation = list.observe(\.contentOffset, options: [.initial, .new]) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.followTheList() }
        }
    }

    private func enclosingList() -> UICollectionView? {
        var view = superview
        while let candidate = view {
            if let list = candidate as? UICollectionView { return list }
            view = candidate.superview
        }
        return nil
    }

    /// Back by the pin's carry: the header's top now minus where it stands
    /// unpinned, the first row's top less the header's height.
    private func followTheList() {
        guard !actionButton.isHidden, let list = enclosingList(), let section,
              section < list.numberOfSections, list.numberOfItems(inSection: section) > 0,
              let firstRow = list.layoutAttributesForItem(at: IndexPath(item: 0, section: section))
        else {
            actionButton.transform = .identity
            return
        }
        let naturalTop = firstRow.frame.minY - bounds.height
        let carry = max(0, frame.minY - naturalTop)
        actionButton.transform = carry > 0 ? CGAffineTransform(translationX: 0, y: -carry) : .identity
    }

    public override func layoutSubviews() {
        pill.alignToSurface()
        let trailing = SectionTitleView.surfaceInsets(of: self).trailing
        if actionTrailing?.constant != trailing { actionTrailing?.constant = trailing }
        super.layoutSubviews()
    }

    public override func apply(_ layoutAttributes: UICollectionViewLayoutAttributes) {
        super.apply(layoutAttributes)
        section = layoutAttributes.indexPath.section
        followTheList()
    }

    /// The section's title and its trailing action; nil draws no title. A
    /// header without an action is just a title.
    public func configure(_ header: PersonListHeader?) {
        pill.setPillTitle(header?.title)
        pill.onTap = header?.onTitleTap
        onAction = header?.action?.handler
        actionButton.isHidden = header?.action == nil
        guard let action = header?.action else { return }
        var attributes = AttributeContainer()
        attributes.font = .appFont(forTextStyle: .subheadline)
        actionButton.configuration?.attributedTitle = AttributedString(action.title, attributes: attributes)
    }

    #if DEBUG
    /// The pinned title and the action that scrolls away. Tests.
    public var debugPill: SectionHeaderPillButton { pill }
    public var debugActionButton: UIButton { actionButton }
    #endif
}
