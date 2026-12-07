import CoreLocation
import Foundation

/// The world's countries as the map draws and unlocks them: borders, names,
/// label points.
///
/// Read from `Resources/countries.json`, imported from Natural Earth 1:50m
/// "Admin 0 – Countries" (public domain) by `Scripts/import-country-borders.py`
/// — simplified to country scale, 237 entries keyed by ISO 3166-1 alpha-2.
///
/// The disputed areas (`disputedAreas`, #2772) come from the same set's
/// "Breakaway, disputed areas" (`Resources/disputed-areas.json`, imported by
/// `Scripts/import-disputed-areas.py`): a post inside one belongs to no
/// country, whichever country's outline it also falls in.
///
/// ⚠️ **LOADED ONCE, OFF THE MAIN THREAD WHEN IT CAN BE.** ~0.9 MB of JSON and
/// 52k points is a few tens of milliseconds to decode; `shared` is lazy and
/// thread-safe, and the map warms it on a background queue before it asks.
public final class CountryAtlas: Sendable {
    public struct Country: Sendable, Identifiable, Equatable {
        /// ISO 3166-1 alpha-2, uppercased ("FR").
        public let code: String
        public let name: String
        public let continent: String
        public let population: Int
        /// Where to write the country's name: inside it, even for a crescent
        /// or an archipelago (Natural Earth's own label point, not a centroid).
        public let label: CLLocationCoordinate2D
        /// Polygons, each an outer ring followed by its holes, in
        /// (latitude, longitude) points.
        public let polygons: [[[CLLocationCoordinate2D]]]
        /// Longitude/latitude bounds, for a cheap first test.
        public let bounds: (minLon: Double, minLat: Double, maxLon: Double, maxLat: Double)

        public var id: String { code }

        /// The regional-indicator flag ("🇫🇷").
        public var flag: String {
            code.unicodeScalars.compactMap { UnicodeScalar(127_397 + $0.value) }
                .map(String.init).joined()
        }

        public static func == (lhs: Country, rhs: Country) -> Bool { lhs.code == rhs.code }

        /// Whether `coordinate` falls inside the country — even-odd over every
        /// ring, so a hole (a lake, an enclave) is outside.
        public func contains(_ coordinate: CLLocationCoordinate2D) -> Bool {
            CountryOutline.polygons(polygons, within: bounds, contain: coordinate)
        }

        /// The bounds of the piece the label stands in: the mainland, without
        /// the overseas territories — France without Guiana and Réunion, which
        /// would frame half the planet. Falls back to the widest piece.
        public var mainlandBounds: (minLon: Double, minLat: Double, maxLon: Double, maxLat: Double) {
            let outlines: [[CLLocationCoordinate2D]] = polygons.compactMap(\.first)
            if let home = outlines.first(where: { CountryOutline.ring($0, contains: label.longitude, label.latitude) }) {
                return Self.box(of: home)
            }
            // Explicit types and one plain loop: the closure-and-tuple form of
            // this cost the Maps target 4–5 s of type-checking (#2369).
            var widest: Box?
            var widestArea = -Double.infinity
            for ring in outlines {
                let candidate = Self.box(of: ring)
                let area: Double = (candidate.maxLon - candidate.minLon) * (candidate.maxLat - candidate.minLat)
                if area > widestArea {
                    widest = candidate
                    widestArea = area
                }
            }
            return widest ?? bounds
        }

        /// A ring's bounding box.
        typealias Box = (minLon: Double, minLat: Double, maxLon: Double, maxLat: Double)

        private static func box(of ring: [CLLocationCoordinate2D]) -> Box {
            var minLon = Double.infinity, minLat = Double.infinity
            var maxLon = -Double.infinity, maxLat = -Double.infinity
            for point in ring {
                minLon = min(minLon, point.longitude)
                maxLon = max(maxLon, point.longitude)
                minLat = min(minLat, point.latitude)
                maxLat = max(maxLat, point.latitude)
            }
            guard !ring.isEmpty else { return (0, 0, 0, 0) }
            return (minLon: minLon, minLat: minLat, maxLon: maxLon, maxLat: maxLat)
        }

        /// How far `coordinate` is from the country's outline, in degrees of
        /// latitude (longitude scaled by the latitude's cosine), or nil when
        /// it is farther than `limit` from the bounds.
        func distance(to coordinate: CLLocationCoordinate2D, within limit: Double) -> Double? {
            CountryOutline.distance(from: polygons, within: bounds, to: coordinate, limit: limit)
        }
    }

    public static let shared = CountryAtlas(bundle: .module)

