import Foundation

/// A city, or a country, as a post at that level stands for it (#3098): one
/// point for everyone in it — the city's own centre, the country's — and
/// never one derived from where the post was made.
public struct PostPlaceArea: Sendable, Equatable, Hashable, Codable {
    public enum Kind: String, Sendable, Codable {
        case city
        case country
    }

    /// Stable: "city:paris", "country:fr", "area:48.75,2.65".
    public let id: String
    public let kind: Kind
    /// "Paris", "France". Nil for the area of a place outside every known
    /// city: naming it after a village in it is what the area avoids.
    public let name: String?
    /// ISO 3166-1 alpha-2, uppercased; nil when no country is known there.
    public let countryCode: String?
    public let latitude: Double
    public let longitude: Double

    public init(id: String, kind: Kind, name: String?, countryCode: String?, latitude: Double, longitude: Double) {
        self.id = id
        self.kind = kind
        self.name = name
        self.countryCode = countryCode
        self.latitude = latitude
        self.longitude = longitude
    }
}

/// How many posts a city or a country holds on the map (#3101): what the
/// map's centre label says ("Lyon · 214", #3103). Counted by the server —
/// the app only ever receives an area's best-ranked posts.
public struct PostPlaceCount: Sendable, Equatable {
    public let area: PostPlaceArea
    public let posts: Int

    public init(area: PostPlaceArea, posts: Int) {
        self.area = area
        self.posts = posts
    }
}

/// A place at a level: the only point of it anyone but the author's device
/// ever holds, and the city or the country it stands for.
public struct PostPlacePoint: Sendable, Equatable {
    public let level: PostPlacePrecision
    public let latitude: Double
    public let longitude: Double
    /// Set at City and Country level alone.
    public let area: PostPlaceArea?

    init(level: PostPlacePrecision, latitude: Double, longitude: Double, area: PostPlaceArea? = nil) {
        self.level = level
        self.latitude = latitude
        self.longitude = longitude
        self.area = area
    }
}

/// The cities and the countries of the world as the device knows them
/// (#3100), and what a place becomes at each level. The point is never asked
/// of a service: a city comes from the list handed in, a country from the
/// closure (the app's own borders, `CountryAtlas`).
public struct PostPlaceAreas: Sendable {
    /// How far a city reaches around its centre, in degrees each way — the
    /// box a city's page lists the posts of (`ListPlacePosts`).
    public static let cityReach = 0.15

    /// The cities known by name. A place in none of them stands for its
    /// `CityAreaCell`.
    public let cities: [PostPlaceArea]
    private let countryOf: @Sendable (_ latitude: Double, _ longitude: Double) -> PostPlaceArea?

    public init(
        cities: [PostPlaceArea],
        country: @escaping @Sendable (_ latitude: Double, _ longitude: Double) -> PostPlaceArea?
    ) {
        self.cities = cities
        self.countryOf = country
    }

    /// The city holding the point — the nearest one's within reach — or the
    /// area around it, never a village.
    public func city(latitude: Double, longitude: Double) -> PostPlaceArea {
        let near = cities.filter {
            abs($0.latitude - latitude) <= Self.cityReach && abs($0.longitude - longitude) <= Self.cityReach
        }
        let nearest = near.min {
            Self.gap($0, latitude, longitude) < Self.gap($1, latitude, longitude)
        }
        if let nearest { return nearest }
        let centre = CityAreaCell.centre(latitude: latitude, longitude: longitude)
        return PostPlaceArea(
            id: String(format: "area:%.2f,%.2f", centre.latitude, centre.longitude),
            kind: .city, name: nil, countryCode: countryOf(centre.latitude, centre.longitude)?.countryCode,
            latitude: centre.latitude, longitude: centre.longitude
        )
    }

    /// The country holding the point; nil at sea and where none is known.
    public func country(latitude: Double, longitude: Double) -> PostPlaceArea? {
        countryOf(latitude, longitude)
    }

    /// The place at `level`: its own point, its neighbourhood's centre, its
    /// city's or its country's. Nil off the map, and at Country level where
    /// there is no country. The answer at a level is its own: asked again of
    /// it, nothing changes.
    public func point(latitude: Double, longitude: Double, at level: PostPlacePrecision) -> PostPlacePoint? {
        switch level {
        case .precise:
            return PostPlacePoint(level: level, latitude: latitude, longitude: longitude)
        case .neighbourhood:
            let centre = NeighbourhoodCell.centre(latitude: latitude, longitude: longitude)
            return PostPlacePoint(level: level, latitude: centre.latitude, longitude: centre.longitude)
        case .city:
            return Self.point(of: city(latitude: latitude, longitude: longitude), at: level)
        case .country:
            return country(latitude: latitude, longitude: longitude).map { Self.point(of: $0, at: level) }
        case .offMap:
            return nil
        }
    }

    private static func point(of area: PostPlaceArea, at level: PostPlacePrecision) -> PostPlacePoint {
        PostPlacePoint(level: level, latitude: area.latitude, longitude: area.longitude, area: area)
    }

    private static func gap(_ city: PostPlaceArea, _ latitude: Double, _ longitude: Double) -> Double {
        let high = city.latitude - latitude
        let wide = city.longitude - longitude
        return high * high + wide * wide
    }
}
