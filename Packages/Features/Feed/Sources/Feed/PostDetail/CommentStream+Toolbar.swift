import DesignSystem
import ThreadKit
import UIKit

/// A text page's stream, read and loaded from the screen's toolbar (#2844,
/// the owner 2026-12-11): the page opens on what fits, and the comments past
/// it are the reader's choice, loaded into the same list.
///
/// - **Popular** appends its next threads below, about ten a tap
///   (`TextPageToolbarRule.threadsPerLoad`), then scrolls gently to the first
///   new one: what was just loaded is what the reader sees, wherever the tap
///   came from. The next ranked page is asked for ahead, as soon as what is
///   held runs short of another tap, so the tap is instant; when it is not
///   there yet, the toolbar shows the bar's loader (#1775) until it lands.
/// - **Recent**, a conversation resting at its end (#2287), adds its older
///   page above without moving what is on screen — the anchoring it has
///   (`renderCommentsNow`, `applyStream`'s hold, or its pinned end).
/// - **While the list is locked** (`TextPageScrollLock`) the arrow is out
///   of the bar (#3020), and the read item's tap unlocks it too: a page that already holds
///   everything, more than its room shows, unlocks onto the first thread the
///   toolbar hides. The next ranked page is asked for ahead only once the
///   reader reads on: the opening asked for one screenful
///   (`TextPageOpening`).
extension CommentStream {
    /// What a row counts toward the comments the list shows: a comment, or
    /// the replies its thread's fold hides.
    static func commentsCounted(by item: StreamItem) -> Int {
        switch item {
        case .comment: 1
        case .seam(.expand(let hidden), _): hidden
        default: 0
        }
    }

    /// The toolbar as this stream stands: where the reader is, what it shows
    /// against the post's count, what can still be loaded.
    var toolbarState: TextPageToolbarState {
        guard commentsLoaded, hasAppliedStream else { return .resting }
        let top = -collectionView.adjustedContentInset.top
        let locked = holdsList
        let arrow = TextPageToolbarRule.arrow(
            offset: collectionView.contentOffset.y, top: top, tail: tailOffset, locked: locked
        )
        var more = TextPageToolbarRule.more(
            total: host.postCommentCount, shown: shownCommentCount, hasMore: hasMoreToLoad
        )
        // Locked over rows the toolbar hides, with nothing more to load, the
        // read item unlocks onto them — and counts them.
        if !more.enabled, locked, !streamFitsItsRoom {
            let hidden = hiddenCommentCount
            more = (hidden > 0 ? Int64(hidden) : nil, true)
        }
        return TextPageToolbarState(
            arrow: arrow.arrow, arrowEnabled: arrow.enabled, moreCount: more.count,
            moreEnabled: more.enabled, moreBusy: isLoadingMore
        )
    }

    /// The comments the list shows: Popular's cut, Recent's loaded pages.
    private var shownCommentCount: Int {
        kind == .popular ? cutComments : latestComments.count
    }

    /// Whether more can be loaded: threads held past the cut, or another page
    /// on the server.
    private var hasMoreToLoad: Bool {
        switch kind {
        case .popular: cutThreads.shown < cutThreads.held || host.viewModel.hasMorePopularComments
        case .recent: host.viewModel.hasOlderComments
        }
    }

    private var isLoadingMore: Bool {
        kind == .popular ? landsOnThread != nil : host.viewModel.olderCommentsLoad == .loading
    }

    /// The arrow: to the end of what is loaded, or back to the top — an
    /// animated scroll, a fade under Reduce Motion.
    func jumpFromToolbar() {
        let state = toolbarState
        guard state.arrowEnabled else { return }
        let target = state.arrow == .down ? tailOffset : -collectionView.adjustedContentInset.top
        scrollGently(to: target)
    }

    /// The read item: Popular's next threads below, Recent's older page above.
    /// `unlocking`: the tap unlocked the list — with nothing more to load,
    /// Popular lands on the first thread the toolbar hid.
    func loadMoreFromToolbar(unlocking: Bool = false) {
        switch kind {
        case .recent:
            guard host.viewModel.hasOlderComments, host.viewModel.olderCommentsLoad != .loading else { return }
            host.viewModel.loadMoreComments()
        case .popular:
            guard landsOnThread == nil else { return }
            guard hasMoreToLoad else {
                if unlocking, let hidden = firstHiddenThread() { land(onThread: hidden) }
                return
            }
            landsOnThread = cutThreads.shown
            extraThreads += TextPageToolbarRule.threadsPerLoad
            applyStream(animated: true)
        }
    }

