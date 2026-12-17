import UIKit

// The map teaches by playing it (#2940) on the Mapbox map: the ghost thumb
// drives the swipe's own scrub (`MapSnappedNavigator.ghostScrub`), from the
// focused face toward its nearest neighbour, the way a finger steps onto it
// (the swipe points the way, #2982); the viewer's steps end its lesson; the
// viewer's pinches bring the edge zoom's hint at the third.

extension MapboxCanvas: MapGhostHost {
    /// Sets the teacher up, once (`init`, after snapped navigation).
    func installTeaching() {
        teacher.host = self
        #if DEBUG
        teacher.playIfAsked()
        #endif
    }

    var ghostStage: UIView { container }

    /// From the focused face, the way a finger would slide to step onto the
    /// nearest face drawn — only with the map snapped and at rest, nothing
    /// scrubbed or zoomed under way. Never on the free map
    /// (`-map-free-nav`): no step to teach.
    func ghostRoute() -> MapGhostRoute? {
        let navigator = snappedNav
        guard !MapFlags.freeNav, movers == 0, !navigator.mode.isFree, !navigator.isFlying, navigator.scrubTarget == nil,
              edgeZoom?.isMoving != true, let focused = navigator.focusedID else { return nil }
        let candidates = snappedCandidates()
        guard let face = candidates.first(where: { $0.id == focused }),
              let route = MapGhostRoute.toward(nearestTo: face, among: candidates) else { return nil }
        return MapGhostRoute(
            origin: mapView.convert(route.origin, to: container), way: route.way, neighbour: route.neighbour
        )
    }

    func ghostScrub(translation: CGVector) {
        snappedNav.ghostScrub(translation: translation)
    }

    func ghostLift() {
        snappedNav.ghostLifted()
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
