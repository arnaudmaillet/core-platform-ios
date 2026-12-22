#if DEBUG
import CoreModels
import CoreNavigation
import CoreStorage
import DesignSystem
import FeedInterface
import LaunchArguments
import MediaCore
import MediaPlayback
import PostGrid
import UIKit

// MARK: - QA hooks
//
// Test seams, launch-argument drivers and probes that read nothing private
// beyond the few stored members widened for them. Private methods stay
// private: this file reaches them through the thin `debug*` wrappers in the
// main file (`debugMoreMenuActions`). The launch-argument hooks that drive the screen
// (`runDebugAppearanceHooks`) are `SnapFeedDebugHooks`'. The comments,
// loading-page and dismissal accessors stay in `SnapFeedViewController.swift`,
// and so do the
// `ArrivalInvariantReporting` facts: each reads private state that a file of
// its own could only reach by widening it.

// MARK: - Bar

extension SnapFeedViewController {
    /// The quick composer up for the page in front as the toolbar's field
    /// opens it (#2913, #3090): tapped, or `held` for a voice comment.
    func debugOpenQuickComposer(held: Bool) {
        if held { pageToolbar.debugHold(.began) } else { pageToolbar.debugWrite() }
        print("[qa] -quick-composer-open: on \(pageToolbar.page?.id?.rawValue ?? "no page"),"
            + " waits for the panel=\(pageToolbar.awaitedWrite != nil)")
    }

    func dumpBarHierarchy() {
        guard let nav = navigationController else { return }
        func walk(_ view: UIView, _ depth: Int) {
            let f = view.frame
            print("BARDUMP:\(String(repeating: "  ", count: depth))\(type(of: view)) "
                + "frame=(\(Int(f.minX)),\(Int(f.minY)),\(Int(f.width)),\(Int(f.height))) "
                + "alpha=\(String(format: "%.2f", view.alpha))\(view.isHidden ? " HIDDEN" : "")")
            view.subviews.forEach { walk($0, depth + 1) }
        }
        walk(nav.view, 0)
        func chainDescription(from view: UIView?) -> String {
            var chain: [String] = []
            var current: UIView? = view
            while let view = current {
                let id = String(UInt(bitPattern: ObjectIdentifier(view).hashValue) % 0xFFFF, radix: 16)
                chain.append("\(type(of: view))#\(id)")
                current = view.superview
            }
            return chain.joined(separator: " -> ")
        }
        for (index, item) in (toolbarItems ?? []).enumerated() where item.customView != nil {
            print("BARDUMP:CHAIN toolbarItem[\(index)]: " + chainDescription(from: item.customView))
        }
        print("BARDUMP:CHAIN navTrailing: " + chainDescription(from: navigationItem.rightBarButtonItem?.customView))
        print("BARDUMP:CHAIN navLeading: " + chainDescription(from: navigationItem.leftBarButtonItem?.customView))
    }

    /// `-pill-probe`: the WRAPPER'S width against the pill's fixed one, a
    /// moment after each content swap has landed (the bar's own pass has run
    /// by then).
    ///
    /// ⚠️ This used to be a guard, not a probe: a kept bar item hosts its view
    /// in a UIKit wrapper whose width was measured DRIFTING from the view's
    /// (memory `bar-item-wrapper-drift`: +9pt per round trip, cumulative, until
    /// the bar folded a group into `•••`), and while the pills hugged their
    /// text every swap was a new width to drift from, so a >1pt disagreement
    /// re-minted the item. The pills' widths no longer move with a post
    /// (`applyBarPillWidths`), which leaves the wrapper nothing to drift from;
    /// the probe stays so a `DRIFT` line would say so if it ever came back.
    func debugProbeBarItemWidth(_ pill: UIView, slot: String) {
        guard LaunchArgument.pillProbe.isPassed() else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak pill] in
            guard let pill, pill.window != nil else { return }
            // The author pill hugs its content (#925): its own fitted width.
            let fixed = (pill as? SnapMediaAttributionView)?.fixedWidth
                ?? pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width
            let drawn = pill.bounds.width
            let wrapper = pill.superview?.bounds.width ?? -1
            let drifted = abs(drawn - fixed) > 1 || abs(wrapper - drawn) > 1
            print(String(format: "[pill-probe] width %@ fixed=%.1f view=%.1f wrapper=%.1f%@",
                         slot, fixed, drawn, wrapper, drifted ? " DRIFT" : ""))
        }
    }
}

