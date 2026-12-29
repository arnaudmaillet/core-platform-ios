import CoreLocation
import CoreModels
import Foundation

// The posts past the screen's edges on the map screen (#3213,
// `MapAheadPosts`): markers like the others, so a glide finds its post laid
// out, dressed and heard where it stops.

extension MapsViewController {
    /// Once (`configureMapView`).
    func installAheadPosts() {
        (canvas as? MapboxCanvas)?.glidePosts = self
        viewModel.ahead.onChange = { [weak self] in self?.reconcileMarkers() }
    }

    /// The posts drawn past the map's own. None in the wide views where the
    /// faces are grouped by place (#3161): a post off the screen would take a
    /// seat in a ring on it.
    var aheadPins: [MapPin] {
        mvp.places.scale.naming == nil ? viewModel.aheadPins : []
    }

    /// `post`, on the map ahead of the map's own answer.
    func aheadPin(_ post: PostID) -> MapPin? {
        aheadPins.first { $0.postID == post }
    }
}

extension MapsViewController: MapGlidePosts {
    func glideArrives(at arrival: MapRegion, near: MapRect) async -> Bool {
        guard mvp.places.scale.naming == nil, !isGuestLocked else { return false }
        let circle = Self.viewport(of: near, like: arrival)
        return await viewModel.arrives(at: Self.viewport(showing: arrival), near: circle)
    }

    func glideKnows(at arrival: MapRegion, near: MapRect) -> Bool {
        guard mvp.places.scale.naming == nil else { return false }
        return viewModel.ahead.knows(Self.viewport(of: near, like: arrival), at: Self.viewport(showing: arrival))
    }

    /// `rect`, at the server zoom of a map showing `region`.
    private static func viewport(of rect: MapRect, like region: MapRegion) -> MapViewport {
        let low = MapPoint(x: rect.minX, y: rect.maxY).coordinate
        let high = MapPoint(x: rect.maxX, y: rect.minY).coordinate
        return MapViewport(
            swLat: low.latitude, swLng: low.longitude, neLat: high.latitude, neLng: high.longitude,
            zoomLevel: MapViewport.zoomLevel(forLongitudeSpan: region.span.longitudeDelta)
        )
    }
}
