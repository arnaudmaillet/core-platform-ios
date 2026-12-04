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

    /// Folds a diff into the raw model, then re-lays-out the markers — unless a
    /// region change is animating, in which case the layout waits for the
    /// settle (`regionDidChange`), so markers are never restacked mid-flight.
    /// A selection's diffs are the exception: the map shows the person's
    /// posts, or everyone again, at the tap (`selectionLayoutDue`, #2712).
    private func handleDiff(_ diff: MapAnnotationDiff) {
        for pin in diff.removed { pins[pin.postID] = nil }
        for pin in diff.added { pins[pin.postID] = pin }
        for pin in diff.updated { pins[pin.postID] = pin }
        if isRegionTransitioning, !selectionLayoutDue {
            layoutPending = true
        } else {
            #if DEBUG
            MapChurnCounters.fromDiff += 1
            #endif
            reconcileMarkers()
        }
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
