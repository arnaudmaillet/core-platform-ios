import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// A marker hidden for a transition, on Mapbox: a face hides by its instance
// flag, with no stand-in. The packed faces are the map's only markers (#2676)
// and show no featured view: the top three stand in its place (#2637, #2645);
// the featured pick and its views went with #2688.

extension MapboxCanvas {
    // MARK: - MapCanvas: a marker hidden while its twin flies

    /// Hides or shows `marker` for a transition: the face's instance flag,
    /// drawn in the next frame — no stand-in (#2626 filmed no gap on the
    /// phone without one).
    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        if hidden { concealedIDs.insert(id) } else { concealedIDs.remove(id) }
        faces.setState(MapboxMarkerFeature.concealedKey, hidden, for: id, applied: nil)
    }
}

// MARK: - The marker store's host

extension MapboxCanvas: MapboxMarkerStoreHost {
    func didFirstDraw(_ markers: [any MapMarker]) {
        // `-map-icon-hud-log`: each marker the layer draws, its face's post
        // and kind — what a capture centres the map on.
        if LaunchArgument.mapIconHudLog.isPassed() {
            for marker in markers {
                guard let pin = (marker as? MapAnnotation)?.pin else { continue }
                print(String(
                    format: "MAPBOXMARKER %@ kind=%@ cover=%@ at=%.5f,%.5f", pin.postID.rawValue, "\(pin.kind)",
                    pin.thumbnailURL?.host() ?? "-", marker.coordinate.latitude, marker.coordinate.longitude
                ))
            }
        }
        delegate?.canvas(self, didShow: markers)
        accessibility.setNeedsRebuild()
    }
}