// MARK: - Pager drives

extension SnapFeedViewController {
    /// One page of scroll, in sixtieths of a second — a flick, not a jump.
    ///
    /// Each step is an ordinary offset change followed by the delegate callback
    /// UIKit would have sent, so everything that reacts to scrolling reacts
    /// here: the paging footer, and the page that owns the picture.
    ///
    /// ⚠️ WAITS FOR THE NEXT PAGE TO BE REACHABLE before it moves. The
    /// ceiling stops at the first page whose data has not arrived, so a fling
    /// fired at a fixed 3s on a cold run clamped to the page it started on:
    /// `target == start`, 24 steps of zero distance, and `[fling] begin` /
    /// `[fling] settle` printed exactly as for a real one — a run that scrolled
    /// nothing read as a pass. It now waits for `target > start`, and a page
    /// that never becomes reachable is a `[qa] GAVE UP`, never a fling.
    ///
    /// `-snap-fling-back`: once there, the same number of pages back up, the
    /// same way — the hand-off in the other direction (#1791).
    func debugFlingPages(_ remaining: Int, back: Int = 0) {
        guard remaining > 0 else {
            if back > 0 { debugFlingOnePage(back, upward: true) }
            return
        }
        // At the hold (#2855): a release into it, as a finger would, once.
        let count = orderedIDs.count
        if SnapPaginationHold.holds(index: settledPageIndex, count: count, pagination: viewModel.pagination),
           !pageLoaders.hold.wantsNext {
            debugReleaseIntoHold()
        }
        QAWait.until("-snap-fling (\(remaining) left)", { [weak self] in
            guard let self else { return false }
            let page = self.collectionView.bounds.height
            guard page > 0 else { return false }
            return CGFloat(self.debugReachableCeiling()) * page > self.collectionView.contentOffset.y + 0.5
        }) { [weak self] in
            self?.debugFlingOnePage(remaining, back: back)
        }
    }

    /// A pull a third of a page past the last loaded post, released with a
    /// flick: the hold's own path (`scrollViewWillEndDragging`).
    private func debugReleaseIntoHold() {
        let page = collectionView.bounds.height
        let last = CGFloat(orderedIDs.count - 1) * page
        collectionView.contentOffset.y = last + page / 3
        scrollViewDidScroll(collectionView)
        var target = CGPoint(x: 0, y: last + page)
        scrollViewWillEndDragging(collectionView, withVelocity: CGPoint(x: 0, y: 2), targetContentOffset: &target)
        print("[fling] into the hold at \(orderedIDs.count - 1) target=\(Int(target.y))")
        collectionView.setContentOffset(target, animated: true)
    }

