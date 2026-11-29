import CoreLocation
import UIKit

// The map's own geometry (#2611): the values the map feature and its engine
// (`MapCanvas`) speak in, so no MapKit or Mapbox type crosses the seam. Each
// mirrors the shape of the MapKit value it replaced, so the arithmetic that
// reads them did not change.

/// A point on the flat Web Mercator world, in map points: the world is a
/// square `WebMercator.worldSide` wide, x growing east from the antimeridian,
/// y growing south from the top of the projection. The same units as
/// MapKit's `MKMapPoint`, so every distance the clustering measures in them
/// is unchanged.
struct MapPoint: Equatable {
    var x: Double
    var y: Double

    init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }

    /// The point a coordinate projects to (`WebMercator.point(for:)`).
    init(_ coordinate: CLLocationCoordinate2D) {
        self = WebMercator.point(for: coordinate)
    }

    /// The coordinate this point stands on (`WebMercator.coordinate(for:)`).
    var coordinate: CLLocationCoordinate2D { WebMercator.coordinate(for: self) }
}

/// A rectangle of the Web Mercator world, in map points.
struct MapRect: Equatable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    /// The whole world.
    static let world = MapRect(x: 0, y: 0, width: WebMercator.worldSide, height: WebMercator.worldSide)

    var minX: Double { x }
    var minY: Double { y }
    var maxX: Double { x + width }
    var maxY: Double { y + height }
    var midX: Double { x + width / 2 }
    var midY: Double { y + height / 2 }

    /// Whether `point` lies inside, edges included — `MKMapRect.contains`'s
    /// answer, which a negative size never satisfies.
    func contains(_ point: MapPoint) -> Bool {
        point.x >= minX && point.x <= maxX && point.y >= minY && point.y <= maxY
    }

    /// The visible rect of a view `size` wide that frames this rect in the
    /// part of it left inside `insets`: the scale that fits it there, its
    /// centre on the band's — what `MapCanvas.fit(_:insets:motion:)` shows,
    /// on any engine. Pure.
    func fitting(in size: CGSize, insets: UIEdgeInsets) -> MapRect {
        let band = CGSize(
            width: max(size.width - insets.left - insets.right, 1),
            height: max(size.height - insets.top - insets.bottom, 1)
        )
        let scale = max(width / band.width, height / band.height)
        return MapRect(
            x: midX - (insets.left + band.width / 2) * scale,
            y: midY - (insets.top + band.height / 2) * scale,
            width: size.width * scale, height: size.height * scale
        )
    }
}

/// Spherical Web Mercator, the projection every map engine the app draws
/// with uses (MapKit, Mapbox), in `MKMapPoint`'s units — so the map's
/// geometry no longer needs MapKit to be computed. Matches `MKMapPoint`
/// within 1e-6 map points (`WebMercatorTests`), including its two edges:
/// latitudes are clamped to ±85° on the way in, and an invalid coordinate
/// projects to (-1, -1).
enum WebMercator {
    /// The world's side, in map points: 2²⁸, `MKMapSize.world`.
    static let worldSide: Double = 268_435_456
    /// The farthest latitude MapKit projects; beyond it, the edge.
    static let latitudeLimit: Double = 85

    static func point(for coordinate: CLLocationCoordinate2D) -> MapPoint {
        guard CLLocationCoordinate2DIsValid(coordinate) else { return MapPoint(x: -1, y: -1) }
        let latitude = min(max(coordinate.latitude, -latitudeLimit), latitudeLimit)
        let x = (coordinate.longitude + 180) * (worldSide / 360)
        let y = (0.5 - log(tan(.pi / 4 + latitude * .pi / 360)) / (2 * .pi)) * worldSide
        return MapPoint(x: x, y: y)
    }

    /// The coordinate under `point`: the longitude wrapped into -180...180,
    /// the latitude not clamped (as MapKit answers).
    static func coordinate(for point: MapPoint) -> CLLocationCoordinate2D {
        var longitude = point.x / worldSide * 360 - 180
        while longitude > 180 { longitude -= 360 }
        while longitude < -180 { longitude += 360 }
        let latitude = atan(sinh(.pi * (1 - 2 * point.y / worldSide))) * 180 / .pi
        return CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
    }
}

/// How far a region reaches either way, in degrees.
struct MapSpan: Equatable {
    var latitudeDelta: Double
    var longitudeDelta: Double
}

/// A coordinate region: a centre and a span — what a viewport query, the
/// banding and a camera fit read.
struct MapRegion: Equatable {
    var center: CLLocationCoordinate2D
    var span: MapSpan

    static func == (lhs: MapRegion, rhs: MapRegion) -> Bool {
        lhs.center.latitude == rhs.center.latitude && lhs.center.longitude == rhs.center.longitude
            && lhs.span == rhs.span
    }
}

/// Where the map looks from: the coordinate at the centre, how far above it
/// the eye is (metres), the tilt and the heading (degrees).
struct MapCamera: Equatable {
    var centerCoordinate: CLLocationCoordinate2D
    var centerCoordinateDistance: Double
    var pitch: Double
    var heading: Double

    static func == (lhs: MapCamera, rhs: MapCamera) -> Bool {
        lhs.centerCoordinate.latitude == rhs.centerCoordinate.latitude
            && lhs.centerCoordinate.longitude == rhs.centerCoordinate.longitude
            && lhs.centerCoordinateDistance == rhs.centerCoordinateDistance
            && lhs.pitch == rhs.pitch && lhs.heading == rhs.heading
    }
}

/// How the camera gets where it is sent.
enum MapCameraMotion: Equatable {
    /// At once.
    case instant
    /// The engine's own animation — MapKit's `animated: true`, the map's
    /// motion everywhere today.
    case standard
    /// Eased over `duration` on `curve`.
    case ease(duration: TimeInterval, curve: UIView.AnimationCurve)
    /// A flight over `duration`: out, across and back in where the engine
    /// draws one (Mapbox's `fly`), an ease where it does not.
    case fly(duration: TimeInterval)

    /// `animated` as the map has always said it.
    init(animated: Bool) {
        self = animated ? .standard : .instant
    }
}
