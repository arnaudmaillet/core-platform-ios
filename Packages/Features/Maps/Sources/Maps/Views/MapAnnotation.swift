import CoreLocation
import Foundation

/// The marker around a `MapPin`. Identity is the `post_id`, so the map's
/// `[String: any MapMarker]` bookkeeping (`MapsViewController.displayed`)
/// treats the same post as one stable marker across viewport updates — the key
/// to touching only changed pins instead of rebuilding the whole set on every
/// pan.
final class MapAnnotation: NSObject, MapMarker {
    /// Where the marker stands; an in-place change moves it on its next draw
    /// (`MapCanvas.refreshMarker`).
    private(set) var coordinate: CLLocationCoordinate2D

    private(set) var pin: MapPin

    init(pin: MapPin) {
        self.pin = pin
        self.coordinate = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        super.init()
    }

    /// Applies a content change for the same post id (moved coordinate / new
    /// thumbnail / media kind). The marker instance is kept; its view refreshes.
    func update(pin: MapPin) {
        self.pin = pin
        let next = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
        if next.latitude != coordinate.latitude || next.longitude != coordinate.longitude {
            coordinate = next
        }
    }

    override func isEqual(_ object: Any?) -> Bool {
        (object as? MapAnnotation)?.pin.postID == pin.postID
    }

    override var hash: Int { pin.postID.hashValue }
}
