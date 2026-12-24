import CoreLocation
import CoreModels

/// Which city or country each pin belongs to, and how many posts it holds
/// (#3103): what the map's names, its one count and its rings (#3161) are
/// read from.
///
/// - **A City or a Country post** says its own place (`MapPin.area`).
/// - **A post at a point** belongs to the known city it stands in — the same
///   rule as the server's place page (`PostPlaceAreas`) — or to the country
///   whose borders hold it. In no known city, it has no name.
/// - **The known cities** come with the counts: a server that counts nothing
///   names no city here, and the base map's own labels do.
struct MapPlaceBook {
    /// A place the map may name.
    struct Place: Equatable {
        let area: PostPlaceArea
        let name: String
        /// The server's count; nil when it gave none.
        let posts: Int?
    }

    private struct Spot: Hashable {
        let latitude: Double
        let longitude: Double
        let naming: MapPlaceScale.Naming
    }

    private var areas: PostPlaceAreas
    private var posts: [String: Int] = [:]
    private var counts: [PostPlaceCount] = []
    private var centres: [String: MapPoint] = [:]
    private let countryOf: @Sendable (_ latitude: Double, _ longitude: Double) -> PostPlaceArea?
    /// Each point's place, looked up once: the borders are 177 outlines.
    private var known: [Spot: PostPlaceArea?] = [:]

    init(countryOf: @escaping @Sendable (_ latitude: Double, _ longitude: Double) -> PostPlaceArea?) {
        self.countryOf = countryOf
        areas = PostPlaceAreas(cities: [], country: countryOf)
    }

    /// The server's counts now; empty when it gives none.
    mutating func take(_ counts: [PostPlaceCount]) {
        posts = Dictionary(counts.map { ($0.area.id, $0.posts) }, uniquingKeysWith: { first, _ in first })
        self.counts = counts
        centres = Dictionary(counts.map { ($0.area.id, Self.centre(of: $0.area)) }, uniquingKeysWith: { first, _ in first })
        areas = PostPlaceAreas(cities: counts.map(\.area).filter { $0.kind == .city }, country: countryOf)
        known.removeAll()
    }

    /// The place `pin` belongs to where faces are named by `naming`; nil in
    /// no named place. A Country post is its country's at every scale.
    mutating func place(of pin: MapPin, naming: MapPlaceScale.Naming) -> Place? {
        let area: PostPlaceArea?
        if let own = pin.area, own.kind == .country || naming == .cities {
            area = own
        } else {
            area = self.area(latitude: pin.latitude, longitude: pin.longitude, naming: naming)
        }
        guard let area, let name = area.name else { return nil }
        return Place(area: area, name: name, posts: posts[area.id])
    }

    // MARK: - Rings (#3161)

    /// Whether it knows any city: without one, the posts are grouped by how
    /// close they stand.
    var knowsCities: Bool { !areas.cities.isEmpty }

    /// The places the server counts where faces are grouped by `naming`.
    func counted(_ naming: MapPlaceScale.Naming) -> [PlacementRings.Place] {
        let kind: PostPlaceArea.Kind = naming == .cities ? .city : .country
        return counts.filter { $0.area.kind == kind }.map {
            PlacementRings.Place(id: $0.area.id, centre: Self.centre(of: $0.area), posts: $0.posts)
        }
    }

    /// The place `pin` is drawn with: its own area, named or not; the known
    /// city or the country a post at a point stands in. Nil: on its own.
    mutating func home(of pin: MapPin, naming: MapPlaceScale.Naming) -> (id: String, centre: MapPoint)? {
        guard naming == .countries || knowsCities else { return nil }
        let area: PostPlaceArea?
        if let own = pin.area, own.kind == .country || naming == .cities {
            area = own
        } else {
            let found = self.area(latitude: pin.latitude, longitude: pin.longitude, naming: naming)
            area = found?.name == nil ? nil : found
        }
        return area.map { ($0.id, centres[$0.id] ?? Self.centre(of: $0)) }
    }

    private static func centre(of area: PostPlaceArea) -> MapPoint {
        MapPoint(CLLocationCoordinate2D(latitude: area.latitude, longitude: area.longitude))
    }

    private mutating func area(
        latitude: Double, longitude: Double, naming: MapPlaceScale.Naming
    ) -> PostPlaceArea? {
        let spot = Spot(latitude: latitude, longitude: longitude, naming: naming)
        if let answer = known[spot] { return answer }
        let answer: PostPlaceArea?
        switch naming {
        case .cities:
            // Outside every known city, the area round it has no name: none.
            answer = areas.cities.isEmpty ? nil : areas.city(latitude: latitude, longitude: longitude)
        case .countries:
            answer = countryOf(latitude, longitude)
        }
        known[spot] = .some(answer)
        return answer
    }
}
