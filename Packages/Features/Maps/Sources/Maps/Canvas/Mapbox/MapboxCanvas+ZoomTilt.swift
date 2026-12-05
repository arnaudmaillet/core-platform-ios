@preconcurrency import MapboxMaps
import UIKit

// The tilt that follows the zoom on the Mapbox map (#2668, part 2,
// `-map-zoom-tilt`): the rule applied after every camera change, the anchor
// it keeps, and the 3D buildings while tilted.

extension MapboxCanvas {
    /// Sets the rule up, once (`init`, the flag on).
    ///
    /// ⚠️ THE VIEWER STILL CANNOT TILT BY HAND: `pitchEnabled` stays off. The
    /// pitch is the zoom's (`MapZoomTilt`), set by `MapZoomTiltDriver` after
    /// every camera change — the camera-changed signal covers the pinch, the
    /// quick zoom, every animation and every instant move. The edge zoom
    /// sets its pitch with its zoom, in one camera set (`edgeZoomApply`).
    func installZoomTilt() {
        let driver = MapZoomTiltDriver(camera: self)
        zoomTilt = driver
        map.onCameraChanged.observe { [weak self] _ in
            guard let self else { return }
            zoomTilt?.cameraChanged(anchor: tiltGestureAnchor())
        }.store(in: &cancelables)
        // The fingers' anchor, read right after Mapbox's own handler moved
        // the camera (its target was added first).
        guard let gestures = mapView.gestures else { return }
        gestures.pinchGestureRecognizer.addTarget(self, action: #selector(tiltGestureMoved(_:)))
        gestures.quickZoomGestureRecognizer.addTarget(self, action: #selector(tiltGestureMoved(_:)))
    }

    /// A pinch or a quick zoom moved: the pitch follows at once, about the
    /// point that gesture zooms about.
    @objc private func tiltGestureMoved(_ recognizer: UIGestureRecognizer) {
        if recognizer === mapView.gestures.quickZoomGestureRecognizer, recognizer.state == .began {
            tiltQuickZoomAnchor = recognizer.location(in: mapView)
        }
        zoomTilt?.cameraChanged(anchor: tiltGestureAnchor())
    }

    /// The point a running zoom gesture keeps still, in the map view: the
    /// pinch's fingers, or where the quick zoom began (Mapbox's own anchors,
    /// `PinchGestureHandler`, `QuickZoomGestureHandler`) — so the ground under
    /// the fingers stays there while the map tilts. Nil: the camera's centre
    /// (an animation's target, an instant move).
    func tiltGestureAnchor() -> CGPoint? {
        guard let gestures = mapView.gestures else { return nil }
        let pinch = gestures.pinchGestureRecognizer
        if MapEdgeZoomArbitration.isUnderWay(pinch.state), pinch.numberOfTouches == 2 {
            return pinch.location(in: mapView)
        }
        if MapEdgeZoomArbitration.isUnderWay(gestures.quickZoomGestureRecognizer.state) {
            return tiltQuickZoomAnchor
        }
        return nil
    }

    /// `target` as the rule wants it: an instant move takes its zoom's pitch
    /// in the same set; an animation takes none, and the rule tilts it frame
    /// by frame from the zoom it is at (Mapbox's fly would otherwise ease
    /// the pitch on its own clock, 45° high over a zoomed-out flight). The
    /// flag off: the target as asked.
    func tiltedTarget(_ target: CameraOptions, instant: Bool) -> CameraOptions {
        guard zoomTilt != nil else { return target }
        var tilted = target
        if instant {
            let zoom = target.zoom.map(Double.init) ?? Double(map.cameraState.zoom)
            tilted.pitch = CGFloat(MapZoomTilt.pitch(atZoom: zoom))
        } else {
            tilted.pitch = nil
        }
        return tilted
    }

    /// The pitch the edge zoom sets with `zoom`; nil with the rule off.
    func tiltPitch(forEdgeZoom zoom: Double) -> CGFloat? {
        zoomTilt == nil ? nil : CGFloat(MapZoomTilt.pitch(atZoom: zoom))
    }
}

extension MapboxCanvas: MapZoomTiltCamera {
    var tiltZoom: Double { Double(map.cameraState.zoom) }
    var tiltPitch: Double { Double(map.cameraState.pitch) }

    func setTiltPitch(_ pitch: Double, anchor: CGPoint?) {
        map.setCamera(to: CameraOptions(anchor: anchor, pitch: CGFloat(pitch)))
    }

    /// The buildings come up with the tilt and go once flat (the base's
    /// `tiltObjects(shown:)`), with the landmarks, the trees and the facades the
    /// launch's `-mapbox-3d` level asks for (#2747). Standard draws them only
    /// from about zoom 15, so the switch at 1° (zoom ≈ 13.7) is never seen.
    ///
    /// ⚠️ ONE KEY AT A TIME: `setStyleImportConfigProperties` with only the 3D
    /// keys put the rest of the import back to Standard's defaults on the
    /// simulator (Mapbox 11.36) — the faded theme, the night light and the
    /// hidden points of interest all came back. The single-key setter, which
    /// the light switch already uses, leaves the others alone.
    func setTiltObjects(_ shown: Bool) {
        guard isStyleLoaded else { return }
        for (key, value) in style.tiltObjects(shown: shown).sorted(by: { $0.key < $1.key }) {
            do {
                try map.setStyleImportConfigProperty(for: MapboxBaseStyle.importID, config: key, value: value.any)
            } catch {
                print("[mapbox] 3D objects: \(key) not taken: \(error)")
            }
        }
    }
}
