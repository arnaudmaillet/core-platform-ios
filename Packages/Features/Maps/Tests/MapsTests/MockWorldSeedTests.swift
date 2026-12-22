import CoreContracts
import CoreLocation
import CoreModels
import CoreNetworkingMocks
import Testing
@testable import Maps

/// The mock world beyond France (`MockWorldSeed`) on the map: every post
/// stands in its own city and country — by its places AND by the borders
/// the map unlocks with.
struct MockWorldSeedTests {
    private func pin(lat: Double, lng: Double) -> MapPin {
        MapPin(postID: PostID("p"), latitude: lat, longitude: lng, thumbnailURL: nil, kind: .text)
    }

    // MARK: - Who owns what

    /// Ten featured countries owned as if bought, Mexico and South Korea
    /// locked WITH posts; of the one-post additions, a few owned, most
    /// locked — the locked-country design across the whole map.
    @Test func theSeedOwnsTenFeaturedCountriesAndLocksMostAdditions() {
        let featured = MockWorldSeed.featuredCountries
        #expect(Set(featured.filter(\.unlockedByDefault).map(\.code))
                == ["ES", "IT", "GB", "DE", "US", "JP", "BR", "MA", "AU", "CA"])
        #expect(Set(featured.filter { !$0.unlockedByDefault }.map(\.code)) == ["MX", "KR"])
        let added = MockWorldSeed.onePostCountries
        #expect(added.filter(\.unlockedByDefault).count == 18)
        #expect(added.filter { !$0.unlockedByDefault }.count == added.count - 18)
        #expect(!MockWorldSeed.unlockedCountryCodes.contains("FR"), "home is unlocked by rule, not by the seed")
        for country in featured {
            #expect(!country.cities.isEmpty && country.cities.allSatisfy { $0.posts.count >= 2 },
                    "\(country.name): a city of one post would never be a cluster")
        }
        for country in MockWorldSeed.countries {
            // The atlas knows every code — the shop and the border shading
            // key on it.
            #expect(CountryAtlas.shared.country(code: country.code) != nil, "\(country.code)")
        }
    }

    /// Every one-post country's post stands INSIDE its border — not offshore
    /// and claimed by reach, not next to a frontier a simplified outline
    /// could move — at least 0.12° (~13 km) from the outline.
    @Test func everyAdditionStandsClearlyInsideItsCountry() {
        let added = Set(MockWorldSeed.onePostCountries.map(\.code))
        let placements = MockWorldSeed.placements.filter { added.contains($0.countryCode) }
        #expect(placements.count == added.count)
        for placement in placements {
            let point = CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
            #expect(CountryAtlas.shared.country(containing: point)?.code == placement.countryCode,
                    "\(placement.postID) is not inside \(placement.countryCode)")
            let margin = CountryAtlas.shared.country(code: placement.countryCode)?.distance(to: point, within: 1)
            #expect((margin ?? .infinity) >= 0.12, "\(placement.postID) is \(margin ?? 0)° from the border")
        }
    }

    /// The Maps catalog holds exactly the seed's one-post places — same
    /// codes, ids, names and centers (this target can't import the mocks).
    @Test func theCatalogMirrorsEveryAddition() {
        let catalog = Dictionary(uniqueKeysWithValues: MapMockPlaces.onePostPlaces.map { ($0.code, $0) })
        #expect(catalog.count == MockWorldSeed.onePostCountries.count)
        for country in MockWorldSeed.onePostCountries {
            let city = country.cities[0]
            let entry = catalog[country.code]
            #expect(entry?.country.id == country.placeID && entry?.country.name == country.name, "\(country.code)")
            #expect(entry?.country.kind == .country)
            #expect(entry?.city.id == city.placeID && entry?.city.name == city.name, "\(city.name)")
            #expect(entry?.city.kind == .city)
            #expect(entry?.center.lat == city.latitude && entry?.center.lng == city.longitude, "\(city.name)")
        }
    }

    // MARK: - Mock parity

    /// Every world post's coordinate carries exactly its city's ladder in
    /// `MapMockPlaces`, and lies inside its country's BORDER — which is what
    /// hides or shows it when the country is locked or unlocked.
    @Test func everyWorldPostStandsInItsCityAndCountry() {
        let countryPlace = Dictionary(uniqueKeysWithValues: MockWorldSeed.countries.map { ($0.code, $0.placeID) })
        for placement in MockWorldSeed.placements where !placement.countryCode.isEmpty {
            let ladder = MapMockPlaces.ladder(for: pin(lat: placement.latitude, lng: placement.longitude))
            #expect(ladder.map(\.id) == [placement.cityPlaceID, countryPlace[placement.countryCode]],
                    "\(placement.postID) in \(placement.cityPlaceID)")
            let owner = CountryAtlas.shared.country(
                owning: CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
            )
            #expect(owner?.code == placement.countryCode, "\(placement.postID) lies in \(owner?.code ?? "the sea")")
        }
    }

    /// A disputed area's post (#2772) stands inside its area and belongs to
    /// no country: it opens once one of the area's neighbours is unlocked.
    @Test func aDisputedPostBelongsToNoCountry() {
        let disputed = MockWorldSeed.placements.filter(\.countryCode.isEmpty)
        #expect(disputed.count == MockWorldSeed.disputedPosts.count)
        #expect(!disputed.isEmpty)
        for placement in disputed {
            let point = CLLocationCoordinate2D(latitude: placement.latitude, longitude: placement.longitude)
            #expect(CountryAtlas.shared.isDisputed(point), "\(placement.postID) is not in a disputed area")
            #expect(CountryAtlas.shared.country(owning: point) == nil, "\(placement.postID) belongs to a country")
        }
    }

    /// A pin in one of the world's countries but outside its cities still
    /// rolls up into the country — by its border.
    @Test func aCountrysidePinTakesItsCountryFromTheBorder() {
        #expect(MapMockPlaces.ladder(for: pin(lat: 39.0, lng: -98.0)).map(\.id) == ["country:us"])
        #expect(MapMockPlaces.ladder(for: pin(lat: 52.0, lng: -106.0)).map(\.id) == ["country:canada"])
        #expect(MapMockPlaces.ladder(for: pin(lat: -25.0, lng: 134.0)).map(\.id) == ["country:australia"])
        #expect(MapMockPlaces.ladder(for: pin(lat: 0.0, lng: -30.0)).isEmpty, "the open sea is no country")
    }

    /// The world framing's ONE query brings every world post on the map — the
    /// geo mock's per-response cap must not cut the dataset's tail, where the
    /// world sits — and each seeded country holds exactly its seeded posts,
    /// less the ones its authors kept off the map (#3101): a one-post country
    /// exactly one post of any kind, corpus included.
    @Test func theWorldFramingReceivesEveryCountrysPosts() async throws {
        let backend = MockBackend(
            seedsMapHierarchy: true,
            placeAreas: PostPlaceAreas(cities: MockWorldSeed.placeCities) { latitude, longitude in
                CountryAtlas.shared.postArea(latitude: latitude, longitude: longitude)
            }
        )
        let onMap = Set(backend.geoDiscovery.placements().map(\.postID))
        let client = backend.makeRPCClient()
        let repository = GeoDiscoveryRepository(
            geoClient: GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client),
            counterClient: Counter_V1_CounterServiceClient(client: client)
        )
        let result = try await repository.queryTile(.make(
            centerLat: 0, centerLng: 0, latitudeSpan: 170, longitudeSpan: 360
        ))
        let world = result.pins.filter { $0.postID.rawValue.hasPrefix(MockWorldSeed.postIDPrefix) }
        #expect(Set(world.map(\.postID.rawValue)) == onMap.intersection(MockWorldSeed.placements.map(\.postID)))

        var perCountry: [String: (world: Int, all: Int)] = [:]
        for pin in result.pins {
            let point = CLLocationCoordinate2D(latitude: pin.latitude, longitude: pin.longitude)
            guard let code = CountryAtlas.shared.country(owning: point)?.code else { continue }
            let isWorld = pin.postID.rawValue.hasPrefix(MockWorldSeed.postIDPrefix)
            perCountry[code, default: (0, 0)].world += isWorld ? 1 : 0
            perCountry[code, default: (0, 0)].all += 1
        }
        let withPosts = MockWorldSeed.countries.filter { (perCountry[$0.code]?.world ?? 0) > 0 }
        #expect(withPosts.count >= 100)
        for country in MockWorldSeed.featuredCountries {
            let seeded = MockWorldSeed.placements.filter { $0.countryCode == country.code && onMap.contains($0.postID) }
            #expect(perCountry[country.code]?.world == seeded.count, "\(country.name)")
            #expect(seeded.count >= 3, "\(country.name) emptied by its levels")
        }
        for country in MockWorldSeed.onePostCountries {
            #expect(perCountry[country.code]?.all == 1, "\(country.name)")
        }
    }
}
