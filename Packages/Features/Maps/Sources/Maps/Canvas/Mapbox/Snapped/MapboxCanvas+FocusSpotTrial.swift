// ⚠️ THE WHOLE FILE: DEBUG only — the focus spot's trial (#2942).
#if DEBUG
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The focus spot's trial on the Mapbox map (#2942): the height the launch
// asks for, then the dashboard's choice live — the next step and the next
// rest read it (`snappedFocusSpot`), and the heard post glides there once.

extension MapboxCanvas {
    /// Sets the trial up, once (`init`, after the navigator). With
    /// `-map-focus-spot <share> [seconds]`, the heard post also glides to the
    /// spot that long after launch (9 s by default), for the captures.
    func installFocusSpotTrial() {
        let follower = MapFocusSpotFollower { [weak self] trial in self?.applyFocusSpot(trial) }
        snappedNav.tuning.focusSpotHeight = follower.launch.height
        follower.observe()
        focusSpotFollower = follower
        guard LaunchArgument.mapFocusSpot.isPassed() else { return }
        let delay = LaunchArgument.mapFocusSpot.value(at: 2).flatMap(Double.init) ?? Self.focusSpotCaptureDelay
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            self?.glideFocusToSpot()
        }
    }

    /// How long after launch a capture's heard post glides to the spot, by
    /// default.
    static let focusSpotCaptureDelay: TimeInterval = 9

    /// A new height, live: the snapped map's heard post glides to it once.
    func applyFocusSpot(_ trial: MapFocusSpotTrial) {
        snappedNav.tuning.focusSpotHeight = trial.height
        print("MAPFACES focus spot \(trial.rawValue) %")
        glideFocusToSpot()
    }

    /// The focused post's face, drawn now, glides onto the focus spot: the
    /// step's own glide (`snappedGlide`), without its comfort zone.
    func glideFocusToSpot() {
        let navigator = snappedNav
        guard !navigator.mode.isFree, movers == 0, let id = navigator.focusedID,
              let face = snappedCandidates().first(where: { $0.id == id }) else {
            return print("MAPFACES focus glide: nothing focused at rest")
        }
        let spot = snappedFocusSpot
        print("MAPFACES focus glide \(id) from \(face.centre) to \(spot) free=\(topThreeViewport)")
        let centre = CGPoint(
            x: mapView.bounds.midX + face.centre.x - spot.x, y: mapView.bounds.midY + face.centre.y - spot.y
        )
        let holds = faces.lastLayout?.entries.contains { $0.id == id } ?? false
        if holds { faces.holdLayout() } else { faces.releaseLayout() }
        mapView.camera.cancelAnimations()
        usageCause = .app
        move(
            to: CameraOptions(center: map.coordinate(for: centre)),
            motion: .ease(duration: navigator.tuning.stepGlide, curve: .easeOut), holdsFaces: holds
        )
    }
}
#endif
