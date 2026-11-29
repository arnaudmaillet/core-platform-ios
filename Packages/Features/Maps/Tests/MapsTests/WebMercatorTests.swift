import CoreLocation
import MapKit
import Testing
@testable import Maps

/// Our own Web Mercator (#2611) answers what `MKMapPoint` answered, within
/// 1e-6 map points — the clustering grids and measures in these units, so a
/// drift would move markers. MapKit is imported here only to be the reference.
struct WebMercatorTests {
    static let tolerance = 1e-6

    /// A grid over the whole projected world, poles' edge to edge.
    static let samples: [CLLocationCoordinate2D] = stride(from: -85.0, through: 85.0, by: 1.7).flatMap { latitude in
        stride(from: -180.0, through: 180.0, by: 3.3).map { CLLocationCoordinate2D(latitude: latitude, longitude: $0) }
    } + [
        CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
        CLLocationCoordinate2D(latitude: -33.8688, longitude: 151.2093),
        CLLocationCoordinate2D(latitude: 64.1466, longitude: -21.9426),
        CLLocationCoordinate2D(latitude: 0, longitude: 0),
        CLLocationCoordinate2D(latitude: 0, longitude: 180),
        CLLocationCoordinate2D(latitude: 0, longitude: -180),
    ]

    @Test func everyCoordinateProjectsWhereMapKitProjectsIt() {
        for coordinate in Self.samples {
            let ours = MapPoint(coordinate)
            let theirs = MKMapPoint(coordinate)
            #expect(abs(ours.x - theirs.x) <= Self.tolerance, "x at \(coordinate.latitude),\(coordinate.longitude)")
            #expect(abs(ours.y - theirs.y) <= Self.tolerance, "y at \(coordinate.latitude),\(coordinate.longitude)")
        }
    }

    @Test func everyPointUnprojectsWhereMapKitUnprojectsIt() {
        let side = WebMercator.worldSide
        for x in stride(from: -side / 7, through: side * 8 / 7, by: side / 61) {
            for y in stride(from: -side / 9, through: side * 10 / 9, by: side / 53) {
                let ours = MapPoint(x: x, y: y).coordinate
                let theirs = MKMapPoint(x: x, y: y).coordinate
                #expect(abs(ours.latitude - theirs.latitude) <= Self.tolerance)
                #expect(abs(ours.longitude - theirs.longitude) <= Self.tolerance)
            }
        }
    }

    /// MapKit's edges: past ±85° a latitude projects onto the edge, and an
    /// invalid coordinate onto (-1, -1).
    @Test func theEdgesAreMapKits() {
        for latitude in [85.0, 85.0511, 89.9, 90, -85, -86, -90] {
            let coordinate = CLLocationCoordinate2D(latitude: latitude, longitude: 12)
            #expect(abs(MapPoint(coordinate).y - MKMapPoint(coordinate).y) <= Self.tolerance, "lat \(latitude)")
        }
        for invalid in [
            CLLocationCoordinate2D(latitude: 91, longitude: 0),
            CLLocationCoordinate2D(latitude: 0, longitude: 190),
            CLLocationCoordinate2D(latitude: .nan, longitude: 0),
        ] {
            #expect(MapPoint(invalid) == MapPoint(x: -1, y: -1))
            #expect(MKMapPoint(invalid).x == -1 && MKMapPoint(invalid).y == -1)
        }
    }

    @Test func theWorldIsMapKitsWorld() {
        #expect(MapRect.world == MapRect(MKMapRect.world))
        #expect(WebMercator.worldSide == MKMapSize.world.width)
    }

    /// `contains` keeps `MKMapRect.contains`'s edges: inclusive, and nothing
    /// inside a negative size.
    @Test func containmentIsMapKits() {
        let rect = MapRect(x: 10, y: 20, width: 30, height: 40)
        let points = [
            MapPoint(x: 10, y: 20), MapPoint(x: 40, y: 60), MapPoint(x: 25, y: 40),
            MapPoint(x: 9.999, y: 30), MapPoint(x: 40.001, y: 30), MapPoint(x: 20, y: 60.001),
        ]
        for point in points {
            #expect(rect.contains(point) == rect.mapKit.contains(MKMapPoint(x: point.x, y: point.y)))
        }
        let flipped = MapRect(x: 0, y: 0, width: -5, height: 10)
        #expect(flipped.contains(MapPoint(x: -2, y: 5)) == flipped.mapKit.contains(MKMapPoint(x: -2, y: 5)))
    }

    /// The values the seam carries come back from MapKit unchanged.
    @Test func regionsAndCamerasCrossTheSeamUnchanged() {
        let region = MapRegion(
            center: CLLocationCoordinate2D(latitude: 48.8566, longitude: 2.3522),
            span: MapSpan(latitudeDelta: 0.09, longitudeDelta: 0.12)
        )
        #expect(MapRegion(region.mapKit) == region)
        let camera = MapCamera(
            centerCoordinate: CLLocationCoordinate2D(latitude: 41.39, longitude: 2.17),
            centerCoordinateDistance: 12_345, pitch: 30, heading: 90
        )
        // MapKit keeps the distance through its altitude: back within a hair.
        let back = MapCamera(camera.mapKit)
        #expect(back.centerCoordinate.latitude == camera.centerCoordinate.latitude)
        #expect(back.centerCoordinate.longitude == camera.centerCoordinate.longitude)
        #expect(abs(back.centerCoordinateDistance - camera.centerCoordinateDistance) < 1e-6)
        #expect(back.pitch == camera.pitch && back.heading == camera.heading)
    }
}