    private func debugFlingOnePage(_ remaining: Int, back: Int = 0, upward: Bool = false) {
        // `-snap-fling-drive` (#2855): an engaged text page turns through its
        // drive, as a finger does — the spring the scroll used to run inside.
        if !upward, LaunchArgument.snapFlingDrive.isPassed(),
           let id = commentsEngagedID, id == activePostID, pagerDrive.turnPage(.next, from: id) {
            print("[fling] drive turn from \(id.rawValue)")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5 + 0.3) { [weak self] in
                self?.debugFlingPages(remaining - 1, back: back)
            }
            return
        }
        let page = collectionView.bounds.height
        let start = collectionView.contentOffset.y
        let target = upward
            ? max(start - page, 0)
            : min(start + page, CGFloat(debugReachableCeiling()) * page)
        // `-snap-fling-steps N`: frames per page, one every 1/60 s. 24 is a
        // gentle 0.4 s page; 3 is a fling (about 17,000 pt/s on a 874 pt
        // page), the speed #627 is about.
        var steps = 24
        let arguments = ProcessInfo.processInfo.arguments
        if let asked = LaunchArgument.snapFlingSteps.intValue(in: arguments), asked > 0 {
            steps = asked
        }
        // `-snap-fling-dwell S`: seconds on each page before the next fling
        // (1.5 by default) — long enough, say 6, for the video lookahead to
        // warm +1 and preload the heads ahead (#895, read with `-cache-audit`).
        var dwell = 1.5
        if let asked = LaunchArgument.snapFlingDwell.doubleValue(in: arguments), asked > 0 {
            dwell = asked
        }
        print("[fling] begin from=\(Int(start)) to=\(Int(target))")
        // A finger to the staged builds (#2855), until the settle.
        commentsCoordinator.restingStaging.debugSimulatedGesture = true
        func step(_ index: Int) {
            guard index <= steps else {
                commentsCoordinator.restingStaging.debugSimulatedGesture = false
                self.scrollViewDidEndDecelerating(self.collectionView)
                print("[fling] settle offsetY=\(Int(self.collectionView.contentOffset.y))")
                DispatchQueue.main.asyncAfter(deadline: .now() + dwell) { [weak self] in
                    if upward {
                        if remaining > 1 { self?.debugFlingOnePage(remaining - 1, upward: true) }
                    } else {
                        self?.debugFlingPages(remaining - 1, back: back)
                    }
                }
                return
            }
            let progress = CGFloat(index) / CGFloat(steps)
            collectionView.contentOffset.y = start + (target - start) * progress
            scrollViewDidScroll(collectionView)
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 60.0) { step(index + 1) }
        }
        step(1)
    }
}

// MARK: - Page display

extension SnapFeedViewController {
    /// The moment a cell BEGINS displaying, through the delegate the app uses.
    ///
    /// ⚠️ Not `presentRestingComments` directly. The defect this exists for was
    /// a GATE at this call site, so a test that called the method underneath it
    /// proved the method right and the screen blank.
    func debugWillDisplayCell(at item: Int) {
        let path = IndexPath(item: item, section: 0)
        // Half a page in, which is where a real drag realizes it — a cell that
        // has not been built yet cannot be told it is about to display, and a
        // test that skipped that would assert about nothing.
        let page = collectionView.bounds.height
        if collectionView.cellForItem(at: path) == nil, page > 0 {
            collectionView.contentOffset.y = (CGFloat(item) - 0.5) * page
            collectionView.layoutIfNeeded()
        }
        guard let cell = collectionView.cellForItem(at: path) else { return }
        collectionView(collectionView, willDisplay: cell, forItemAt: path)
    }

    /// Tells the screen about every cell the layout has just realized, the way
    /// a real scroll does.
    ///
    /// A test moves `contentOffset` directly, and UIKit builds the cells but
    /// does not run the delegate's begin-displaying callback for them — which
    /// is where a page decides what to show. Without this a suite can only
    /// observe settled states, and four of the six defects in this area lived
    /// strictly between them.
    func debugRealizeVisibleCells() {
        for path in collectionView.indexPathsForVisibleItems.sorted() {
            guard let cell = collectionView.cellForItem(at: path) else { continue }
            collectionView(collectionView, willDisplay: cell, forItemAt: path)
        }
    }

    /// Which posts have a comments panel ON SCREEN right now, asked of the
    /// cells rather than of any bookkeeping.
    ///
    /// A specification for this screen has to be written against what the
    /// viewer sees: every defect here has been a disagreement between a field
    /// and the pixels, so a test that reads the field agrees with the bug.
    var debugPostsShowingComments: Set<PostID> {
        var showing: Set<PostID> = []
        for cell in collectionView.visibleCells {
            guard let path = collectionView.indexPath(for: cell),
                  orderedIDs.indices.contains(path.item),
                  let snap = cell as? SnapFeedCell, snap.commentsEngagement.isShowingComments else { continue }
            showing.insert(orderedIDs[path.item])
        }
        return showing
    }

