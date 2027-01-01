import CoreLocation

/// The place the map's bar names (#3240): one level above what the map names
/// itself under its posts, so the two never say the same thing.
///
/// | The map names | The bar says |
/// |---|---|
/// | nothing, zoom 12 and closer | the neighbourhood, its city if it has none |
/// | nothing, farther out | the city |
/// | cities (`MapPlaceScale`) | the country |
/// | countries | the world |
///
/// **Always something (the owner, 2027-01-01):** a name not known yet, or not
/// at all (offline, the open sea), is the next one out: the country, which the
/// phone knows by itself, else the world.
///
/// It follows the map as it moves (the owner, 2027-01-01). The phone names the
/// country by itself, at once; a neighbourhood or a city is asked for every
/// `step`, and the last one answered stays until the next, no farther than
/// `reach`: past it, the country. Pure.
struct MapPlaceTitle: Equatable {
    enum Level: Equatable { case neighbourhood, city, country }

    /// The neighbourhoods are named from this zoom on: the base map's own
    /// labels show them from there (#2921).
    static let neighbourhoodZoom = 12.0
    /// How far from where it was given an answer still names the place, in
    /// metres: about the time an answer takes, at the speed of a drag.
    static func reach(of level: Level) -> CLLocationDistance {
        level == .neighbourhood ? 3_000 : 25_000
    }
    /// How far the map moves before the next one is asked for, in metres.
    static func step(of level: Level) -> CLLocationDistance {
        level == .neighbourhood ? 300 : 3_000
    }
    /// An answer slower than this counts as none, until it comes (seconds).
    static let patience = 2.0

    /// An answer, and where it was asked for.
    private struct Known: Equatable {
        let area: MapArea
        let latitude: Double
        let longitude: Double
    }
    private struct Crossed: Equatable {
        let text: String
        let level: Level
    }

    private var known: Known?
    private var level: Level?
    /// The country under the map's centre, or the world.
    private var around = world
    /// The last neighbourhood or city named at a rest.
    private var last: Crossed?
    private var asked: CLLocation?

    static let world = "World"
    var text: String { local?.text ?? around }

    /// The neighbourhood or the city, when the level calls for one.
    private var local: Crossed? {
        guard let area = known?.area else { return nil }
        switch level {
        case .neighbourhood:
            return area.neighbourhood.map { Crossed(text: $0, level: .neighbourhood) }
                ?? area.city.map { Crossed(text: $0, level: .city) }
        case .city: return area.city.map { Crossed(text: $0, level: .city) }
        case .country, nil: return nil
        }
    }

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
        stand(at: place, level: level, country: country)
        return asks(at: place, from: 0)
    }

    /// The map is moving. True: it has gone a step since the last name was
    /// asked for, or none was.
    mutating func move(
        at place: CLLocationCoordinate2D, level: Level?, country: (CLLocationCoordinate2D) -> String?
    ) -> Bool {
        stand(at: place, level: level, country: country)
        return asks(at: place, from: level.map(Self.step) ?? 0)
    }

    /// The name asked for at `place`; `area` nil: none came, and the last one
    /// stays where it is still right. True: another neighbourhood or city than
    /// the last a rest named (#2927's seam).
    @discardableResult
    mutating func answer(_ area: MapArea?, at place: CLLocationCoordinate2D, atRest: Bool = true) -> Bool {
        guard let area else {
            // On the way it stays as far as it reaches; at a rest, where the
            // map stands, within a step: 25 km would name a city out at sea.
            if atRest { forget(from: place, past: level.map(Self.step) ?? 0) }
            return false
        }
        known = Known(area: area, latitude: place.latitude, longitude: place.longitude)
        guard atRest, let local else { return false }
        defer { last = local }
        return last.map { $0.level == local.level && $0.text != local.text } ?? false
    }

    /// The question was not put: the last one put still counts.
    mutating func forgetAsk(from before: MapPlaceTitle) { asked = before.asked }

    private mutating func stand(
        at place: CLLocationCoordinate2D, level: Level?, country: (CLLocationCoordinate2D) -> String?
    ) {
        self.level = level
        around = level.flatMap { _ in country(place) } ?? Self.world
        guard let level, level != .country else { return }
        forget(from: place, past: Self.reach(of: level))
    }

    /// Drops an answer given farther than `distance` metres from `place`.
    private mutating func forget(from place: CLLocationCoordinate2D, past distance: CLLocationDistance) {
        guard let known else { return }
        let origin = CLLocation(latitude: known.latitude, longitude: known.longitude)
        let here = CLLocation(latitude: place.latitude, longitude: place.longitude)
        if origin.distance(from: here) > distance { self.known = nil }
    }

    private mutating func asks(at place: CLLocationCoordinate2D, from step: CLLocationDistance) -> Bool {
        guard let level, level != .country else { return false }
        let here = CLLocation(latitude: place.latitude, longitude: place.longitude)
        if step > 0, let asked, asked.distance(from: here) < step { return false }
        asked = here
        return true
    }
}
