import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The thumb zooms on the Mapbox map (#2668, part 1; #2941): the edge zoom's
// recogniser on the map view, Mapbox's own gestures waiting for it to fail,
// the quick zoom's, the ruler over the map, VoiceOver's "Zoom" (#2842, 0018
// Q6), and the camera they drive.

extension MapboxCanvas {
    /// Sets the zoom up, once (`init`): the thumb's gesture, its ruler and
    /// VoiceOver's "Zoom".
    ///
    /// ⚠️ ONE ZOOM AT A TIME: Mapbox's pan, pinch and rotation wait for the
    /// edge zoom's recogniser to fail. It fails at the touch-down outside
    /// the strip's bezel half, so the map's gestures are not delayed there;
    /// in it, it decides within 12 pt. Once it has begun, a second finger is
    /// ignored and the pinch never starts; a pinch or the quick zoom already
    /// under way keeps the map (`edgeZoomMapGestureUnderWay`): the first
    /// wins. A double tap's second touch is the quick zoom's, never the edge
    /// zoom's.
    func installEdgeZoom() {
        let controller = MapEdgeZoomController()
        controller.host = self
        controller.quickRecognizer.delegate = quickZoomDelegate
        controller.quickRecognizer.isGround = { [weak self] point in self?.faceHit(at: point) == nil }
        quickZoomDelegate.canvas = self
        controller.onGrabEnded = { [weak self] seconds in self?.onUsage?(.edgeZoomGrabbed(seconds: seconds)) }
        edgeZoom = controller
        let ruler = controller.ruler
        // The bubble names the angle once the map tilts (#2668, part 2).
        ruler.tilt = { MapZoomTilt.pitch(atZoom: $0) }
        ruler.logsReveal = LaunchArgument.mapsEdgeZoomRevealLog.isPassed()
        controller.install(over: container, gestureOn: mapView, holding: mapGestures)
        if LaunchArgument.mapsEdgeZoomDemo.isPassed() {
            let outward = LaunchArgument.mapsEdgeZoomDemo.value() == "out"
            Task { @MainActor [weak controller] in
                try? await Task.sleep(for: .seconds(5))
                await controller?.playDemo(outward: outward)
            }
        }
    }

    /// Mapbox's gestures that move the camera with a finger (its quick zoom
    /// is off, `configureMapView`).
    private var mapGestures: [UIGestureRecognizer] {
        // `gestures` is implicitly unwrapped: bound, it would be optional.
        guard let gestures = mapView.gestures else { return [] }
        return [gestures.panGestureRecognizer, gestures.pinchGestureRecognizer, gestures.rotateGestureRecognizer]
    }

    /// Whether the quick zoom is under way.
    var quickZoomUnderWay: Bool {
        edgeZoom.map { MapEdgeZoomArbitration.isUnderWay($0.quickRecognizer.state) } ?? false
    }
}

/// The quick zoom's delegate (#2941): it begins only where the double tap
/// does, on the ground, and recognises alongside the map's own gestures.
@MainActor
final class MapQuickZoomDelegate: NSObject, UIGestureRecognizerDelegate {
    weak var canvas: MapboxCanvas?

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let canvas, let quick = gestureRecognizer as? MapQuickZoomRecognizer else { return false }
        return canvas.faceHit(at: quick.anchor) == nil
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}

extension MapboxCanvas: MapEdgeZoomHost {
    var edgeZoomCurrent: Double { Double(map.cameraState.zoom) }

    var edgeZoomBounds: ClosedRange<Double> {
        let bounds = map.cameraBounds
        let low = Double(bounds.minZoom)
        return low...max(low, Double(bounds.maxZoom))
    }

    /// Under the top bar's items (the safe area's top), above the tab bar —
    /// and above the filter pills, when the screen says where they start.
    var edgeZoomBand: ClosedRange<CGFloat> {
        let top = container.safeAreaInsets.top
        var bottom = container.bounds.height - container.safeAreaInsets.bottom
        if let chrome = edgeZoomBottomChrome?() { bottom = min(bottom, chrome) }
        return top...max(top, bottom)
    }

    var edgeZoomMapGestureUnderWay: Bool {
        mapGestures.contains { MapEdgeZoomArbitration.isUnderWay($0.state) } || quickZoomUnderWay
    }

    /// The heard face's true point now (#3066): its coordinate on the
    /// screen, not where it drifted toward the centre — the edge zoom reads
    /// it once at the grab and zooms about it, so the map grows and shrinks
    /// round the face. Nil while the map is free: no face heard.
    var edgeZoomHeardAnchor: CGPoint? {
        guard !focusIsFree, let id = faces.topIDs.first, let record = faces.model.records[id] else { return nil }
        return map.point(for: record.drawnCoordinate)
    }

    /// The zoom about `anchor`, the quick zoom's double tap or the heard
    /// face's point, which stays put; else about the centre of the visible
    /// map, the area between the bars, which stays put. The camera's bounds clamp it (`maxZoom`, the
    /// depth ceiling). The tilt follows the zoom in the same set (#2923's
    /// revision).
    func edgeZoomApply(_ zoom: Double, about anchor: CGPoint?) {
        // A camera held still for 2 s is called at rest (`watchForLostRest`):
        // a thumb that paused on the strip moves the map again.
        if movers == 0 { beginMoving() }
        let band = edgeZoomBand
        let visibleCentre = CGPoint(x: container.bounds.midX, y: (band.lowerBound + band.upperBound) / 2)
        let point = anchor ?? mapView.convert(visibleCentre, from: container)
        // The zoom tilt (#2668): the zoom's pitch in the same set, about the
        // same anchor — one camera change, nothing left to correct.
        map.setCamera(to: CameraOptions(
            anchor: point, zoom: CGFloat(zoom), pitch: CGFloat(MapZoomTilt.pitch(atZoom: zoom))
        ))
    }

    /// Moving, as for a pinch: calm motion (#2599) holds its pick, the
    /// faces reflow (#2628), the featured view follows (#2629). A grab on the
    /// ruler is the viewer zooming the map themselves, as a pinch is: the
    /// map hears it as one (#2712 — a selection's camera is not restored over
    /// a zoom the viewer chose).
    func edgeZoomWillMove(about anchor: MapEdgeZoomAnchor?) {
        countryLayer.onMapGesture?()
        // The viewer zooms the map: the faces are laid again (#2863).
        faces.releaseLayout()
        livePreviewOver()
        // The quick zoom and the edge zoom free the map, as a pinch does: no
        // face heard on the move — but the edge zoom about the heard face
        // keeps it heard through the zoom and after it (#3066).
        if anchor?.freesTheMap ?? true { focusNav.viewerMoved() }
        usageCause = .finger
        beginMoving()
    }

    func edgeZoomDidRest() {
        guard movers > 0 else { return }
        endMoving()
    }

    /// A pinch of the viewer's begins: its zoom is noted.
    func pinchBegan() {
        pinchStartZoom = Double(map.cameraState.zoom)
    }

    /// A pinch of the viewer's ended: the edge zoom's hint comes after the
    /// third that zoomed (`MapEdgeZoomHint.pinched`).
    func pinchEnded() {
        guard let start = pinchStartZoom else { return }
        pinchStartZoom = nil
        edgeZoom?.pinchEnded(zoomChange: Double(map.cameraState.zoom) - start)
    }
}
