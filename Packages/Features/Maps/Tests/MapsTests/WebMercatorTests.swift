import CoreLocation
import Testing
@testable import Maps

/// Our own Web Mercator (#2611): spherical Mercator over a 2^28 world, the
/// units the map's geometry and the faces' placement measure in. The expected
/// points are the closed form, computed outside the app (x = (lon + 180) / 360,
/// y = 1/2 − atanh(sin lat) / 2π, times the world's side), within 1e-6 map
/// points — the reference MapKit's `MKMapPoint` was until #2675, which the
/// app matched to that tolerance.
struct WebMercatorTests {
    static let tolerance = 1e-6

    /// Coordinates and where they project.
    static let references: [(CLLocationCoordinate2D, MapPoint)] = [
        (CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522), MapPoint(x: 135_971_655.443342, y: 92_349_421.254397)),
        (CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093), MapPoint(x: 246_967_554.102613, y: 161_086_037.162403)),
        (CLLocationCoordinate2D(latitude: 64.1466, longitude: -21.9426), MapPoint(x: 117_856_139.564373, y: 71_339_957.781282)),
        (CLLocationCoordinate2D(latitude: 0, longitude: 0), MapPoint(x: 134_217_728, y: 134_217_728)),
        (CLLocationCoordinate2D(latitude: 0, longitude: 180), MapPoint(x: 268_435_456, y: 134_217_728)),
        (CLLocationCoordinate2D(latitude: 0, longitude: -180), MapPoint(x: 0, y: 134_217_728)),
        (CLLocationCoordinate2D(latitude: 85, longitude: 12), MapPoint(x: 143_165_576.533333, y: 439_674.402484)),
        (CLLocationCoordinate2D(latitude: -85, longitude: 12), MapPoint(x: 143_165_576.533333, y: 267_995_781.597516)),
    ]

    @Test func coordinatesProjectOnTheClosedForm() {
        for (coordinate, expected) in Self.references {
            let point = MapPoint(coordinate)
            #expect(abs(point.x - expected.x) <= Self.tolerance, "x at \(coordinate.latitude),\(coordinate.longitude)")
            #expect(abs(point.y - expected.y) <= Self.tolerance, "y at \(coordinate.latitude),\(coordinate.longitude)")
        }
    }

    /// A grid over the whole projected world, poles' edge to edge, goes there
    /// and back.
    @Test func everyCoordinateComesBack() {
        for latitude in stride(from: -85.0, through: 85.0, by: 1.7) {
            for longitude in stride(from: -179.9, through: 179.9, by: 3.3) {
                let back = MapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)).coordinate
                #expect(abs(back.latitude - latitude) <= Self.tolerance)
                #expect(abs(back.longitude - longitude) <= Self.tolerance)
            }
        }
    }

    /// The edges: past ±85° a latitude projects onto the edge, and an invalid
    /// coordinate onto (-1, -1).
    @Test func theEdges() {
        let north = MapPoint(CLLocationCoordinate2D(latitude: 85, longitude: 12)).y
        let south = MapPoint(CLLocationCoordinate2D(latitude: -85, longitude: 12)).y
        for latitude in [85.0511, 89.9, 90] {
            #expect(MapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: 12)).y == north, "lat \(latitude)")
        }
        for latitude in [-86.0, -90] {
            #expect(MapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: 12)).y == south, "lat \(latitude)")
        }
        for invalid in [
            CLLocationCoordinate2D(latitude: 91, longitude: 0),
            CLLocationCoordinate2D(latitude: 0, longitude: 190),
            CLLocationCoordinate2D(latitude: .nan, longitude: 0),
        ] {
            #expect(MapPoint(invalid) == MapPoint(x: -1, y: -1))
        }
    }

    @Test func theWorldIsTwoToTheTwentyEighth() {
        #expect(WebMercator.worldSide == 268_435_456)
        #expect(MapRect.world == MapRect(x: 0, y: 0, width: 268_435_456, height: 268_435_456))
    }

    /// `contains` is inclusive at the edges, and nothing is inside a negative
    /// size.
    @Test func containment() {
        let rect = MapRect(x: 10, y: 20, width: 30, height: 40)
        for inside in [MapPoint(x: 10, y: 20), MapPoint(x: 40, y: 60), MapPoint(x: 25, y: 40)] {
            #expect(rect.contains(inside))
        }
        for outside in [MapPoint(x: 9.999, y: 30), MapPoint(x: 40.001, y: 30), MapPoint(x: 20, y: 60.001)] {
            #expect(!rect.contains(outside))
        }
        #expect(!MapRect(x: 0, y: 0, width: -5, height: 10).contains(MapPoint(x: -2, y: 5)))
    }
}
