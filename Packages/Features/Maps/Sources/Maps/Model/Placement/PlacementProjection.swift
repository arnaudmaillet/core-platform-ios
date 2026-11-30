import CoreGraphics
import Foundation

/// Where an anchor lands on the screen: the camera's projection, handed to
/// the engine as a function so the engine never knows which map draws.
///
/// Step 9 hands it the renderer's CPU projection (the same matrices the
/// vertex shader uses); the tests hand it the flat Mercator one below.
struct PlacementProjection: Sendable {
    /// The screen point `anchor` projects to, in points; nil when it is not
    /// visible (past the globe's horizon).
    let screenPoint: @Sendable (MapPoint) -> CGPoint?

    init(_ screenPoint: @escaping @Sendable (MapPoint) -> CGPoint?) {
        self.screenPoint = screenPoint
    }

    /// The flat map: `origin` (the map point at the screen's top-left) maps to
    /// (0, 0), and every map point is `pointsPerMapPoint` screen points wide.
    /// A pan changes `origin` only, so it translates every anchor alike.
    static func mercator(origin: MapPoint, pointsPerMapPoint: Double) -> PlacementProjection {
        PlacementProjection { anchor in
            CGPoint(
                x: (anchor.x - origin.x) * pointsPerMapPoint,
                y: (anchor.y - origin.y) * pointsPerMapPoint
            )
        }
    }

    /// The globe seen from above `globe.center`, which lands on `screenCentre`
    /// at the flat map's scale there (`MapGlobeProjection`); the far side is
    /// not visible.
    static func globe(
        _ globe: MapGlobeProjection, screenCentre: CGPoint, pointsPerMapPoint: Double
    ) -> PlacementProjection {
        let origin = MapPoint(globe.center)
        return PlacementProjection { anchor in
            guard let point = globe.visiblePoint(for: anchor.coordinate) else { return nil }
            return CGPoint(
                x: screenCentre.x + (point.x - origin.x) * pointsPerMapPoint,
                y: screenCentre.y + (point.y - origin.y) * pointsPerMapPoint
            )
        }
    }
}
