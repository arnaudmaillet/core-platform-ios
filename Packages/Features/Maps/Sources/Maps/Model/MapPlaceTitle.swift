import CoreLocation

/// The place the map's bar names (#3240): one level above what the map names
/// itself under its posts, so the two never say the same thing.
///
/// | The map names | The bar says |
/// |---|---|
/// | nothing, zoom 12 and closer | the neighbourhood, its city if it has none |
/// | nothing, farther out | the city |
/// | cities (`MapPlaceScale`) | the country |
/// | countries, or the open sea | nothing |
///
/// It changes at a rest only. ⚠️ NEVER A WRONG PLACE: while the next name is
/// awaited, the last stays only close to where it was true. Pure.
struct MapPlaceTitle: Equatable {
    enum Level: Equatable { case neighbourhood, city, country }

    /// The neighbourhoods are named from this zoom on: the base map's own
    /// labels show them from there (#2921).
    static let neighbourhoodZoom = 12.0
    /// How far from where it was given a name is still held, in metres.
    static func reach(of level: Level) -> CLLocationDistance {
        switch level {
        case .neighbourhood: 300
        case .city: 2_000
        case .country: 0
        }
    }
    /// An answer slower than this leaves no name (seconds).
    static let patience = 2.0

    private struct Named: Equatable {
        let text: String
        let level: Level
        let latitude: Double
        let longitude: Double
    }

    private var named: Named?
    /// The last neighbourhood or city named, kept when the name goes.
    private var last: Named?
    var text: String? { named?.text }

    static func level(zoom: Double, naming: MapPlaceScale.Naming?) -> Level? {
        switch naming {
        case .countries: nil
        case .cities: .country
        case nil: zoom >= neighbourhoodZoom ? .neighbourhood : .city
        }
    }

    /// The map came to rest. True: a name is to be asked for.
    mutating func rest(
        at place: CLLocationCoordinate2D, level: Level?, country: (CLLocationCoordinate2D) -> String?
    ) -> Bool {
        guard let level else {
            named = nil
            return false
        }
        if level == .country {
            name(country(place), .country, at: place)
            return false
        }
        if let named, !holds(named, at: place, country: country) { self.named = nil }
        return true
    }

    /// The name asked for at `place`; `area` nil: none came. True: another
    /// neighbourhood or city than the last (#2927's seam).
    @discardableResult
    mutating func answer(_ area: MapArea?, at place: CLLocationCoordinate2D, level: Level) -> Bool {
        if level == .neighbourhood, let neighbourhood = area?.neighbourhood {
            name(neighbourhood, .neighbourhood, at: place)
        } else {
            name(area?.city, .city, at: place)
        }
        guard let named else { return false }
        defer { last = named }
        return last.map { $0.level == named.level && $0.text != named.text } ?? false
    }

    private mutating func name(_ text: String?, _ level: Level, at place: CLLocationCoordinate2D) {
        named = text.map { Named(text: $0, level: level, latitude: place.latitude, longitude: place.longitude) }
    }

    private func holds(
        _ named: Named, at place: CLLocationCoordinate2D, country: (CLLocationCoordinate2D) -> String?
    ) -> Bool {
        if named.level == .country { return country(place) == named.text }
        let origin = CLLocation(latitude: named.latitude, longitude: named.longitude)
        return origin.distance(from: CLLocation(latitude: place.latitude, longitude: place.longitude))
            < Self.reach(of: named.level)
    }
}
