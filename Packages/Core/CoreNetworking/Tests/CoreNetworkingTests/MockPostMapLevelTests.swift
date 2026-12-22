import Connect
import CoreContracts
import CoreModels
@testable import CoreNetworkingMocks
import Foundation
import Testing
@testable import CoreNetworking

/// The mock map keeps each post at its author's level (#3101), as the server
/// will (core-platform-backend#1014): the seed covers the five levels, no
/// answer is finer than its post's, a city's or a country's post shows only at
/// its scale, and a place's count is what its page lists.
struct MockPostMapLevelTests {
    private func backend() throws -> MockBackend {
        let defaults = try #require(UserDefaults(suiteName: "map-levels-\(UUID().uuidString)"))
        return MockBackend(seedsMapHierarchy: true, persistence: defaults)
    }

    private struct Client {
        let geo: GeoDiscovery_V1_GeoDiscoveryServiceClient
        let posts: Post_V1_PostServiceClient
        let profiles: Profile_V1_ProfileServiceClient

        init(_ backend: MockBackend) {
            let client = backend.makeRPCClient()
            geo = GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client)
            posts = Post_V1_PostServiceClient(client: client)
            profiles = Profile_V1_ProfileServiceClient(client: client)
        }

        /// The pins of a map framing `span` degrees around a point; `reader`:
        /// a guest's token reads as someone else.
        func pins(
            around point: (lat: Double, lng: Double), span: Double, asGuest: Bool = false
        ) async throws -> [GeoDiscovery_V1_RadarPin] {
            var request = GeoDiscovery_V1_QueryTileRequest()
            request.viewport.swLat = max(-90, point.lat - span / 2)
            request.viewport.neLat = min(90, point.lat + span / 2)
            request.viewport.swLng = max(-180, point.lng - span)
            request.viewport.neLng = min(180, point.lng + span)
            return try await geo.queryTile(request: request, headers: Self.headers(asGuest)).result.get().pins
        }

        func world(asGuest: Bool = false) async throws -> [GeoDiscovery_V1_RadarPin] {
            try await pins(around: (0, 0), span: 180, asGuest: asGuest)
        }

        /// Every post a place's page lists, walked to its end.
        func page(_ place: GeoDiscovery_V1_ListPlacePostsRequest.OneOf_Place) async throws -> [String] {
            var ids: [String] = []
            var request = GeoDiscovery_V1_ListPlacePostsRequest()
            request.place = place
            request.limit = 50
            repeat {
                let page = try await geo.listPlacePosts(request: request, headers: [:]).result.get()
                ids += page.cards.map(\.postID)
                request.pageToken = page.nextPageToken
            } while !request.pageToken.isEmpty
            return ids
        }

        static func point(_ area: PostPlaceArea) -> GeoDiscovery_V1_ListPlacePostsRequest.OneOf_Place {
            var point = GeoDiscovery_V1_PlacePoint()
            point.lat = area.latitude
            point.lng = area.longitude
            return .point(point)
        }