    public let countries: [Country]
    /// The areas a post belongs to no country in: disputed, breakaway or
    /// indeterminate, whoever administers them (#2772).
    public let disputedAreas: [DisputedArea]
    private let byCode: [String: Country]

    init(bundle: Bundle) {
        let countries = Self.load(from: bundle.url(forResource: "countries", withExtension: "json"))
        self.countries = countries
        self.disputedAreas = DisputedArea.load(from: bundle.url(forResource: "disputed-areas", withExtension: "json"))
        self.byCode = Dictionary(uniqueKeysWithValues: countries.map { ($0.code, $0) })
    }

    /// The country `code` names.
    public func country(code: String) -> Country? {
        byCode[code.uppercased()]
    }

    /// The country `coordinate` is in; nil at sea.
    public func country(containing coordinate: CLLocationCoordinate2D) -> Country? {
        countries.first { $0.contains(coordinate) }
    }

    /// The country a POST at `coordinate` belongs to: the one it is in, or,
    /// offshore, the one whose coast is nearest within `reach` degrees (~30 km).
    /// Nil on the open sea, and in or just off a disputed area (#2772): a post
    /// there is nobody's, shown whatever is locked, like a post at sea.
    ///
    /// ⚠️ **A HARBOUR IS NOT THE HIGH SEAS.** The outlines are simplified to
    /// ~2 km, so a beach, a pier or a boat off Barcelona falls "at sea", and a
    /// post at sea is shown whatever is unlocked: Spain's posts leaked onto a
    /// map where Spain was locked.
    public func country(owning coordinate: CLLocationCoordinate2D, reach: Double = 0.3) -> Country? {
        if case .country(let country) = owner(of: coordinate, reach: reach) { return country }
        return nil
    }

    /// Where a post at `coordinate` stands, for its lock: its country, the
    /// disputed area it is in or just off (with the area's neighbours), or
    /// nowhere on the open sea.
    public func territory(of coordinate: CLLocationCoordinate2D, reach: Double = 0.3) -> PostTerritory {
        switch owner(of: coordinate, reach: reach) {
        case .country(let country): .country(country.code)
        case .disputed(let area): .disputed(neighbours: area.neighbours)
        case .nowhere: .nowhere
        }
    }

    private enum Owner { case country(Country), disputed(DisputedArea), nowhere }

    private func owner(of coordinate: CLLocationCoordinate2D, reach: Double) -> Owner {
        if let area = disputedAreas.first(where: { $0.contains(coordinate) }) { return .disputed(area) }
        if let country = country(containing: coordinate) { return .country(country) }
        guard let nearest = countries
            .compactMap({ country in country.distance(to: coordinate, within: reach).map { (country, $0) } })
            .filter({ $0.1 <= reach })
            .min(by: { $0.1 < $1.1 }) else { return .nowhere }
        // Off a disputed coast (a boat off Sevastopol): the area's, so nobody's.
        // The atlas's coast there is the area's own, simplified (~2 km), so a
        // disputed coast within `disputedCoastSlack` of the nearest one wins.
        let disputedCoast = disputedAreas
            .compactMap { area in area.distance(to: coordinate, within: reach).map { (area, $0) } }
            .min { $0.1 < $1.1 }
        if let disputedCoast, disputedCoast.1 <= nearest.1 + Self.disputedCoastSlack {
            return .disputed(disputedCoast.0)
        }
        return .country(nearest.0)
    }

    /// How much nearer a country's coast must be than a disputed area's for an
    /// offshore post to be that country's: ~3 km, the outlines' simplification.
    static let disputedCoastSlack = 0.03

    /// Whether `coordinate` is inside a disputed area.
    public func isDisputed(_ coordinate: CLLocationCoordinate2D) -> Bool {
        disputedAreas.contains { $0.contains(coordinate) }
    }

    private struct Record: Decodable {
        let code: String
        let name: String
        let continent: String?
        let population: Int?
        let label: [Double]
        let polygons: [[[[Double]]]]
    }

    private static func load(from url: URL?) -> [Country] {
        guard let url, let data = try? Data(contentsOf: url),
              let records = try? JSONDecoder().decode([Record].self, from: data) else { return [] }
        return records.map { record in
            let (polygons, bounds) = CountryOutline.coordinates(of: record.polygons)
            return Country(
                code: record.code,
                name: record.name,
                continent: record.continent ?? "",
                population: record.population ?? 0,
                label: CLLocationCoordinate2D(latitude: record.label[1], longitude: record.label[0]),
                polygons: polygons,
                bounds: bounds
            )
        }
    }
}
