import DesignSystem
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

    /// `marker`'s twin is on its way back to it, down in `duration`: its name
    /// and its halo come back under the twin over that time (#3206).
    func markerLands(_ marker: any MapMarker, over duration: TimeInterval) {
        guard let id = store.id(of: marker) else { return }
        faces.setLanding(MapFaceReturn(id: id, start: CACurrentMediaTime(), duration: duration))
    }

    /// The face is shown again under its twin, held until the face's own
    /// picture is on: the twin makes room for the round badge, or the badge
    /// stood half hidden until the twin left (#3206). In the turn the map has
    /// drawn the face, never before: the hole would show the map bare.
    func showBadge(of marker: any MapMarker, through twin: UIView) {
        guard let id = store.id(of: marker) else { return }
        faces.onceDrawn = { [weak self, weak twin] in
            guard let self, let twin, twin.window != nil, let frame = faces.lastFrame,
                  let badge = faces.model.slot(of: id, placing: { frame.placed($0) })?.badge else { return }
            MapFaceReturn.cut(
                twin, round: twin.convert(badge.centre, from: view),
                // The face's own cut round it: the disc, the gap, the rim.
                radius: CGFloat(badge.radius) * (1 + 2 * AvatarMarkCut.roundGapShare)
                    + CGFloat(MapFacesModel.rimWidth)
            )
        }
    }

    /// The twin goes back to its page.
    func markerLandingAbandoned() {
        if faces.landing != nil { faces.setLanding(nil) }
    }
}

// MARK: - The marker store's host

extension MapboxCanvas: MapboxMarkerStoreHost {
    var arrivalsCentre: MapPoint { MapPoint(map.cameraState.center) }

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
