import CoreGraphics
import CoreLocation
@preconcurrency import MapboxMaps

// Where a coordinate stands once a long glide has carried it off the screen
// (#3213).
//
// ⚠️ MAPBOX'S `point(for:)` SAYS (-1, -1) PAST AN EDGE. A glide is followed by
// its lift's centre, which leaves the screen after half a width: read from
// (-1, -1), what a sideways fling had left to run was wrong by hundreds of
// points, and its post was never heard as it slowed.

extension MapFacesFrame {
    /// Mapbox's answer for a coordinate past the view's edges.
    static let pastEdge = CGPoint(x: -1, y: -1)

    /// Where `coordinate` stands in the view, or past its edges: `map`'s own
    /// answer when it has one, or this frame's matrices, moved by what the map
    /// moved since the frame was drawn. Pure.
    func point(for coordinate: CLLocationCoordinate2D, map: (CLLocationCoordinate2D) -> CGPoint) -> CGPoint {
        let answer = map(coordinate)
        guard answer == Self.pastEdge else { return answer }
        let far = project(MapFaceAnchor(coordinate))
        // Behind a tilted camera or past the globe's horizon: nowhere.
        guard far.visibility > 0 else { return answer }
        let centre = CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        let was = project(MapFaceAnchor(centre)).point, now = map(centre)
        guard now != Self.pastEdge else { return far.point }
        return CGPoint(x: far.point.x + now.x - was.x, y: far.point.y + now.y - was.y)
    }
}

extension MapboxCanvas {
    /// Where `coordinate` stands in the map's view, or past its edges.
    func glidePoint(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let map: MapboxMap = self.map
        return faces.lastFrame?.point(for: coordinate) { map.point(for: $0) } ?? map.point(for: coordinate)
    }

    /// What `lift`'s glide has left to run.
    func remainingGlide(_ lift: MapFreeNavGlide.Lift) -> CGVector {
        lift.remaining(centreNow: glidePoint(for: lift.centre))
    }
}
