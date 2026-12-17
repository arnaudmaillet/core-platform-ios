@preconcurrency import MapboxMaps
import UIKit

// The double tap on the Mapbox map's ground (#2924): one zoom level in about
// the tap, as Apple's and Google's maps do — no mode, no wave, no frame.

extension MapboxCanvas {
    /// Adds the double tap (`installSnappedNav`). It begins only on the
    /// map's ground: a tap on a face opens its post at once, as ever — the
    /// faces' tap never waits for this one.
    func installDoubleTapZoom() {
        let doubleTap = MapGroundDoubleTapRecognizer(target: self, action: #selector(groundDoubleTapped(_:)))
        doubleTap.numberOfTapsRequired = 2
        doubleTap.delegate = doubleTapDelegate
        doubleTapDelegate.canvas = self
        mapView.addGestureRecognizer(doubleTap)
    }

    /// The second tap lifted on the ground, quickly and in place: the quick
    /// zoom's double tap (its second touch held or slid, #2941) is left
    /// alone, even when it zoomed nothing.
    @objc func groundDoubleTapped(_ recognizer: MapGroundDoubleTapRecognizer) {
        guard recognizer.state == .ended, recognizer.secondPressWasQuick, !quickZoomUnderWay,
              edgeZoom?.quickRecognizer.tookLastSecondTouch != true else { return }
        zoomIn(at: recognizer.location(in: mapView))
    }

    /// One zoom level in about `point`.
    func zoomIn(at point: CGPoint) {
        let zoom = MapboxCameraMath.clamp(Double(map.cameraState.zoom) + Self.doubleTapZoom)
        onUsage?(.doubleTapped(zoom: Double(map.cameraState.zoom)))
        usageCause = .finger
        // `-map-free-nav` (DEBUG): the viewer's zoom frees the map, as a
        // pinch does — no face heard on the move.
        if MapFlags.freeNav { snappedNav.zoomGestureBegan() }
        move(
            to: CameraOptions(anchor: point, zoom: CGFloat(zoom)),
            motion: .ease(duration: Self.doubleTapZoomDuration, curve: .easeOut), automatic: false
        )
    }

    /// The double tap's zoom: one level, in 0.3 s.
    static let doubleTapZoom = 1.0
    static let doubleTapZoomDuration: TimeInterval = 0.3
}

/// The ground's double tap: it keeps how long the second touch was down, so
/// the quick zoom's double tap — whose second touch holds, then drags — never
/// zooms in.
final class MapGroundDoubleTapRecognizer: UITapGestureRecognizer {
    /// The longest a quick second tap stays down, in seconds: held longer,
    /// it is the quick zoom's (#2941).
    static let quickPress: TimeInterval = MapQuickZoomRule.holdToBegin
    private var pressedAt: TimeInterval = 0
    private(set) var secondPressWasQuick = false

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        pressedAt = touches.first?.timestamp ?? 0
        super.touchesBegan(touches, with: event)
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        let liftedAt = touches.first?.timestamp ?? pressedAt
        secondPressWasQuick = liftedAt - pressedAt <= Self.quickPress
        super.touchesEnded(touches, with: event)
    }

    override func reset() {
        super.reset()
        secondPressWasQuick = false
    }
}

/// Lets the double tap begin only on the map's ground, never on a face, and
/// recognise alongside the map's own gestures.
@MainActor
final class MapGroundDoubleTapDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var canvas: MapboxCanvas?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let canvas else { return false }
        return canvas.faceHit(at: gestureRecognizer.location(in: canvas.mapView)) == nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
