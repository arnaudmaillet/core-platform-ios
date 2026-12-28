import CoreModels
import CoreNavigation
import DesignSystem
import FeedInterface
import LaunchArguments
import LocalStore
import MapsInterface
import MediaCore
import MediaPlayback
import PostGrid
import UIKit

// The pins' diffs and the bars' hero fade (#2388, out of the map's file;
// the pill menus that lived here went with the second row, #2703)
extension MapsViewController {
    /// Fades the row with the tab bar around the snap-feed flight: it
    /// belongs to the map's resting chrome, and lingering faces under a
    /// flying hero card read as debris. Mirrors the manual tab-bar
    /// choreography (hide at lift-off, restore only on the completed pop).
    func setFilterBar(hidden: Bool) {
        UIView.animate(withDuration: 0.2) { [barsStack] in
            barsStack.alpha = hidden ? 0 : 1
        }
    }

    /// The map's bars leave behind `feed`'s push: the tab bar on UIKit's
    /// animation, the row on ours, together.
    ///
    /// ⚠️ ONE FRAME AFTER THE PUSH, as the grid's (#2126, #3206). Hidden
    /// before it, their work — 22 to 27 ms on the simulator, most of it
    /// UIKit's for the tab bar — sat between the finger's lift and the first
    /// frame that moves. Asked again when it runs: a push already taken back
    /// leaves the bars up.
    func hideBarsBehindPush(of feed: UIViewController, on nav: UINavigationController) {
        RunLoopTurn.afterCommit { [weak self, weak nav, weak feed] in
            guard let self, activeSession != nil, let feed, nav?.topViewController === feed else { return }
            tabBarController?.hideTabBarNatively()
            setFilterBar(hidden: true)
        }
    }

    func bindViewModel() {
        viewModel.onDiff = { [weak self] diff in self?.handleDiff(diff) }
        // Queries failing in a row (#798): the pins stay, the toast says the
        // map is not up to date. The view model says it once per run.
        // `Feedback` puts it on the topmost presented screen: a sheet over the
        // map (a marker preview, the 🔍 sheet) would otherwise cover it.
        viewModel.onRepeatedQueryFailure = { [weak self] message in
            guard let self else { return }
            Feedback.failure(message, from: self)
        }
        // `onTileCount` is a "zoom in for more" hint hook; wired to UI later.
    }

    /// Folds a diff into the raw model, then re-lays-out the markers — at
    /// once, while the map moves too (#2758): the faces' entries and exits
    /// are animated (springs and fades), so the new zoom's faces land under
    /// the fingers instead of after the settle. Before, a diff landing
    /// mid-gesture waited for the rest (`layoutPending`), which is what made
    /// the faces lag the zoom by 1.2–1.8 s.
    private func handleDiff(_ diff: MapAnnotationDiff) {
        for pin in diff.removed { pins[pin.postID] = nil }
        for pin in diff.added { pins[pin.postID] = pin }
        for pin in diff.updated { pins[pin.postID] = pin }
        #if DEBUG
        MapChurnCounters.fromDiff += 1
        MapZoomTimeline.mark("diff applied", "+\(diff.added.count) -\(diff.removed.count) ~\(diff.updated.count)")
        #endif
        reconcileMarkers()
    }

    /// The settle path's reconcile.
    func reconcileMarkersForSettle() {
        // The settle can land mid-flight. Restacking mid-flight is exactly what
        // `isRegionTransitioning` exists to prevent, so hand it to the settle
        // the same way a mid-flight diff is handed over.
        if isRegionTransitioning {
            layoutPending = true
            return
        }
        #if DEBUG
        MapChurnCounters.fromSettle += 1
        #endif
        reconcileMarkers()
    }

    func flushPendingDiffs() {
        guard layoutPending else { return }
        layoutPending = false
        #if DEBUG
        MapChurnCounters.fromFlush += 1
        #endif
        reconcileMarkers()
    }
}
