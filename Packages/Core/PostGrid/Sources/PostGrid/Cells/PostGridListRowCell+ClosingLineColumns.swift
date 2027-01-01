import DesignSystem
import UIKit

// The closing line's four equal columns (#3253, the owner 2027-01-01)
//
//     ☆ 426        ↗ 666        💬 215        ♥ 308K
//
// * **One column an action**, its glyph on the column's leading edge and its
//   count after it, from me outward: save, share, comments, then the like
//   under the thumb. The first glyph's ink stands on the text's margin, the
//   last column's widest count ends on the other one.
// * **The step between two glyphs is one**, and never depends on the counts:
//   every column is a slot as wide as the widest count the app writes
//   ("999K"), so the glyphs line up from one post to the next. No count at
//   zero: the glyph alone.
// * **Where four widest counts cannot stand 8 pt apart** (a large text, a
//   shelf's card), the counts of ☆ and ↗ leave, and the two columns left with
//   a count keep their room. Decided by the width and the text size, never by
//   the post, so a list stays regular.
//
// It replaces #2441's two groups, which set the actions without a count apart
// from the ones with one. Repost is drawn only once something publishes one
// (#801); it would be a fifth column.
extension PostGridListRowCell {
    /// The least air between a count and the next glyph.
    static let columnClearance: CGFloat = 8

    /// The line as it stands now.
    struct ClosingLineState {
        /// The widest slot at the text size now, once measured.
        var widestSlot: CGFloat?
        /// The cell's width the columns were last stood at.
        var width: CGFloat = 0
        /// Whether ☆ and ↗ write their counts: the line has room for four.
        var countsAll = true
        /// The post's comment count, nil while nobody has said.
        var comments: Int64?
        /// The server's share count, nil while it counts none.
        var shares: Int64?
    }

    /// How the columns stand on a line.
    struct ClosingColumns: Equatable {
        /// From each column's leading edge to the next one's.
        var steps: [CGFloat]
        /// A slot's width: the widest count's.
        var slot: CGFloat
        /// Whether ☆ and ↗ write their counts.
        var countsAll: Bool

        /// `count` columns on a line `width` wide, from box to box, each box
        /// `padding` wider than its ink in all.
        init(count: Int, width: CGFloat, slot: CGFloat, padding: CGFloat) {
            self.slot = slot
            let step = count > 1 ? (width - slot) / CGFloat(count - 1) : 0
            // From a glyph to the next one, with the widest count between.
            let least = slot - padding + PostGridListRowCell.columnClearance
            countsAll = step >= least
            steps = Array(repeating: step, count: max(count - 1, 0))
            guard !countsAll, count > 2 else { return }
            steps = Array(repeating: (width - slot - least) / CGFloat(count - 2), count: count - 2) + [least]
        }
    }

    /// The line's controls, in its order.
    private var closingActions: [AppIconButton] {
        [bookmarkAction, repostAction, shareAction, commentsAction, likesAction]
    }

    /// Names a slot's width constraint.
    private static let slotID = "PostGridListRowCell.slot"

