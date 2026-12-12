import DesignSystem
import UIKit

/// A section header with an action on its trailing edge — "Recent" and the
/// "Clear all" that empties it.
///
/// Composes `SectionHeaderPillButton` rather than extending it: the pill
/// keeps owning how a header looks (the app's one section title,
/// `SectionTitleView`) and how it morphs when it pins; this owns what sits
/// beside it. A pinned capsule cannot carry a trailing accessory the way a
/// flow title can (`SectionTitleView.trailingAccessory`), so the action
/// stays a sibling of the pill, on the same surface inset from the far edge,
/// and wears the pill's glass capsule whenever the pill does
/// (`SectionHeaderActionButton`, owner on PR #2865).
final class ExploreSectionHeaderView: UICollectionReusableView {
    /// Fires when the trailing action is tapped. Re-assigned on every
    /// configure, since the view is reused across sections.
    var onAction: (() -> Void)?

    private let pill = SectionHeaderPillButton()
    private let actionButton = SectionHeaderActionButton()

    override init(frame: CGRect) {
        super.init(frame: frame)
        pill.pinAsHeader(in: self)
        actionButton.attach(beside: pill, in: self)
        actionButton.onTap = { [weak self] in self?.onAction?() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func prepareForReuse() {
        super.prepareForReuse()
        onAction = nil
    }

    override func layoutSubviews() {
        pill.alignToSurface()
        actionButton.alignToSurface()
        super.layoutSubviews()
    }

    /// `actionTitle` nil hides the trailing button, so a section without an
    /// action is just a header.
    func configure(title: String?, actionTitle: String? = nil) {
        pill.setPillTitle(title)
        actionButton.setActionTitle(actionTitle)
    }

    #if DEBUG
    var debugPill: SectionHeaderPillButton { pill }
    var debugActionButton: SectionHeaderActionButton { actionButton }
    #endif
}
