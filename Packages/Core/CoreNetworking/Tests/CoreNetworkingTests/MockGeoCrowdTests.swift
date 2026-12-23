import CoreContracts
import Testing
@testable import CoreNetworkingMocks

/// The load suite's crowd (#3128): the count asked for, standing still.
struct MockGeoCrowdTests {
    private static func view(reach: Double) -> GeoDiscovery_V1_Viewport {
        var viewport = GeoDiscovery_V1_Viewport()
        (viewport.swLat, viewport.neLat) = (MockGeoCrowd.centre.lat - reach, MockGeoCrowd.centre.lat + reach)
        (viewport.swLng, viewport.neLng) = (MockGeoCrowd.centre.lng - reach, MockGeoCrowd.centre.lng + reach)
        return viewport
    }

    @Test func oneViewHoldsTheWholeCrowdAndANearerOnePartOfItUnmoved() {
        let posts = MockSocialDataset.viewerRecords(mediaCatalog: .synthetic)
        let whole = MockGeoCrowd.pins(count: 2_000, posts: posts, in: Self.view(reach: 0.2)) { _ in "" }
        #expect(whole.count == 2_000)
        #expect(Set(whole.map(\.postID)).count == 2_000, "each is its own post")
        let near = MockGeoCrowd.pins(count: 2_000, posts: posts, in: Self.view(reach: 0.05)) { _ in "" }
        #expect(!near.isEmpty && near.count < 1_000)
        let places = Dictionary(uniqueKeysWithValues: whole.map { ($0.postID, $0.lat) })
        #expect(near.allSatisfy { places[$0.postID] == $0.lat }, "the field moved with the camera")
    }
}
