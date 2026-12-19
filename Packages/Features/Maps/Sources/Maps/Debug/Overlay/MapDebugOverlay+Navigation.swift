// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
import UIKit

// What the focus tells the overlay (`MapFocusNavigator`): the map freed by
// a move of the viewer's, and why a post is heard again.

extension MapDebugOverlay: MapFocusDebugObserving {
    func focusNoted(_ event: MapFocusDebugEvent) {
        switch event {
        case .wentFree:
            hub.record(.mode, "free: the halo out")
        case .heardAgain(let focus, let why):
            hub.record(.mode, "heard: \(focus ?? "the largest face") (\(why))")
        }
        view.redraw()
    }
}
#endif
