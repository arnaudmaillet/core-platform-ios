import CoreNavigation
import DesignSystem
@preconcurrency import MapboxMaps
import UIKit

// The map's way to the tab beside (#2821, `-tab-swipe`): a leftward swipe
// from its right edge, the map's declared edge slot (#2842,
// `MapsViewController+TabSwitch`). The strip is the edge zoom's (#2668,
// 28 pt, the contract's edge width, under the top bar, above the bottom
// chrome): leftward within its first 8 pt is the tab switch; a start in its
// bezel half that stays within 20° of vertical for 12 pt is the edge zoom
// (#2941). The left edge does nothing: the map is the first tab. Elsewhere
// one finger still steps between posts (#2803) and two still pan.

extension MapboxCanvas {
    /// Sets the exit up, once (the map's screen, the flag on). Every other
    /// gesture of the map waits for it to fail, which it does at the
    /// touch-down outside the strip, so none is delayed there; in the strip
    /// a vertical start fails it within 8 pt. Once it has begun the map is
    /// held: no step, no pan, till the lift.
    func installTabExit(_ pull: any PagerEndPullTarget) {
        let recognizer = TabSwitchEdgeRecognizer(end: .trailing)
        recognizer.pullTarget = pull
        recognizer.inStrip = { [weak self] point in
            guard let self else { return false }
            let strips = MapEdgeZoomStrips(bounds: container.bounds, band: edgeZoomBand)
            return strips.contains(container.convert(point, from: mapView))
        }
        let edgeZoomRecognizer = edgeZoom?.recognizer
        for gesture in mapView.gestureRecognizers ?? [] where gesture !== edgeZoomRecognizer {
            gesture.require(toFail: recognizer)
        }
        mapView.addGestureRecognizer(recognizer)
    }
}