    /// After every apply on a text page: the awaited thread landed on once it
    /// is in, the next ranked page asked for ahead, the toolbar told.
    func followToolbarApply() {
        guard readsFromToolbar else { return }
        if kind == .popular, cutThreads.held > 0 {
            if let index = landsOnThread {
                if index < cutThreads.shown {
                    landsOnThread = nil
                    land(onThread: index)
                } else if !host.viewModel.hasMorePopularComments {
                    // Nothing more is coming: the tap has nothing to show.
                    landsOnThread = nil
                }
            }
            // Ahead only once the reader reads on: locked, the page holds
            // the screenful it asked for (`TextPageOpening`).
            let ahead = cutThreads.held - cutThreads.shown
            if !holdsList, ahead < TextPageToolbarRule.threadsPerLoad, host.viewModel.hasMorePopularComments {
                host.viewModel.loadMorePopularComments()
            }
        }
        host.syncTextPageToolbar()
    }

    /// Popular's threads as the list shows them, in order.
    private var shownThreads: [[StreamItem]] {
        let models = streamModels
        let rows = streamDataSource.snapshot().itemIdentifiers.filter { $0 != .caption }
        return PopularCommentsCut.threads(of: rows) { item in
            if case .comment(let id) = item { return models[id]?.parentID == nil }
            return false
        }
    }

    /// The comments of the rows that end below the room, under the toolbar.
    private var hiddenCommentCount: Int {
        let visibleEnd = collectionView.contentOffset.y + collectionView.bounds.height
            - collectionView.adjustedContentInset.bottom
        return streamDataSource.snapshot().itemIdentifiers.reduce(0) { sum, item in
            let counted = Self.commentsCounted(by: item)
            guard counted > 0, let path = streamDataSource.indexPath(for: item),
                  let frame = collectionView.layoutAttributesForItem(at: path)?.frame,
                  frame.maxY > visibleEnd + 0.5 else { return sum }
            return sum + counted
        }
    }

    /// The first thread that ends below the room, under the toolbar; nil when
    /// every thread shows whole.
    private func firstHiddenThread() -> Int? {
        collectionView.layoutIfNeeded()
        let visibleEnd = collectionView.contentOffset.y + collectionView.bounds.height
            - collectionView.adjustedContentInset.bottom
        return shownThreads.firstIndex { thread in
            guard let last = thread.last, let path = streamDataSource.indexPath(for: last),
                  let frame = collectionView.layoutAttributesForItem(at: path)?.frame else { return false }
            return frame.maxY > visibleEnd + 0.5
        }
    }

    /// Scrolls so the thread at `index` (Popular's order) starts just under
    /// the stream's top edge.
    private func land(onThread index: Int) {
        let threads = shownThreads
        guard threads.indices.contains(index), let first = threads[index].first,
              let path = streamDataSource.indexPath(for: first) else { return }
        collectionView.layoutIfNeeded()
        guard let frame = collectionView.layoutAttributesForItem(at: path)?.frame else { return }
        let target = TextPageToolbarRule.landingOffset(
            rowMinY: frame.minY, topInset: collectionView.adjustedContentInset.top, tail: tailOffset,
            breath: Spacing.sm
        )
        scrollGently(to: target)
    }

    /// An animated scroll of the stream's own; under Reduce Motion, the list
    /// fades out, moves, and fades back in.
    private func scrollGently(to target: CGFloat) {
        guard abs(collectionView.contentOffset.y - target) > 0.5 else { return }
        #if DEBUG
        debugGentleTargets.append(target)
        #endif
        guard MotionPreference.reducesMotion, collectionView.window != nil else {
            scrollProgrammatically(to: target, animated: collectionView.window != nil)
            host.syncTextPageToolbar()
            return
        }
        let list = collectionView
        UIView.animate(withDuration: 0.15, animations: { list.alpha = 0 }, completion: { [weak self] _ in
            self?.scrollProgrammatically(to: target, animated: false)
            self?.host.syncTextPageToolbar()
            UIView.animate(withDuration: 0.15) { list.alpha = 1 }
        })
    }
}
