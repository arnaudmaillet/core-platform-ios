import CoreLocation
import Foundation

/// Where `MapClusterEngine` measures a pin for its collisions, in map points
/// (#2612): the flat Web Mercator world (`mercator`, every engine at a city's
/// zoom, and MapKit always), or the globe as the screen shows it.
///
/// ⚠️ ON THE GLOBE A MERCATOR GRID IS NOT SCREEN DISTANCE. Mapbox draws the
/// world as a globe below zoom ~6: toward its rim the screen foreshortens
/// (two pins a cell apart on the flat map stand on each other), and away from
/// the equator Mercator stretches what the globe does not. Measured on the
/// globe instead (`MapGlobeProjection`), the engine's cell — the marker's side
/// in screen points — means the screen again, so markers never stand on each
/// other at the rim. Only the collisions read these positions: a group still
/// stands at its members' centroid on the map.
struct MapClusterPositions: Sendable, Equatable {
    /// The globe the screen shows; nil: the flat world.
    let globe: MapGlobeProjection?

    static let mercator = MapClusterPositions(globe: nil)

    /// Where `coordinate` is measured.
    func point(for coordinate: CLLocationCoordinate2D) -> MapPoint {
        guard let globe else { return MapPoint(coordinate) }
        return globe.point(for: coordinate)
    }
}

/// The globe Mapbox draws at world zoom, as an orthographic view from above
/// its centre, in the units the clustering measures in (#2612).
///
/// At the centre it matches the flat map's scale exactly — Mapbox keeps the
/// two continuous there, which is what lets the globe hand over to Mercator
/// without a jump — so a pin's distance from the centre is what the flat
/// map would say near it, and less and less toward the rim, as on screen.
/// A pin on the far side is set apart (`farSideOffset`), never grouped with
/// one in sight. An approximation of Mapbox's perspective globe, close enough
/// for spacing markers: the camera looks straight down, and markers within a
/// few cells of each other are what it decides.
struct MapGlobeProjection: Sendable, Equatable {
    /// The coordinate at the screen's centre.
    let center: CLLocationCoordinate2D

    /// The globe hands over to the flat map around this zoom on Mapbox: below
    /// it the screen is curved and the clustering measures on the globe.
    static let flatFromZoom: Double = 6

    /// Where the far side goes: well outside the world's square, so no pin
    /// out of sight shares a cell with one in sight.
    static let farSideOffset = WebMercator.worldSide * 4

    static func == (lhs: MapGlobeProjection, rhs: MapGlobeProjection) -> Bool {
        lhs.center.latitude == rhs.center.latitude && lhs.center.longitude == rhs.center.longitude
    }

    /// `coordinate` on the globe, in map points about the centre's own.
    func point(for coordinate: CLLocationCoordinate2D) -> MapPoint {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return MapPoint(coordinate) }
        if let visible = visiblePoint(for: coordinate) { return visible }
        let flat = MapPoint(coordinate)
        return MapPoint(x: flat.x + Self.farSideOffset, y: flat.y + Self.farSideOffset)
    }

    /// `coordinate` on the globe, in map points about the centre's own; nil
    /// past the horizon (and for an invalid coordinate) — what the packed
    /// markers' placement culls (`PlacementProjection.globe`).
    func visiblePoint(for coordinate: CLLocationCoordinate2D) -> MapPoint? {
        let origin = MapPoint(center)
        guard CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        let phi = coordinate.latitude * .pi / 180
        let phi0 = center.latitude * .pi / 180
        let deltaLambda = (coordinate.longitude - center.longitude) * .pi / 180
        let cosC = sin(phi0) * sin(phi) + cos(phi0) * cos(phi) * cos(deltaLambda)
        guard cosC > 0 else { return nil }
        // The flat map's local scale at the centre, in map points per radian
        // of arc: Mercator stretches by sec φ₀ there.
        let radius = WebMercator.worldSide / (2 * .pi) / max(cos(phi0), 0.01)
        let east = radius * cos(phi) * sin(deltaLambda)
        let north = radius * (cos(phi0) * sin(phi) - sin(phi0) * cos(phi) * cos(deltaLambda))
        return MapPoint(x: origin.x + east, y: origin.y - north)
    }
}
