import CoreModels

/// The cities and countries the mock server groups posts by (#3101): what
/// core-platform-backend#1014 leaves to the backend. The app hands the mock
/// its own borders for the countries; the ones here serve the tests, which
/// have no atlas.
extension MockWorldSeed {
    /// The cities a City post can stand for by name: the seeded ones large
    /// enough to give no address away. The one-post countries' towns are left
    /// out — some are villages — and stand for the area around them.
    public static let placeCities: [PostPlaceArea] = {
        let french: [PostPlaceArea] = [
            city("Paris", "FR", 48.8566, 2.3522),
            city("Amiens", "FR", 49.8941, 2.2958),
            city("Lyon", "FR", 45.7640, 4.8357),
            city("Marseille", "FR", 43.2965, 5.3698)
        ]
        return french + featuredCountries.flatMap { country in
            country.cities.map { city($0.name, country.code, $0.latitude, $0.longitude) }
        }
    }()

    /// `placeCities`, and a country for every point near a seeded one: the
    /// nearest seeded city's.
    public static let placeAreas = PostPlaceAreas(cities: placeCities) { latitude, longitude in
        let nearest = placeCities.min {
            gap($0, latitude, longitude) < gap($1, latitude, longitude)
        }
        return nearest.flatMap { city in countryAreas.first { $0.countryCode == city.countryCode } }
    }

    /// France and the featured countries, each at a point inside it.
    private static let countryAreas: [PostPlaceArea] = [
        country("France", "FR", 46.70, 2.55), country("Spain", "ES", 40.09, -3.46),
        country("Italy", "IT", 44.73, 11.08), country("United Kingdom", "GB", 54.40, -2.12),
        country("Germany", "DE", 50.96, 9.68), country("United States", "US", 39.54, -97.48),
        country("Japan", "JP", 36.14, 138.44), country("Brazil", "BR", -12.10, -49.56),
        country("Morocco", "MA", 31.65, -7.19), country("Australia", "AU", -24.13, 134.05),
        country("Canada", "CA", 60.32, -101.91), country("Mexico", "MX", 23.92, -102.29),
        country("South Korea", "KR", 36.38, 128.13)
    ]

    private static func city(_ name: String, _ code: String, _ lat: Double, _ lng: Double) -> PostPlaceArea {
        PostPlaceArea(
            id: placeID("city", name), kind: .city, name: name, countryCode: code, latitude: lat, longitude: lng
        )
    }

    private static func country(_ name: String, _ code: String, _ lat: Double, _ lng: Double) -> PostPlaceArea {
        PostPlaceArea(
            id: "country:" + code.lowercased(), kind: .country, name: name, countryCode: code,
            latitude: lat, longitude: lng
        )
    }

    private static func gap(_ area: PostPlaceArea, _ latitude: Double, _ longitude: Double) -> Double {
        let high = area.latitude - latitude
        let wide = area.longitude - longitude
        return high * high + wide * wide
    }
}