    /// Whether the pager can be scrolled at all — the state a leaked
    /// engagement used to be able to hold down for the rest of a session.
    var debugPagerIsLocked: Bool { !collectionView.isScrollEnabled }

    /// The moment a page's last pixel leaves — which a unit test's scroll does
    /// not produce, and which is now when a resting page is torn down.
    func debugLeaveCell(at item: Int) {
        let path = IndexPath(item: item, section: 0)
        guard let cell = collectionView.cellForItem(at: path) else { return }
        collectionView(collectionView, didEndDisplaying: cell, forItemAt: path)
    }

    /// The post whose clip is running, read off the CELLS rather than from the
    /// index above: a dispatch that never reaches a cell starts nothing, and
    /// asking the bookkeeping would not know the difference.
    var debugPlayingPostID: PostID? {
        for (index, id) in orderedIDs.enumerated() {
            guard let cell = collectionView.cellForItem(
                at: IndexPath(item: index, section: 0)
            ) as? SnapFeedCell else { continue }
            if cell.clipStart.debugOwnsPlayback { return id }
        }
        return nil
    }
}

// MARK: - Pages

extension SnapFeedViewController {
    /// How many pages the feed holds, for a test waiting on its first load.
    var debugPageCount: Int { orderedIDs.count }
    /// Whether a next page is on its way. Tests.
    var debugIsLoadingNextPage: Bool { viewModel.isLoadingNextPage }

    /// Walks the page swipe a finger drives on a text page, animated settle
    /// included.
    ///
    /// The only gesture that moves a text page is its stream's drag at an end
    /// (#2844), and a synthetic drag cannot produce it — so the window that matters most
    /// here, the half-second while the settle animates and the model has
    /// already arrived at the destination, had no scripted route at all. Every
    /// defect reported inside it had to be found by watching a recording.
    /// A positive `distance` drives up (the next post); a negative one
    /// drives down (the previous post, #2058).
    func debugDrivePageSwipe(steps: Int = 12, distance: CGFloat = 520) {
        let velocity: CGFloat = distance >= 0 ? -900 : 900
        pagerDrive.drivePageSwipe(.began, translation: 0, velocity: 0)
        for step in 1...max(1, steps) {
            let dy = -distance * CGFloat(step) / CGFloat(max(1, steps))
            pagerDrive.drivePageSwipe(.changed, translation: dy, velocity: velocity)
        }
        pagerDrive.drivePageSwipe(.ended, translation: -distance, velocity: velocity)
    }

    /// The ceiling the pager clamps to; it builds nothing (#2855).
    func debugReachableCeiling() -> Int { reachableCeiling() }
}
#endif

// MARK: - The staged panels (#2855)

#if DEBUG
extension SnapFeedViewController {
    /// The text pages' panels built off the gesture (`SnapRestingPanelStaging`):
    /// a test injects its turns and its quiet signal here.
    var debugPanelStaging: SnapRestingPanelStaging { commentsCoordinator.restingStaging }

    /// The staged turns, taken now while the screen is quiet: what the quiet
    /// turns after a settle would have built.
    func debugRunStagedPanels() { commentsCoordinator.restingStaging.debugRunTurns() }

    /// Whether page `index`'s panel is anywhere: built ahead, a preview, or
    /// engaged.
    func debugHasRestingPanel(at index: Int) -> Bool {
        orderedIDs.indices.contains(index) && commentsCoordinator.hasRestingPanel(orderedIDs[index])
    }

    /// The post whose stand-in a cell shows, by page.
    var debugStoodInIDs: Set<PostID> { Set(commentsCoordinator.restingStaging.standIns.keys) }
}
#endif