        private static func headers(_ asGuest: Bool) -> Headers {
            asGuest ? ["authorization": ["Bearer gt-test"]] : [:]
        }
    }

    private static let bercy = (lat: 48.8349, lng: 2.3814)
    private static let paris = (lat: 48.8566, lng: 2.3522)

    /// Which places a seeded post was made in: Paris, or a country's code.
    private func madeIn(_ service: MockGeoDiscoveryService) -> [String: String] {
        let countries = Dictionary(uniqueKeysWithValues: MockWorldSeed.placements.map { ($0.postID, $0.countryCode) })
        return Dictionary(uniqueKeysWithValues: service.dataset.posts.enumerated().map { index, post in
            if let code = countries[post.postID] { return (post.postID, code) }
            let point = service.position(of: post, at: index)
            let inParis = abs(point.lat - Self.paris.lat) <= 0.15 && abs(point.lng - Self.paris.lng) <= 0.15
            return (post.postID, inParis ? "Paris" : "elsewhere")
        })
    }

    private func kind(_ post: MockSocialDataset.PostRecord, in dataset: MockSocialDataset) -> String {
        guard let media = post.media else {
            return dataset.seededVoice(forPostID: post.postID) == nil ? "text" : "voice"
        }
        return MockMediaFixtures.isVideoURL(media.url) ? "video" : "photo"
    }

    // MARK: - The seed

    @Test func theSeedCoversTheFiveLevelsAboutAsProposed() throws {
        let service = try backend().geoDiscovery
        let levels = service.levels
        #expect(levels.count == service.dataset.posts.count, "a post with no level")
        let total = Double(levels.count)
        let share = { (level: PostPlacePrecision) in Double(levels.values.filter { $0 == level }.count) / total }
        #expect((0.50...0.68).contains(share(.neighbourhood)), "\(share(.neighbourhood))")
        #expect((0.11...0.20).contains(share(.precise)), "\(share(.precise))")
        #expect((0.09...0.16).contains(share(.city)), "\(share(.city))")
        #expect((0.03...0.08).contains(share(.country)), "\(share(.country))")
        #expect((0.05...0.11).contains(share(.offMap)), "\(share(.offMap))")
        // The same at every launch.
        #expect(try backend().geoDiscovery.levels == levels)
    }

    @Test func parisAndTwoOtherCountriesHoldEveryLevel() throws {
        let service = try backend().geoDiscovery
        let places = madeIn(service)
        func levels(in place: String) -> [PostPlacePrecision] {
            service.levels.filter { places[$0.key] == place }.map(\.value)
        }
        #expect(Set(levels(in: "Paris")) == Set(PostPlacePrecision.allCases))
        #expect(levels(in: "Paris").filter { $0 == .city }.count >= 10, "too few for a group")
        let abroad = MockWorldSeed.featuredCountries.map(\.code)
            .filter { Set(levels(in: $0)) == Set(PostPlacePrecision.allCases) }
        #expect(abroad.count >= 2, "\(abroad)")
        let withCountryPosts = MockWorldSeed.countries.map(\.code).filter { levels(in: $0).contains(.country) }
        #expect(withCountryPosts.count >= 3, "\(withCountryPosts)")
    }

    @Test func everyKindOfPostExistsAtEveryLevel() throws {
        let service = try backend().geoDiscovery
        var found: [String: Set<PostPlacePrecision>] = [:]
        for post in service.dataset.posts {
            found[kind(post, in: service.dataset), default: []].insert(service.levels[post.postID] ?? .standard)
        }
        for kind in ["photo", "video", "text", "voice"] {
            #expect(found[kind] == Set(PostPlacePrecision.allCases), "\(kind): \(found[kind] ?? [])")
        }
        let mine = service.dataset.posts.filter { $0.authorProfileID == MockSocialDataset.viewerProfileID }
        #expect(Set(mine.compactMap { service.levels[$0.postID] }) == Set(PostPlacePrecision.allCases))
    }

    /// The venues, the lone videos, the cities' faces and the one-post
    /// countries stand where they always did.
    @Test func thePostsSeededForSomethingElseKeepTheirPlace() throws {
        let service = try backend().geoDiscovery
        let faces = MockWorldSeed.featuredCountries.flatMap(\.cities).compactMap { city in
            MockWorldSeed.placements.first { $0.cityPlaceID == city.placeID }?.postID
        }
        #expect(faces.allSatisfy { service.levels[$0] == .neighbourhood })
        let alone = Set(MockWorldSeed.onePostCountries.map(\.code))
        for placement in MockWorldSeed.placements where alone.contains(placement.countryCode) {
            let level = service.levels[placement.postID]
            #expect(level == .neighbourhood || level == .precise, "\(placement.postID): \(String(describing: level))")
        }
    }

    @Test func aForcedLevelIsEveryPosts() {
        let dataset = MockSocialDataset(seedsWorld: true)
        for level in PostPlacePrecision.allCases {
            let forced = MockPostMapLevels.levels(of: dataset, roles: [], travels: { _ in false }, forced: level)
            #expect(forced.count == dataset.posts.count && forced.values.allSatisfy { $0 == level })
        }
    }

    // MARK: - What the answers carry

    /// Over the whole corpus: each pin stands at its level's own point, says
    /// which city or country it stands for, and a post off the map has none.
    @Test func noAnswerIsFinerThanItsPostsLevel() async throws {
        let backend = try backend()
        let service = backend.geoDiscovery
        let pins = try await Client(backend).world()
        #expect(Set(pins.map(\.postID)).isDisjoint(with: service.levels.filter { $0.value == .offMap }.map(\.key)))
        #expect(pins.count == service.levels.values.filter { $0 != .offMap }.count)
        let exact = Dictionary(uniqueKeysWithValues: service.dataset.posts.enumerated().map { index, post in
            (post.postID, service.position(of: post, at: index))
        })
        for pin in pins {
            let level = try #require(service.levels[pin.postID])
            #expect(PostPlaceWire.level(in: pin) == level)
            let made = try #require(exact[pin.postID])
            let allowed = try #require(service.areas.point(latitude: made.lat, longitude: made.lng, at: level))
            #expect(pin.lat == allowed.latitude && pin.lng == allowed.longitude, "\(pin.postID) at \(level)")
            let area = PostPlaceWire.area(in: pin, latitude: pin.lat, longitude: pin.lng)
            #expect(area == allowed.area, "\(pin.postID)")
            if level == .city || level == .country { #expect(area != nil) }
        }
        let placed = Set(service.placements().map(\.postID))
        #expect(placed == Set(pins.map(\.postID)), "the placements show another map")
    }

    @Test func aCityOrACountryPostShowsOnlyAtItsScale() async throws {
        let backend = try backend()
        let client = Client(backend)
        func levels(_ span: Double) async throws -> Set<PostPlacePrecision> {
            Set(try await client.pins(around: Self.paris, span: span).compactMap { PostPlaceWire.level(in: $0) })
        }
        #expect(try await levels(0.1) == [.neighbourhood, .precise], "a street view")
        #expect(try await levels(0.4) == [.neighbourhood, .precise, .city], "Paris framed")
        #expect(try await levels(12) == [.neighbourhood, .precise, .city, .country], "France framed")
        let cities = try await client.pins(around: Self.paris, span: 0.4).filter { PostPlaceWire.level(in: $0) == .city }
        #expect(cities.count >= 10 && cities.allSatisfy { $0.lat == Self.paris.lat && $0.lng == Self.paris.lng })
    }

    // MARK: - The ceilings

    /// Someone else reads the profile's posts through its Location Sharing;
    /// the author keeps their own map.
    @Test func theProfilesSettingsCapWhatOthersSee() async throws {
        let backend = try backend()
        let client = Client(backend)
        let mine = Set(backend.dataset.posts.filter { $0.authorProfileID == MockSocialDataset.viewerProfileID }.map(\.postID))
        func levels(asGuest: Bool) async throws -> [PostPlacePrecision] {
            try await client.world(asGuest: asGuest).filter { mine.contains($0.postID) }
                .compactMap { PostPlaceWire.level(in: $0) }
        }
        func set(ghost: Bool, city: Bool) async throws {
            var request = Profile_V1_SetLocationSettingsRequest()
            request.profileID = MockSocialDataset.viewerProfileID
            request.settings.ghost = ghost
            request.settings.precision = city ? .city : .precise
            _ = try await client.profiles.setLocationSettings(request: request, headers: [:]).result.get()
        }
        let chosen = try await levels(asGuest: true)
        #expect(Set(chosen) == [.precise, .neighbourhood, .city, .country])
        try await set(ghost: false, city: true)
        #expect(Set(try await levels(asGuest: true)) == [.city, .country])
        #expect(try await levels(asGuest: true).count == chosen.count)
        #expect(try await levels(asGuest: false) == chosen, "the author's own map changed")
        try await set(ghost: true, city: false)
        #expect(try await levels(asGuest: true).isEmpty)
        #expect(try await levels(asGuest: false) == chosen)
    }

    @Test func aTeensPrecisePostIsANeighbourhoodForOthers() throws {
        let dataset = MockSocialDataset()
        let service = MockGeoDiscoveryService(dataset: dataset, rules: { _ in
            PostPlaceRules(isMinor: true, isCityLevel: false, isGhost: false, serverKeepsLevels: true)
        })
        #expect(service.levels.values.contains(.precise))
        #expect(service.shownPosts(to: []).allSatisfy { $0.point.level != .precise })
    }

    // MARK: - Published posts

    /// Creates and publishes a post at Bercy as the composer sends it: the
    /// level's own point, and the level.
    private func publish(_ kind: String, at level: PostPlacePrecision, on client: Client) async throws -> String {
        var create = Post_V1_CreatePostRequest()
        create.profileID = MockSocialDataset.viewerProfileID
        create.kind = kind == "text" || kind == "voice" ? .textOnly : .carousel
        create.caption = kind
        if kind == "photo" || kind == "video" {
            var media = Post_V1_MediaAttachmentInput()
            media.cdnURL = "mock://cdn/\(kind)"
            media.thumbnailURL = kind == "video" ? "mock://cdn/poster" : media.cdnURL
            media.width = 1080
            media.height = 1350
            create.attachments = [media]
        }
        if kind == "voice" {
            PostVoiceWire.write(PostVoice(assetID: "v", url: nil, duration: 3, waveform: [1, 2]), to: &create)
        }
        let sent = MockWorldSeed.placeAreas.point(latitude: Self.bercy.lat, longitude: Self.bercy.lng, at: level)
        if let sent {
            create.location.lat = sent.latitude
            create.location.lng = sent.longitude
            PostPlaceWire.write(level, to: &create)
        }
        let id = try await client.posts.createPost(request: create, headers: [:]).result.get().postID
        var publish = Post_V1_PublishPostRequest()
        publish.postID = id
        publish.profileID = create.profileID
        _ = try await client.posts.publishPost(request: publish, headers: [:]).result.get()
        return id
    }

    @Test(arguments: ["photo", "video", "text", "voice"])
    func aPublishedPostIsOnTheMapAtItsLevelWithItsPicture(_ kind: String) async throws {
        let client = Client(try backend())
        for level in PostPlacePrecision.allCases {
            let id = try await publish(kind, at: level, on: client)
            let world = try await client.world().first { $0.postID == id }
            let city = try await client.pins(around: Self.paris, span: 0.4).first { $0.postID == id }
            let street = try await client.pins(around: Self.bercy, span: 0.06).first { $0.postID == id }
            #expect((world != nil) == (level != .offMap), "\(kind) at \(level) in the world view")
            #expect((city != nil) == [.precise, .neighbourhood, .city].contains(level), "\(kind) at \(level) in Paris")
            #expect((street != nil) == [.precise, .neighbourhood].contains(level), "\(kind) at \(level) in the street")
            guard let world else { continue }
            #expect(PostPlaceWire.level(in: world) == level)
            let cover = ["photo": "mock://cdn/photo", "video": "mock://cdn/poster"][kind] ?? ""
            #expect(world.thumbnailURL == cover)
            #expect((PostVoiceWire.voice(in: world) != nil) == (kind == "voice"))
            #expect(level == .precise || world.lat != Self.bercy.lat, "\(kind) at \(level) at its exact point")
        }
    }

    // MARK: - Counts

    /// "Lyon · 214" and Lyon's page say the same, for every city and country,
    /// the session's posts in both and the ones off the map in neither.
    @Test func aPlacesCountIsWhatItsPageLists() async throws {
        let backend = try backend()
        let client = Client(backend)
        let before = backend.geoDiscovery.placeCounts()
        let off = Set(backend.geoDiscovery.levels.filter { $0.value == .offMap }.map(\.key))
        for count in before {
            let place: GeoDiscovery_V1_ListPlacePostsRequest.OneOf_Place = count.area.kind == .city
                ? Client.point(count.area) : .countryCode(count.area.countryCode ?? "")
            let page = try await client.page(place)
            #expect(page.count == count.posts, "\(count.area.name ?? count.area.id)")
            #expect(Set(page).isDisjoint(with: off))
        }
        func posts(_ id: String) -> Int {
            backend.geoDiscovery.placeCounts().first { $0.area.id == id }?.posts ?? 0
        }
        let (paris, france) = (posts("city:paris"), posts("country:fr"))
        #expect(paris > 20 && france > paris)
        _ = try await publish("photo", at: .city, on: client)
        #expect(posts("city:paris") == paris + 1 && posts("country:fr") == france + 1)
        _ = try await publish("photo", at: .country, on: client)
        #expect(posts("city:paris") == paris + 1 && posts("country:fr") == france + 2)
        _ = try await publish("photo", at: .offMap, on: client)
        #expect(posts("city:paris") == paris + 1 && posts("country:fr") == france + 2)
    }

    /// One city holds over a thousand, all of them real pages of posts that
    /// open; no tile carries them.
    @Test func tokyoHoldsOverAThousandPostsAndEachOpens() async throws {
        let backend = try backend()
        let client = Client(backend)
        let tokyo = try #require(backend.geoDiscovery.placeCounts().first { $0.area.id == "city:tokyo" })
        #expect((1_150..<1_250).contains(tokyo.posts), "\(tokyo.posts) doesn't read 1.2K")
        let twoDays = MockSocialDataset.launchMS - 48 * 3_600_000
        let recent = backend.geoDiscovery.placeCounts(since: twoDays).first { $0.area.id == "city:tokyo" }
        #expect((recent?.posts ?? 0) >= 1_150, "the map's recent window empties it")
        let page = try await client.page(Client.point(tokyo.area))
        #expect(Set(page).count == page.count, "a post listed twice")
        for id in [page.first, page.last].compactMap({ $0 }) {
            var request = Post_V1_GetPostRequest()
            request.postID = id
            #expect(try await client.posts.getPost(request: request, headers: [:]).result.get().postID == id)
        }
        #expect(try await client.world().allSatisfy { !$0.postID.hasPrefix(MockPlaceCrowd.postIDPrefix) })
        #expect(MockSocialDataset().posts.allSatisfy { !$0.postID.hasPrefix(MockPlaceCrowd.postIDPrefix) })
    }
}
