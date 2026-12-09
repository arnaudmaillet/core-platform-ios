import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// The edge zoom on the Mapbox map (#2668, part 1, `-map-edge-zoom`): the
// recogniser on the map view, Mapbox's own gestures waiting for it to fail,
// the ruler over the map, and the camera it drives.

extension MapboxCanvas {
    /// Sets the edge zoom up, once (`init`, the flag on).
    ///
    /// ⚠️ ONE ZOOM AT A TIME: Mapbox's pan, pinch, rotation and quick zoom
    /// wait for the edge zoom's recogniser to fail. It fails at the
    /// touch-down outside the strips, so the map's gestures are not delayed
    /// there; in a strip it decides within 8 pt. Once it has begun, a second
    /// finger is ignored and the pinch never starts; a pinch already under
    /// way keeps the map (`edgeZoomMapGestureUnderWay`): the first wins.
    func installEdgeZoom() {
        let controller = MapEdgeZoomController()
        controller.host = self
        edgeZoom = controller
        let ruler = controller.ruler
        // The bubble names the angle once the map tilts (#2668, part 2).
        if zoomTilt != nil { ruler.tilt = { MapZoomTilt.pitch(atZoom: $0) } }
        ruler.logsReveal = LaunchArgument.mapEdgeZoomRevealLog.isPassed()
        ruler.frame = container.bounds
        ruler.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        ruler.addSubview(controller.accessibilityElement)
        ruler.onLayout = { [weak controller] in controller?.layout() }
        ruler.onWindow = { [weak controller] in controller?.didAppear() }
        container.addSubview(ruler)
        mapView.addGestureRecognizer(controller.recognizer)
        for gesture in mapGestures { gesture.require(toFail: controller.recognizer) }
        if LaunchArgument.mapEdgeZoomDemo.isPassed() {
            let outward = LaunchArgument.mapEdgeZoomDemo.value() == "out"
            Task { @MainActor [weak controller] in
                try? await Task.sleep(for: .seconds(5))
                await controller?.playDemo(outward: outward)
            }
        }
    }

    /// Mapbox's gestures that move the camera with a finger.
    private var mapGestures: [UIGestureRecognizer] {
        // `gestures` is implicitly unwrapped: bound, it would be optional.
        guard let gestures = mapView.gestures else { return [] }
        return [
            gestures.panGestureRecognizer, gestures.pinchGestureRecognizer,
            gestures.rotateGestureRecognizer, gestures.quickZoomGestureRecognizer,
        ]
    }

    /// Whether the map's screen is its stack's root: on a pushed map the
    /// left strip is the back swipe's.
    private var isStackRoot: Bool {
        var responder: UIResponder? = container
        while let current = responder, !(current is UIViewController) { responder = current.next }
        guard var screen = responder as? UIViewController else { return true }
        while let parent = screen.parent, !(parent is UINavigationController) { screen = parent }
        guard let stack = screen.parent as? UINavigationController else { return true }
        return stack.viewControllers.first === screen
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

    var edgeZoomLeftEdgeZooms: Bool { MapEdgeZoomStrips.leftEdgeZooms(isStackRoot: isStackRoot) }

    var edgeZoomMapGestureUnderWay: Bool {
        mapGestures.contains { MapEdgeZoomArbitration.isUnderWay($0.state) }
    }

    /// The zoom about the centre of the visible map — the area between the
    /// bars: what the viewer looks at stays put. The camera's bounds clamp it
    /// (`maxZoom`, the depth ceiling).
    func edgeZoomApply(_ zoom: Double) {
        // A camera held still for 2 s is called at rest (`watchForLostRest`):
        // a thumb that paused on the strip moves the map again.
        if movers == 0 { beginMoving() }
        let band = edgeZoomBand
        let anchor = CGPoint(x: container.bounds.midX, y: (band.lowerBound + band.upperBound) / 2)
        // With the zoom tilt (#2668), the zoom's pitch in the same set, about
        // the same anchor: one camera change, nothing left to correct.
        map.setCamera(to: CameraOptions(
            anchor: mapView.convert(anchor, from: container), zoom: CGFloat(zoom), pitch: tiltPitch(forEdgeZoom: zoom)
        ))
    }

    /// Moving, as for a pinch: calm motion (#2599) holds its pick, the
    /// faces reflow (#2628), the featured view follows (#2629). A grab on the
    /// ruler is the viewer zooming the map themselves, as a pinch is: the
    /// map hears it as one (#2712 — a selection's camera is not restored over
    /// a zoom the viewer chose).
    func edgeZoomWillMove() {
        countryLayer.onMapGesture?()
        snappedNav?.zoomGestureBegan() // Always free (#2803).
        beginMoving()
    }

    func edgeZoomDidRest() {
        guard movers > 0 else { return }
        endMoving()
    }
}
