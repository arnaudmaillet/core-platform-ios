import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import FeedInterface
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import Testing
import UIKit
@testable import Upload

/// A post published from the app reaches the mock's map (#3101): the real
/// composer, the whole mock backend, then the tile a map would ask for.
@MainActor
struct PostOnMockMapTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    @Test func aPhotoIsOnTheMapAtEachLevel() async throws {
        let defaults = try #require(UserDefaults(suiteName: "post-on-map-\(UUID().uuidString)"))
        let backend = MockBackend(persistence: defaults)
        let client = backend.makeRPCClient()
        let geo = GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client)
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        let composer = PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            uploadTransport: MockMediaUploadTransport(store: backend.blobStore),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: ComposedPostChannel(),
            publishedVideos: PublishedVideoFiles(root: root),
            isMinor: { false },
            placeAreas: MockWorldSeed.placeAreas,
            serverKeepsPlaceLevels: true
        )
        /// The post's pin on a map framing `span` degrees around Paris.
        func pin(_ id: PostID, span: Double) async throws -> GeoDiscovery_V1_RadarPin? {
            var request = GeoDiscovery_V1_QueryTileRequest()
            request.viewport.swLat = 48.85 - span / 2
            request.viewport.neLat = 48.85 + span / 2
            request.viewport.swLng = 2.36 - span
            request.viewport.neLng = 2.36 + span
            return try await geo.queryTile(request: request, headers: [:]).result.get().pins
                .first { $0.postID == id.rawValue }
        }
        let bercy = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
        for level in PostPlacePrecision.allCases {
            let entry = try await composer.publish(
                media: [.image(PickedImage(picture))], caption: "\(level)", sound: nil, as: nil,
                place: PostPlaceChoice(place: bercy, level: level),
                idempotencyKey: "on-map-\(level.rawValue)", progress: { _ in }
            )
            let wide = try await pin(entry.post.id, span: 12)
            let near = try await pin(entry.post.id, span: 0.1)
            #expect((wide != nil) == (level != .offMap), "\(level) on a map of France")
            #expect((near != nil) == [.precise, .neighbourhood].contains(level), "\(level) in the street")
            guard let wide else { continue }
            #expect(wide.thumbnailURL == entry.post.attachments.first?.thumbnailURL?.absoluteString, "its picture")
            #expect((wide.lat == bercy.latitude) == (level == .precise))
        }
    }
}
