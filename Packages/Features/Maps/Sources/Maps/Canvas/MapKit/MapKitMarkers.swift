import MapKit
import UIKit

// The MapKit adapter's side of the map's values (#2611): the markers as
// MapKit's annotations, and the geometry converted at the seam. Nothing
// outside `Canvas/MapKit/` names a MapKit type.

// MARK: - Markers as annotations

/// A lone pin, as MapKit draws it: `coordinate` is the marker's own,
/// KVO-observed so a move needs no remove/add.
extension MapAnnotation: MKAnnotation {}

/// A group, as MapKit draws it — see `MapComputedCluster`.
extension MapComputedCluster: MKAnnotation {}

extension MapMarkerDress {
    /// Where a locked country's post marker stands among the map's
    /// annotations: under every open marker (`.required`), so of two that
    /// collide the one the viewer can open wins, and above every empty
    /// country's flag disc (`CountryFlagAnnotationView`, under `.defaultLow`).
    static let lockedPriority = MKFeatureDisplayPriority.defaultHigh
}

// MARK: - Geometry at the seam

extension MapRect {
    init(_ rect: MKMapRect) {
        self.init(x: rect.origin.x, y: rect.origin.y, width: rect.size.width, height: rect.size.height)
    }

    var mapKit: MKMapRect { MKMapRect(x: x, y: y, width: width, height: height) }
}

extension MapRegion {
    init(_ region: MKCoordinateRegion) {
        self.init(
            center: region.center,
            span: MapSpan(latitudeDelta: region.span.latitudeDelta, longitudeDelta: region.span.longitudeDelta)
        )
    }

    var mapKit: MKCoordinateRegion {
        MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: span.latitudeDelta, longitudeDelta: span.longitudeDelta)
        )
    }
}

extension MapCamera {
    init(_ camera: MKMapCamera) {
        self.init(
            centerCoordinate: camera.centerCoordinate, centerCoordinateDistance: camera.centerCoordinateDistance,
            pitch: camera.pitch, heading: camera.heading
        )
    }

    /// A fresh MapKit camera with the same four values — what copying the
    /// map's own camera and setting it back amounted to. The distance goes
    /// last: MapKit derives the altitude from it and the pitch, so the pitch
    /// set after it could move it.
    var mapKit: MKMapCamera {
        let camera = MKMapCamera()
        camera.heading = heading
        camera.pitch = CGFloat(pitch)
        camera.centerCoordinate = centerCoordinate
        camera.centerCoordinateDistance = centerCoordinateDistance
        return camera
    }
}
