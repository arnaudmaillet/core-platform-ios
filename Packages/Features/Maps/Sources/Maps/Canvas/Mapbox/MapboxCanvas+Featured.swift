import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The featured post and a marker hidden for a transition, on Mapbox. The
// packed faces are the map's only markers (#2676) and show no featured view:
// the top three stand in its place (#2637, #2645). #2612's featured view over
// a symbol-layer marker — its handover by feature state, its host, its
// stand-ins — went with the symbol layer. A face hides for a transition by its
// instance flag, with no stand-in.

extension MapboxCanvas {
    // MARK: - MapCanvas: the featured view

    /// No featured view stands over the faces (the owner, 2026-12-01, #2645).
    func setFeaturedMarker(_ marker: (any MapMarker)?) {}

    /// None: the faces show no featured view.
    func featuredView(for marker: any MapMarker) -> (any MapFeaturingMarker)? { nil }

    // MARK: - MapCanvas: a marker hidden while its twin flies

    /// Hides or shows `marker` for a transition: the face's instance flag,
    /// drawn in the next frame — no stand-in (#2626 filmed no gap on the
    /// phone without one).
    func setMarkerHidden(_ hidden: Bool, for marker: any MapMarker) {
        guard let id = store.id(of: marker) else { return }
        if hidden { concealedIDs.insert(id) } else { concealedIDs.remove(id) }
        faces.setState(MapboxMarkerFeature.concealedKey, hidden, for: id, applied: nil)
    }

    // MARK: - Frames

    /// Runs `body` once the map has drawn its next frame — asking for one, as
    /// an idle map draws none, and giving up after 100 ms (a map off-window
    /// draws nothing), so no handover waits forever.
    func afterNextFrame(_ body: @escaping @MainActor () -> Void) {
        frameWaiters.append(body)
        map.triggerRepaint()
        frameWaitToken += 1
        let token = frameWaitToken
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(100))
            guard let self, self.frameWaitToken == token, !self.frameWaiters.isEmpty else { return }
            self.renderedFrame()
        }
    }

    /// The map drew a frame: whatever waited for it runs.
    func renderedFrame() {
        guard !frameWaiters.isEmpty else { return }
        let waiting = frameWaiters
        frameWaiters.removeAll()
        waiting.forEach { $0() }
    }
}

// MARK: - The marker store's host

extension MapboxCanvas: MapboxMarkerStoreHost {
    func didFirstDraw(_ markers: [any MapMarker]) {
        // `-map-icon-hud-log`: each marker the layer draws, its face's post
        // and kind — what a capture centres the map on.
        if LaunchArgument.mapIconHudLog.isPassed() {
            for marker in markers {
                guard let pin = MapsViewController.featuredPin(of: marker) else { continue }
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
