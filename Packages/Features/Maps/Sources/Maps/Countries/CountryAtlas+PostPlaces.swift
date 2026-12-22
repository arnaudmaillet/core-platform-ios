import CoreLocation
import CoreModels

/// The countries a post at Country level can stand for (#3100): found on the
/// device from the app's own borders, so its exact point is never sent
/// anywhere to be named.
public extension CountryAtlas {
    /// The country owning the point, standing at its label (inside it, even
    /// for a crescent or an archipelago). Nil at sea and in a disputed area:
    /// a post there belongs to no country (#2772).
    func postArea(latitude: Double, longitude: Double) -> PostPlaceArea? {
        guard let country = country(
            owning: CLLocationCoordinate2D(latitude: latitude, longitude: longitude)
        ) else { return nil }
        return PostPlaceArea(
            id: "country:" + country.code.lowercased(), kind: .country,
            name: country.name, countryCode: country.code,
            latitude: country.label.latitude, longitude: country.label.longitude
        )
    }
}
