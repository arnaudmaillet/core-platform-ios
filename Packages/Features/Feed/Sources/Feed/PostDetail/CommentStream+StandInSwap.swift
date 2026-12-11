import DesignSystem
import UIKit

/// The panel mounted over its page's stand-in (#2855,
/// `RestingCommentsPlaceholderView`): the swap is invisible.
extension CommentStream {
    /// ⚠️ WHAT THE STAND-IN ALREADY DREW IS NOT AN ARRIVAL (the owner's
    /// device, 2026-12-12): its held rows were on screen, so they stay, with
    /// no reveal — replaying the cascade over rows the reader was already
    /// reading is the defect. Only rows that take the place of its bones
    /// rise in, as the panel's first arrival over bones does; a day pill
    /// rises only where every row did, since the stand-in drew none.
    ///
    /// `drawn`: the comment ids the stand-in drew as rows.
    func revealRowsPastStandIn(drawn: Set<String>) {
        guard commentsLoaded, collectionView.window != nil else { return }
        var revealed: [String] = []
        var rows: [UIView] = []
        for indexPath in collectionView.indexPathsForVisibleItems.sorted() {
            guard case .comment(let id) = streamDataSource.itemIdentifier(for: indexPath), !drawn.contains(id),
                  let row = collectionView.cellForItem(at: indexPath)?.contentView else { continue }
            revealed.append(id)
            rows.append(row)
        }
        guard !rows.isEmpty else { return }
        let pills = drawn.isEmpty ? visibleDayPills : []
        revealsLoadedRows = true
        (pills + rows).forEach(revealLoadedRow)
        revealsLoadedRows = false
        playStagedReveal()
        #if DEBUG
        debugRevealedRows.append(contentsOf: revealed)
        #endif
    }

    private var visibleDayPills: [UIView] {
        collectionView.indexPathsForVisibleSupplementaryElements(ofKind: DayPillHeaderView.elementKind).compactMap {
            collectionView.supplementaryView(forElementKind: DayPillHeaderView.elementKind, at: $0)
        }
    }
}
