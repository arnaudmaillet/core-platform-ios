import DesignSystem
@preconcurrency import MapboxMaps
import Transitions
import UIKit

// The long-pressed face comes onto the reticle (#3064, the owner's device
// check 2026-12-21, variant A: « Je valide A »). The menu of a face drawn in
// Metal had no view to grow out of and opened beside it, "a bit anywhere":
// the viewer could not tell which face it belonged to. Now the press glides
// the camera so the face's true point stands on the focus spot, the face is
// heard — halo, tether and sound, as any heard face — and its menu opens
// right under it (`MapFaceMenuAnchor`), always at the same place on the
// screen. A face already on the reticle moves nothing. After the menu, it
// stays heard: it is under the reticle.

/// The pressed face's glide onto the reticle. Pure.
enum MapPressedFaceGlide {
    /// The glide's length: about the hero's, on its curve
    /// (`ZoomFlightSpring.timing`, which never overshoots).
    static let duration: TimeInterval = 0.3
    /// A face whose true point stands this near the focus spot already
    /// stands on the reticle, in points: the ring's radius.
    static let onReticle = CGFloat(MapFreeNavReticle.ringDiameter) / 2

    /// How far the camera's centre moves on the screen to bring `point`
    /// onto `spot`; nil when it stands on the reticle already.
    static func shift(bringing point: CGPoint, onto spot: CGPoint) -> CGVector? {
        let shift = CGVector(dx: point.x - spot.x, dy: point.y - spot.y)
        return hypot(shift.dx, shift.dy) <= onReticle ? nil : shift
    }
}

extension MapboxCanvas {
    /// Brings face `id` onto the reticle and hears it (#3064): the camera
    /// glides ~0.3 s on the hero's curve — jumps under Reduce Motion — so its
    /// true point stands on the focus spot. `arrived` runs once it stands
    /// there: at once when it already did.
    func bringOntoReticle(_ id: String, arrived: @escaping @MainActor () -> Void) {
        // The finger that presses may be looking too, a glide just caught
        // (#3249): the next look would give this post up on its way.
        livePreviewOver()
        livePreview.cancel()
        guard let record = faces.model.records[id] else { return arrived() }
        // Heard now, unless it is already: its sound plays on.
        if focusIsFree || faces.topIDs.first != id { focusNav.hear(id) }
        guard let shift = MapPressedFaceGlide.shift(bringing: map.point(for: record.drawnCoordinate), onto: focusSpot) else {
            return arrived()
        }
        let centre = map.point(for: map.cameraState.center)
        let target = map.coordinate(for: CGPoint(x: centre.x + shift.dx, y: centre.y + shift.dy))
        guard !MotionPreference.reducesMotion else {
            move(to: CameraOptions(center: target), motion: .instant)
            return arrived()
        }
        // The app's move, as `move(to:motion:)` makes one: the faces' layout
        // held (#2863, the zoom kept), the edge zoom's glide giving way.
        faces.holdLayout()
        edgeZoom?.interrupt()
        beginMoving()
        faces.setReticleAway(true)
        let animator = mapView.camera.makeAnimator(
            duration: MapPressedFaceGlide.duration,
            timingParameters: ZoomFlightSpring.timing
        ) { transition in
            transition.center.toValue = target
        }
        animator.addCompletion { [weak self] _ in
            // UIKit's property animator: on the main queue.
            MainActor.assumeIsolated {
                self?.endMoving()
                arrived()
            }
        }
        animator.startAnimation()
    }
}
