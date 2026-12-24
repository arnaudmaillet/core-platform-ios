import CoreModels
import DesignSystem
import LaunchArguments
import UIKit

/// The hold past the last loaded post (#2855, `SnapPaginationHold`), wired:
/// the pager's release, a text page's drive and turn, VoiceOver's scroll, the
/// settle and the render ask it; it shows the paging loader or the retry, and
/// moves on by itself only when the reader asked.
///
/// ⚠️ THE ONE PLACE THE FEED BLOCKS: past the last post loaded. A swipe
/// between loaded posts, a tap, a text page's panel not built yet — none of
/// them waits on anything (design doc #2855 § 4).
extension SnapPageLoaders {
    /// The foot follows the scroll: the loader while the reader pulls past
    /// the last post of a held feed, or after asking; the retry on a failed
    /// page. Each scroll callback, the settle, a render.
    func updatePagingFooter(for scrollView: UIScrollView) {
        let page = scrollView.bounds.height
        let count = host.orderedIDs.count
        guard page > 0, count > 0 else { return show(.nothing) }
        let lastTop = CGFloat(count - 1) * page
        let pulling = scrollView.contentOffset.y > lastTop + 1
        show(SnapPaginationHold.foot(
            index: pulling ? count - 1 : host.settledPageIndex, count: count,
            pagination: host.viewModel.pagination, pulling: pulling, asked: hold.wantsNext
        ))
    }

    private func show(_ foot: SnapPaginationHold.Foot) {
        if foot == .loader {
            host.view.bringSubviewToFront(pagingFooter)
            pagingFooter.startAnimating()
        } else if pagingFooter.isAnimating {
            pagingFooter.stopAnimating()
        }
        guard foot == .retry || isRetryBuilt else { return }
        isRetryBuilt = true
        retryButton.isHidden = foot != .retry
        if foot == .retry { host.view.bringSubviewToFront(retryButton) }
    }

    /// The native pager let go (`scrollViewWillEndDragging`): a flick or a
    /// pull toward the next post, on the last one loaded, is a "next".
    func pagerReleased(_ scrollView: UIScrollView, velocityY: CGFloat) {
        let asks = SnapPaginationHold.releaseAsksNext(
            index: host.settledPageIndex, count: host.orderedIDs.count,
            offsetY: scrollView.contentOffset.y, velocityY: velocityY, page: scrollView.bounds.height
        )
        if asks { askNext() }
    }

    /// A "next" past the last post loaded — a release, a text page's drive or
    /// turn, VoiceOver's scroll: kept for the page's landing while it holds,
    /// and said. A feed that has not asked its next page yet asks it now.
    /// False when nothing holds (the end of the source, a failed page).
    @discardableResult
    func askNext() -> Bool {
        let count = host.orderedIDs.count
        guard count > 0, host.settledPageIndex == count - 1 else { return false }
        if host.viewModel.pagination == .idle { host.viewModel.askNextPage(near: count - 1) }
        guard hold.ask(index: count - 1, count: count, pagination: host.viewModel.pagination) else { return false }
        UIAccessibility.post(notification: .announcement, argument: Self.holdAnnouncement)
        trace("asked at \(count - 1)")
        updatePagingFooter(for: host.collectionView)
        return true
    }

    static let holdAnnouncement = "Loading more posts"

    /// A page settled: a "next" asked on another post is forgotten, and near
    /// the end the next page is asked (design doc § 5: at the settle too).
    func pageSettled(on index: Int) {
        hold.settled(on: index)
        host.viewModel.askNextPage(near: index)
        updatePagingFooter(for: host.collectionView)
    }

    /// A render: the page the hold waited for landed — the feed moves on by
    /// itself when the reader asked — or failed, and the retry shows.
    func rendered(_ state: FeedViewModel.RenderState) {
        attachVoiceOverScroll()
        let asked = hold.wantsNext
        if asked { trace("render count=\(host.orderedIDs.count) pagination=\(state.pagination)") }
        let next = hold.rendered(
            count: host.orderedIDs.count, settledIndex: host.settledPageIndex, pagination: state.pagination
        )
        if let next { moveOn(to: next) }
        // A reader who asked hears the failure the retry shows.
        if asked, state.pagination == .failed {
            UIAccessibility.post(notification: .announcement, argument: Self.retryLabel)
        }
        updatePagingFooter(for: host.collectionView)
    }

    /// The normal settle onto `index`: a text page's own turn while it holds
    /// the engagement (its pager is locked), the pager's scroll otherwise.
    private func moveOn(to index: Int) {
        #if DEBUG
        debugMovedOnTo = index
        #endif
        trace("moves on to \(index)")
        // A finger on the pager now is the reader's own move: theirs to make.
        guard !host.collectionView.isTracking else { return }
        let previous = index - 1
        if let engaged = host.commentsEngagedID, host.orderedIDs.firstIndex(of: engaged) == previous,
           host.pagerDrive.turnPage(.next, from: engaged) { return }
        let page = host.collectionView.bounds.height
        guard page > 0 else { return }
        host.collectionView.setContentOffset(CGPoint(x: 0, y: CGFloat(index) * page), animated: true)
    }

    /// The retry's tap: the failed page asked again, the loader back.
    func retryNextPage() {
        host.viewModel.askNextPage(near: host.orderedIDs.count - 1)
        updatePagingFooter(for: host.collectionView)
    }

    /// VoiceOver's scroll on a media page (`SnapFeedCollectionView`): past
    /// the last post loaded, the hold takes it and says so.
    ///
    /// ⚠️ FORWARD IS `.down` (#3146): the direction is where the page goes,
    /// not the fingers. A scroll view goes to its next page on `.down` and
    /// back on `.up` (measured, iOS 27.2).
    private func attachVoiceOverScroll() {
        guard let pager = host.collectionView as? SnapFeedCollectionView, pager.scrollsPastEnd == nil else { return }
        pager.scrollsPastEnd = { [weak self] direction in
            guard let self, direction == .down || direction == .next else { return nil }
            let count = host.orderedIDs.count
            guard count > 0, host.settledPageIndex == count - 1 else { return nil }
            return askNext() ? true : nil
        }
    }

    /// `-paging-hold-log`: the hold's steps, timed.
    private func trace(_ line: @autoclosure () -> String) {
        #if DEBUG
        guard Self.traces else { return }
        print(String(format: "[hold] %.3f ", CACurrentMediaTime()) + line())
        #endif
    }

    #if DEBUG
    private static let traces = LaunchArgument.pagingHoldLog.isPassed()

    /// What the foot shows now. Tests.
    var debugFoot: SnapPaginationHold.Foot {
        if pagingFooter.isAnimating { return .loader }
        return isRetryBuilt && !retryButton.isHidden ? .retry : .nothing
    }
    #endif
}

/// The hold's asks from the screen's other collaborators.
extension SnapFeedViewController {
    /// A text page's drive or VoiceOver turn toward the next post past the
    /// last one loaded: the hold takes it while the next page loads.
    func holdTakesNext() -> Bool { pageLoaders.askNext() }

    /// A page settled (`SnapWarmPlanner.warmSettledWindow`).
    func pagingHoldSettled(on index: Int) { pageLoaders.pageSettled(on: index) }
}
