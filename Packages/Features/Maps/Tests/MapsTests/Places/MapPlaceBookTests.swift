import CoreModels
import CoreNetworkingMocks
import CoreNavigation
import Foundation
import Testing
@testable import Maps

/// Which place a face is named by, and the number it says (#3103).
struct MapPlaceBookTests {
    private static let atlas: @Sendable (Double, Double) -> PostPlaceArea? = {
        CountryAtlas.shared.postArea(latitude: $0, longitude: $1)
    }

    private static func pin(_ latitude: Double, _ longitude: Double) -> MapPin {
        MapPin(postID: PostID("p"), latitude: latitude, longitude: longitude, thumbnailURL: nil, kind: .text)
    }

    private static func book(_ counts: [PostPlaceCount]) -> MapPlaceBook {
        var book = MapPlaceBook(countryOf: atlas)
        book.take(counts)
        return book
    }

    private static let lyon = PostPlaceArea(
        id: "city:lyon", kind: .city, name: "Lyon", countryCode: "FR", latitude: 45.764, longitude: 4.8357
    )
    private static let marseille = PostPlaceArea(
        id: "city:marseille", kind: .city, name: "Marseille", countryCode: "FR", latitude: 43.2965, longitude: 5.3698
    )

    /// Moving the map from Lyon to Marseille moves the one count with it.
    @Test func eachCitysFaceSaysItsOwnCount() {
        var book = Self.book([PostPlaceCount(area: Self.lyon, posts: 214), PostPlaceCount(area: Self.marseille, posts: 386)])
        #expect(book.place(of: Self.pin(45.75, 4.85), naming: .cities) == .init(area: Self.lyon, name: "Lyon", posts: 214))
        #expect(book.place(of: Self.pin(43.3, 5.4), naming: .cities)?.posts == 386)
        // In the country's borders at the world's scale, uncounted: its name.
        let france = book.place(of: Self.pin(45.75, 4.85), naming: .countries)
        #expect(france?.name == "France" && france?.posts == nil)
        #expect(book.place(of: Self.pin(47.0, 2.0), naming: .cities) == nil, "in no known city, no name")
        #expect(book.place(of: Self.pin(30, -40), naming: .countries) == nil, "at sea")
    }

    /// A City or Country post says its own place, at every scale.
    @Test func aPostOfAWholePlaceSaysIt() {
        var book = Self.book([PostPlaceCount(area: Self.lyon, posts: 214)])
        let city = MapPlaceScaleTests.pin("c", .city, area: Self.lyon)
        let country = MapPlaceScaleTests.pin("d", .country, area: MapPlaceScaleTests.france)
        #expect(book.place(of: city, naming: .cities)?.name == "Lyon")
        #expect(book.place(of: city, naming: .countries)?.area.id == "country:fr")
        #expect(book.place(of: country, naming: .cities)?.name == "France")
        // The area round a village has no name, and shows none.
        let nowhere = PostPlaceArea(
            id: "area:47.25,2.10", kind: .city, name: nil, countryCode: "FR", latitude: 47.25, longitude: 2.1
        )
        #expect(book.place(of: MapPlaceScaleTests.pin("v", .city, area: nowhere), naming: .cities) == nil)
    }

    /// The place a face is drawn with (#3161): the counted city's centre, the
    /// country's; its own area, named or not; none far from any city, and
    /// none by city on a server that names none.
    @Test func eachPostHasItsHome() {
        var book = Self.book([PostPlaceCount(area: Self.lyon, posts: 214), PostPlaceCount(area: MapPlaceScaleTests.france, posts: 900)])
        #expect(book.knowsCities)
        #expect(book.counted(.cities).map(\.id) == ["city:lyon"] && book.counted(.countries).map(\.posts) == [900])
        let home = book.home(of: Self.pin(45.75, 4.85), naming: .cities)
        #expect(home?.id == "city:lyon" && home?.centre == book.counted(.cities)[0].centre)
        #expect(book.home(of: Self.pin(47.0, 2.0), naming: .cities) == nil, "far from any city: on its own")
        let country = book.home(of: Self.pin(47.0, 2.0), naming: .countries)
        #expect(country?.id == "country:fr" && country?.centre == book.counted(.countries)[0].centre)
        let nowhere = PostPlaceArea(
            id: "area:47.25,2.10", kind: .city, name: nil, countryCode: "FR", latitude: 47.25, longitude: 2.1
        )
        #expect(book.home(of: MapPlaceScaleTests.pin("v", .city, area: nowhere), naming: .cities)?.id == nowhere.id)
        var none = MapPlaceBook(countryOf: Self.atlas)
        #expect(!none.knowsCities && none.home(of: Self.pin(48.86, 2.34), naming: .cities) == nil)
        #expect(none.home(of: Self.pin(48.86, 2.34), naming: .countries)?.id == "country:fr")
    }

    /// A server that counts nothing: countries by the app's borders, no
    /// number, and the cities left to the base map.
    @Test func withoutCountsThereIsNoNumber() async {
        #expect(await MapPlaceCountsUnavailable().placeCounts(since: Date()) == nil)
        var book = MapPlaceBook(countryOf: Self.atlas)
        #expect(book.place(of: Self.pin(48.86, 2.34), naming: .countries)?.name == "France")
        #expect(book.place(of: Self.pin(48.86, 2.34), naming: .countries)?.posts == nil)
        #expect(book.place(of: Self.pin(48.86, 2.34), naming: .cities) == nil)
    }

    /// The mock's world: every pin a tile shows in a counted city is that
    /// city's, and posts off the map are in no count.
    @Test func theMocksPinsAndCountsAgree() throws {
        let geo = MockGeoDiscoveryService(dataset: MockSocialDataset(), spreadsHierarchy: true)
        var book = Self.book(geo.placeCounts())
        let found = book.place(of: Self.pin(48.8566, 2.3522), naming: .cities)
        let paris = try #require(found)
        let there = geo.placements().filter {
            abs($0.latitude - 48.8566) <= PostPlaceAreas.cityReach && abs($0.longitude - 2.3522) <= PostPlaceAreas.cityReach
        }
        #expect(paris.name == "Paris" && (paris.posts ?? 0) > 20)
        #expect(paris.posts == there.count, "the count is not the placed posts'")
    }

    @Test func aCountOpensItsPlacesPage() {
        #expect(MapsViewController.placeLink(of: MapPlaceScaleTests.france) == .country(code: "FR"))
        #expect(MapsViewController.placeLink(of: Self.lyon)
                == .city(latitude: 45.764, longitude: 4.8357, name: "Lyon", countryCode: "FR"))
        let nowhere = PostPlaceArea(id: "area:1,1", kind: .city, name: nil, countryCode: nil, latitude: 1, longitude: 1)
        #expect(MapsViewController.placeLink(of: nowhere) == nil)
    }
}