    /// Fixes the slots, once, from `buildRowChrome`.
    func buildClosingLineColumns() {
        for button in closingActions {
            button.contentHorizontalAlignment = .leading
            button.refresh()
            button.setContentHuggingPriority(.defaultLow, for: .horizontal)
            // Just under a count's own 999: a count never clips.
            let slot = button.widthAnchor.constraint(equalToConstant: 0)
            slot.priority = UILayoutPriority(998)
            slot.identifier = Self.slotID
            slot.isActive = true
        }
        // Where the line has no room for them, the counts are still read out.
        bookmarkAction.spokenCount = { [weak self] _ in Self.drawnCount(self?.savesShown).map(String.init) }
        shareAction.spokenCount = { [weak self] _ in Self.drawnCount(self?.sharesShown).map(String.init) }
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (cell: PostGridListRowCell, _: UITraitCollection) in
            cell.closingLine.widestSlot = nil
            cell.layOutColumns()
        }
    }

    /// The width of a column's slot at the text size now: the widest count the
    /// app writes ("999K", `CountFormatter`) beside the widest glyph.
    public var countSlotWidth: CGFloat {
        if let known = closingLine.widestSlot { return known }
        let symbols = [ActionSymbol.save, PostActionSymbol.share, ActionSymbol.comments, ActionSymbol.like]
        let width = symbols.map { likesAction.fittingSize(for: .init(symbol: $0, count: 999_000)).width }.max() ?? 0
        closingLine.widestSlot = width
        return width
    }

    /// Stands the columns on the line as wide as it is now. Asked again when
    /// what is on the line, its width or the text size changes.
    func layOutColumns() {
        guard let metaRow, let metaLeading, let metaTrailing, bounds.width > 0 else { return }
        closingLine.width = bounds.width
        let shown = closingActions.filter { !$0.isHidden }
        let slot = countSlotWidth
        // Two counters alone are a readout, at the line's end.
        let inColumns = shown.count > 2
        lineSpacer.isHidden = inColumns
        let insets = likesAction.configuration?.contentInsets ?? .zero
        let columns = ClosingColumns(
            count: shown.count, width: bounds.width - metaLeading.constant + metaTrailing.constant,
            slot: slot, padding: insets.leading + insets.trailing
        )
        let countsAll = inColumns && columns.countsAll
        if countsAll != closingLine.countsAll {
            closingLine.countsAll = countsAll
            applySaveCount(animated: false)
            applyShareCount(animated: false)
        }
        for (index, button) in shown.enumerated() {
            let box = countsAll || button === commentsAction || button === likesAction
                ? slot : PostMetaPillView.minimumTouchTarget
            button.constraints.first { $0.identifier == Self.slotID }?.constant = box
            let isLast = index == shown.count - 1
            metaRow.setCustomSpacing(
                inColumns && !isLast ? columns.steps[index] - box : UIStackView.spacingUseDefault, after: button
            )
        }
    }

    /// ☆ and its count (`PostOutwardCounts`), the viewer's own save in it.
    func applyBookmark() {
        let animates = actionsAnimate && bookmarkAction.window != nil && !bookmarkAction.isHidden
        bookmarkAction.iconSubject = boundPostID
        applySaveCount(animated: animates)
        bookmarkAction.setSelected(isBookmarked, animated: animates)
        bookmarkAction.accessibilityLabel = isBookmarked ? "Saved" : "Save"
    }

    /// ☆'s count alone. ⚠️ It never names the star's post: a recycled card
    /// hears its counts before its save, and a star already told of the new
    /// post moved as if the viewer had tapped it.
    func applySaveCount(animated: Bool) {
        bookmarkAction.setContent(
            .init(symbol: isBookmarked ? ActionSymbol.saved : ActionSymbol.save, count: outwardCount(savesShown)),
            animated: animated
        )
    }

    /// ↗ and its count.
    func applyShareCount(animated: Bool) {
        let animates = animated && actionsAnimate && shareAction.window != nil && !shareAction.isHidden
        shareAction.setContent(.init(symbol: PostActionSymbol.share, count: outwardCount(sharesShown)), animated: animates)
    }

    private var savesShown: Int64? {
        boundPostID.map { Int64(PostOutwardCounts.saves(of: $0, othersLikes: othersLikes, isSaved: isBookmarked)) }
    }

    private var sharesShown: Int64? {
        boundPostID.map { Int64(PostOutwardCounts.shares(of: $0, othersLikes: othersLikes, real: closingLine.shares)) }
    }

    /// What ☆ or ↗ writes: nothing at zero, nor where the line has no room.
    private func outwardCount(_ count: Int64?) -> Int? {
        closingLine.countsAll ? Self.drawnCount(count) : nil
    }

    /// 💬 stands with the other actions, alone while the post's count is
    /// unknown. Only a readout with no count has none.
    var hidesComments: Bool {
        closingLine.comments == nil && onCommentsTapped == nil && bookmarkAction.isHidden
    }

    func syncCommentsAction() {
        if hidesComments != commentsAction.isHidden { syncClosingLine() }
    }

    /// The page dots stand in the gap under the picture (#3253): the line has
    /// no room for them between four counts. Bare: a capsule is for what is on
    /// the line. A little taller than the gap, for their scrub.
    func standPageDots() {
        pageIndicator.isHidden = true
        pageIndicator.contentView.backgroundColor = .clear
        pageIndicator.translatesAutoresizingMaskIntoConstraints = false
        card.addSubview(pageIndicator)
        NSLayoutConstraint.activate([
            pageIndicator.centerXAnchor.constraint(equalTo: card.centerXAnchor),
            pageIndicator.centerYAnchor.constraint(equalTo: mediaView.bottomAnchor, constant: Self.captionFollowGap / 2),
            pageIndicator.heightAnchor.constraint(equalToConstant: Self.captionFollowGap + 4),
        ])
    }

    /// What a share sheet raised from the row's share points at.
    public var shareAnchor: UIView { shareAction }

    /// Whether the row draws its own share (#2441): its post's menu then
    /// offers none (`PostMenuRows.offersShare`).
    public var drawsShare: Bool { !shareAction.isHidden }

    /// The closing line's controls, left to right as drawn: their labels and
    /// frames in the cell. For a test, and for a stand-in's comparison.
    public var closingLineControls: [(label: String, frame: CGRect)] {
        metaRow.arrangedSubviews
            .compactMap { $0 as? AppIconButton }
            .filter { !$0.isHidden }
            .map { ($0.accessibilityLabel ?? "", $0.convert($0.bounds, to: self)) }
    }

    #if DEBUG
    /// The line's drawn actions, left to right. Tests.
    var debugColumns: [AppIconButton] { closingActions.filter { !$0.isHidden } }
    #endif
}
