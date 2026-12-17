@preconcurrency import MapboxMaps
import QuartzCore

// The usage measure on the Mapbox map (#2935): each camera
// move from its start to its rest, with its cause — a site that moves the
// camera for a reason names it in `usageCause` first (a finger, a step, the
// calm camera's dip for a cut), any other is the app's — and a touch against
// the app's move. The screen decides where the events go (`onUsage`).

extension MapboxCanvas {
    private var usageCamera: MapUsageCameraWatch.Camera {
        let state = map.cameraState
        return MapUsageCameraWatch.Camera(pitch: Double(state.pitch), bearing: state.bearing, zoom: Double(state.zoom))
    }

    /// What tilts the map besides the app: two fingers only where the
    /// gesture is on, and the zoom (#2668).
    private var usageTilting: MapUsageCameraWatch.Tilting {
        MapUsageCameraWatch.Tilting(byFingers: mapView.gestures.options.pitchEnabled, followsZoom: true)
    }

    /// A move begins (`beginMoving`, every call): its cause opens a segment,
    /// or takes over the one under way.
    func usageMoveBegan() {
        let asked = usageCause
        usageCause = nil
        #if DEBUG
        debugOverlay?.cameraMoveBegan(cause: asked, fresh: movers == 0)
        #endif
        guard onUsage != nil, let cause = asked ?? (usageWatch.cause == nil ? .app : nil) else { return }
        let closed = usageWatch.began(cause, at: CACurrentMediaTime(), camera: usageCamera, tilting: usageTilting)
        if let closed { onUsage?(closed) }
    }

    /// The map is at rest (`endMoving`): the move's event. A tilt the
    /// viewer's zoom explains (the zoom tilt's curve) is theirs, not one
    /// they didn't ask for.
    func usageRested() {
        let now = CACurrentMediaTime()
        guard let event = usageWatch.rested(at: now, camera: usageCamera, tilting: usageTilting) else { return }
        onUsage?(event)
    }

    /// A finger landed on the map: a fight if the app's move is under way or
    /// just over.
    func usageTouched() {
        guard onUsage != nil, usageWatch.isFight(at: CACurrentMediaTime()) else { return }
        onUsage?(.fight)
    }

    /// The posts the faces show now, as the screen opens (#2935's
    /// "already seen at the previous opening").
    var usagePostsOnScreen: [String] {
        faces.drawnFaces().compactMap { (store.entry($0.id)?.marker as? MapAnnotation)?.pin.postID.rawValue }
    }
}
