import CoreLocation
import CoreModels

extension PostPlace {
    /// Where a picture or a clip says it was taken; nil when it holds no
    /// usable point.
    init?(takenAt location: CLLocation?) {
        guard let coordinate = location?.coordinate, CLLocationCoordinate2DIsValid(coordinate) else { return nil }
        self.init(latitude: coordinate.latitude, longitude: coordinate.longitude, origin: .media)
    }

    /// The same point, as the place a capture made now was shot at.
    var asShot: PostPlace {
        PostPlace(latitude: latitude, longitude: longitude, origin: .media)
    }
}
