import UIKit

/// The card the reaction rail grows into (#3078): the rail's own platter —
/// its fill, its shadow — holding the emote keyboard's panel
/// (`EmotePickerView`, embedded), whose first row is the rail's emotes.
///
/// The panel keeps its final size and the card's edges reveal it as it grows
/// (`pose`), a function of the share alone, both ways. No emote is animated on
/// its own: the first row is already drawn, the rows under it are uncovered.
@MainActor
final class ReactionPanelCard: UIView {
    let picker: EmotePickerView
    private let platter = UIView()
    private var cornerRadius: CGFloat = 0
    /// The library is folding by itself, no finger on it: the bar goes first.
    var isFolding = false
    /// The grid as it was scrolled when the card began to fold, over the grid
    /// put back at its top.
    private var scrolledGrid: (still: UIView, offset: CGPoint)?

    init(picker: EmotePickerView) {
        self.picker = picker
        super.init(frame: .zero)
        accessibilityIdentifier = "reaction-panel"
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = ReactionRailView.shadowOpacity
        layer.shadowRadius = ReactionRailView.shadowRadius
        layer.shadowOffset = ReactionRailView.shadowOffset
        platter.backgroundColor = ReactionRailView.platterFill
        platter.layer.cornerCurve = .circular
        platter.clipsToBounds = true
        addSubview(platter)
        platter.addSubview(picker)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        platter.frame = bounds
        platter.layer.cornerRadius = cornerRadius
        layer.shadowPath = ReactionRailShape.rounded(bounds, radius: cornerRadius)
    }

    /// The card, `share` of the way through `growth`, moved `slid` points
    /// down.
    func pose(_ growth: ReactionPanelGrowth, share: CGFloat, slid: CGFloat = 0) {
        let card = growth.card(share)
        let top = growth.panelTop(share) - card.minY
        cornerRadius = growth.cornerRadius(share)
        frame = card.offsetBy(dx: 0, dy: slid)
        picker.frame = CGRect(x: 0, y: top, width: growth.panel.width, height: growth.panel.height)
        picker.setTitleAlpha(growth.titleAlpha(share))
        picker.rideBar(by: card.height - (top + growth.panel.height))
        picker.showBar(ReactionPanelGrowth.showsBar(share, shown: picker.showsBar, folding: isFolding))
        picker.sectionBarGlass.isHidden = share < ReactionPanelGrowth.barGone
        fadeScrolledGrid(share)
        setNeedsLayout()
        layoutIfNeeded()
    }

    // MARK: - Folding from a scrolled grid

    /// The card starts to fold: a scrolled grid goes back to its top, whose
    /// first row is the rail's, under a still of what the viewer saw, which
    /// fades as the card folds.
    func beginFold(rowScroll: CGFloat) {
        guard scrolledGrid == nil else { return }
        let grid = picker.collectionView
        picker.stopScrolling()
        guard !picker.isScrolled(to: .top) else { return }
        let offset = grid.contentOffset
        let still = grid.snapshotView(afterScreenUpdates: false) ?? UIView()
        still.frame = grid.frame
        still.isUserInteractionEnabled = false
        picker.insertSubview(still, aboveSubview: grid)
        scrolledGrid = (still, offset)
        picker.scrollToTop()
        picker.setLeadingRowOffset(rowScroll)
        grid.alpha = 0
    }

    private func fadeScrolledGrid(_ share: CGFloat) {
        guard let scrolledGrid else { return }
        guard share < 1 else { return endFold(restoring: true) }
        let shown = ReactionPresence.ramp(2 * share - 1)
        scrolledGrid.still.alpha = shown
        picker.collectionView.alpha = 1 - shown
    }

    /// The fold is over: the grid where it was scrolled when the card grew
    /// back, at its top otherwise.
    func endFold(restoring: Bool) {
        guard let scrolledGrid else { return }
        self.scrolledGrid = nil
        scrolledGrid.still.removeFromSuperview()
        picker.collectionView.alpha = 1
        if restoring { picker.collectionView.setContentOffset(scrolledGrid.offset, animated: false) }
    }

    #if DEBUG
    /// Whether nothing of the panel shows outside the card. Tests.
    var debugKeepsThePanelIn: Bool {
        platter.clipsToBounds && picker.superview === platter && platter.frame == bounds
    }
    #endif
}
