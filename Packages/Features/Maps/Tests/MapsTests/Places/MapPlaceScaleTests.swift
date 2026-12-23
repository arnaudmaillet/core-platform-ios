import CoreContracts
import CoreModels
import CoreNetworking
import Testing
@testable import Maps

/// Which posts of a whole city or country the map shows, and what its faces
/// are named by, at each scale (#3103).
struct MapPlaceScaleTests {
    static let paris = PostPlaceArea(
        id: "city:paris", kind: .city, name: "Paris", countryCode: "FR", latitude: 48.8566, longitude: 2.3522
    )
    static let france = PostPlaceArea(
        id: "country:fr", kind: .country, name: "France", countryCode: "FR", latitude: 46.7, longitude: 2.55
    )

    static func pin(
        _ id: String, _ level: PostPlacePrecision?, area: PostPlaceArea? = nil, likes: Int64 = 0
    ) -> MapPin {
        MapPin(
            postID: PostID(id), latitude: area?.latitude ?? 48.86, longitude: area?.longitude ?? 2.34,
            thumbnailURL: nil, kind: .text, likeCount: likes, level: level, area: area
        )
    }

    private static func scale(_ span: Double, from: MapPlaceScale = MapPlaceScale()) -> MapPlaceScale {
        var scale = from
        scale.follow(latitudeSpan: span)
        return scale
    }

    private static let everyLevel = [
        pin("precise", .precise), pin("near", .neighbourhood), pin("city", .city, area: paris),
        pin("country", .country, area: france), pin("off", .offMap), pin("bare", nil),
    ]

    @Test(arguments: [
        (0.02, ["precise", "near", "bare"], nil),
        (0.24, ["precise", "near", "bare"], nil),
        (0.3, ["precise", "near", "city", "bare"], MapPlaceScale.Naming.cities),
        (4, ["precise", "near", "city", "bare"], .cities),
        (14, ["precise", "near", "city", "country", "bare"], .cities),
        (60, ["precise", "near", "city", "country", "bare"], .countries),
        (170, ["precise", "near", "city", "country", "bare"], .countries),
    ] as [(Double, [String], MapPlaceScale.Naming?)])
    func eachScaleShowsItsLevelsAndNames(span: Double, shown: [String], naming: MapPlaceScale.Naming?) {
        let scale = Self.scale(span)
        #expect(scale.shown(Self.everyLevel).map(\.postID.rawValue) == shown)
        #expect(scale.naming == naming)
    }

    /// Ten City posts in Paris are Paris's one face, the most liked of them,
    /// at the city's centre; its own post at a point stays beside it.
    @Test func thePostsOfOneCityAreOneFace() {
        let ten = (0..<10).map { Self.pin("c\($0)", .city, area: Self.paris, likes: Int64($0 == 4 ? 900 : $0)) }
        let shown = Self.scale(1).shown(ten + [Self.pin("street", .neighbourhood)])
        #expect(shown.map(\.postID.rawValue) == ["c4", "street"])
        #expect(shown[0].latitude == Self.paris.latitude && shown[0].longitude == Self.paris.longitude)
        // As liked, the first by id: the same face at every launch.
        let even = ["b", "a", "c"].map { Self.pin($0, .city, area: Self.paris) }
        #expect(Self.scale(1).shown(even).map(\.postID.rawValue) == ["a"])
        // Up close, none of them.
        #expect(Self.scale(0.05).shown(ten).isEmpty)
    }

    /// Fingers resting on a pinch at a threshold never blink the names.
    @Test func aThresholdIsLeftBelowWhereItIsTaken() {
        var scale = MapPlaceScale()
        for (span, shows) in [(0.24, false), (0.25, true), (0.24, true), (0.23, true), (0.22, false), (0.24, false)] {
            scale.follow(latitudeSpan: span)
            #expect(scale.showsCityPosts == shows, "\(span)°")
        }
        for (span, naming) in [(24.0, MapPlaceScale.Naming.cities), (25, .countries), (23, .countries), (22, .cities)] {
            scale.follow(latitudeSpan: span)
            #expect(scale.naming == naming, "\(span)°")
        }
    }

    /// The level and the place come with the pin, and the cold start's pins
    /// keep them: a City post never opens in a street.
    @Test func aPinCarriesItsLevelAndItsPlace() throws {
        var radar = GeoDiscovery_V1_RadarPin()
        radar.postID = "p"
        radar.lat = Self.paris.latitude
        radar.lng = Self.paris.longitude
        #expect(try #require(GeoDiscoveryRepository.makePin(from: radar)).level == nil, "a server that keeps none")
        PostPlaceWire.write(.city, area: Self.paris, to: &radar)
        let pin = try #require(GeoDiscoveryRepository.makePin(from: radar))
        #expect(pin.level == .city && pin.area == Self.paris)
        #expect(MapPinsLocalCache.Record(pin).pin == pin)
        // Dressing a pin keeps both.
        #expect(pin.liked(3).previewing("x").wearing(nil).showing("y").tagged(with: []).area == Self.paris)
    }
}
