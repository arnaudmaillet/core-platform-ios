import CoreContracts
import CoreModels
@testable import CoreNetworkingMocks
import Foundation
import Testing
@testable import CoreNetworking

/// "Show it after I leave" on the mock (#3104): around the neighbourhood
/// until the delay is over, at its exact place then, and never the exact
/// point in an answer before.
struct MockHeldPlaceTests {
    private final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date()
        var now: Date { lock.withLock { date } }
        func advance(_ seconds: TimeInterval) { lock.withLock { date += seconds } }
    }

    private static let gate = (lat: 48.8349, lng: 2.3814)
    private static let around = NeighbourhoodCell.centre(latitude: gate.lat, longitude: gate.lng)

    private struct Rig {
        let clock = Clock()
        let store: MockPostStore
        let posts: Post_V1_PostServiceClient
        let geo: GeoDiscovery_V1_GeoDiscoveryServiceClient

        init() {
            let bff = MockBFF()
            store = MockPostStore(now: { [clock] in clock.now }, exactPlaceDelay: 60)
            let dataset = MockSocialDataset()
            MockSocialServices(dataset: dataset, postStore: store).register(on: bff)
            MockPostAuthoringService(store: store).register(on: bff)
            MockGeoDiscoveryService(dataset: dataset, postStore: store).register(on: bff)
            let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
            posts = Post_V1_PostServiceClient(client: client)
            geo = GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client)
        }

        func publish(waits: Bool) async throws -> String {
            var create = Post_V1_CreatePostRequest()
            create.profileID = MockSocialDataset.viewerProfileID
            create.kind = .textOnly
            create.caption = "Here"
            create.location.lat = MockHeldPlaceTests.gate.lat
            create.location.lng = MockHeldPlaceTests.gate.lng
            PostPlaceWire.write(.precise, waitsForDeparture: waits, to: &create)
            let id = try await posts.createPost(request: create, headers: [:]).result.get().postID
            var publish = Post_V1_PublishPostRequest()
            publish.postID = id
            publish.profileID = create.profileID
            _ = try await posts.publishPost(request: publish, headers: [:]).result.get()
            return id
        }

        /// The post's point on the map, and on the post itself.
        func seen(_ id: String) async throws -> [(lat: Double, lng: Double)] {
            var tile = GeoDiscovery_V1_QueryTileRequest()
            tile.viewport.swLat = 48.7
            tile.viewport.neLat = 49
            tile.viewport.swLng = 2.2
            tile.viewport.neLng = 2.6
            let pin = try await geo.queryTile(request: tile, headers: [:]).result.get().pins.first { $0.postID == id }
            var get = Post_V1_GetPostRequest()
            get.postID = id
            let view = try await posts.getPost(request: get, headers: [:]).result.get()
            let onMap = try #require(pin)
            return [(onMap.lat, onMap.lng), (view.location.lat, view.location.lng)]
        }
    }

    private func expect(_ points: [(lat: Double, lng: Double)], exact: Bool, _ when: String) {
        for point in points {
            let wanted = exact ? Self.gate : (lat: Self.around.latitude, lng: Self.around.longitude)
            #expect(point.lat == wanted.lat && point.lng == wanted.lng, "\(when): \(point)")
        }
    }

    @Test func theExactPlaceShowsOnlyOnceTheDelayIsOver() async throws {
        let rig = Rig()
        let id = try await rig.publish(waits: true)
        expect(try await rig.seen(id), exact: false, "just posted")
        #expect(rig.store.exactPlaceDate(of: id) != nil)
        rig.clock.advance(59)
        expect(try await rig.seen(id), exact: false, "a second before")
        rig.clock.advance(2)
        expect(try await rig.seen(id), exact: true, "after the delay")
        #expect(rig.store.exactPlaceDate(of: id) == nil)
    }

    @Test func withoutTheWaitItIsExactAtOnce() async throws {
        let rig = Rig()
        expect(try await rig.seen(try await rig.publish(waits: false)), exact: true, "just posted")
    }

    @Test func theAuthorShowsItNowOrKeepsItAround() async throws {
        let rig = Rig()
        let shown = try await rig.publish(waits: true)
        rig.store.showExactPlace(of: shown)
        expect(try await rig.seen(shown), exact: true, "shown now")
        let kept = try await rig.publish(waits: true)
        rig.store.keepAroundNeighbourhood(kept)
        #expect(rig.store.exactPlaceDate(of: kept) == nil)
        rig.clock.advance(3_600)
        expect(try await rig.seen(kept), exact: false, "kept around for good")
    }

    @Test func threeHoursUnlessShortened() {
        #expect(PostPlaceChoice.departureDelay == 3 * 3_600)
    }
}
