#if DEBUG || LOAD_SUITE
import Instrumentation
import MediaPlayback
import UIKit

// What the map holds alive, for the load suite (#3128), the endurance journey
// and the debug dashboard's "Live objects" (`LiveCensus`).

extension MapboxCanvas {
    /// The map's counts: its faces and markers, the views and gestures on it,
    /// and the canvas itself — two canvases mean a second map.
    var heldCounts: [String: Int] {
        var counts = faces.heldCounts.merging(store.heldCounts) { $0 + $1 }
        let tree = Self.tree(of: container)
        counts["map.canvases"] = 1
        counts["map.views"] = tree.views
        counts["map.gestures"] = tree.gestures
        counts["map.concealed"] = concealedIDs.count
        counts["map.movers"] = movers
        return counts
    }

    /// The views under `root`, itself included, and their recognisers.
    static func tree(of root: UIView) -> (views: Int, gestures: Int) {
        var views = 0, gestures = 0
        var stack: [UIView] = [root]
        while let view = stack.popLast() {
            views += 1
            gestures += view.gestureRecognizers?.count ?? 0
            stack += view.subviews
        }
        return (views, gestures)
    }
}

extension MapsViewController {
    /// The screen's counts: the pins it follows and what it keeps by post.
    var heldCounts: [String: Int] {
        [
            "screen.maps": 1, "screen.pins": pins.count, "screen.displayed": displayed.count,
            "screen.territories": pinTerritories.count, "screen.authors": mvp.postAuthors?.known.count ?? 0,
            "screen.avatars": mvp.avatarsGiven.count, "screen.heard": heardFace.current == nil ? 0 : 1,
            "screen.heardKept": heardFace.kept == nil ? 0 : 1,
        ]
    }

    /// The census follows this screen, its canvas and the players they share.
    func watchHeldObjects() {
        LiveCensus.watch(self) { $0.heldCounts }
        if let mapbox = canvas as? MapboxCanvas { LiveCensus.watch(mapbox) { $0.heldCounts } }
        if let videoPool { LiveCensus.watch(videoPool) { $0.heldCounts } }
    }
}
#endif
