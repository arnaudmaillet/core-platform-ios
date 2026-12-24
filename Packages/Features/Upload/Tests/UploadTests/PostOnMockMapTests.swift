import AuthInterface
import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CoreStorage
import EntityStore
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

    private let channel = ComposedPostChannel()
    private let entities = EntityStore()
    private let published = JustPublishedPosts(viewerEvents: ViewerEvents())
    private static let bercy = PostPlace(name: "Skatepark de Bercy", latitude: 48.8349, longitude: 2.3814)

    private func phone() throws -> (composer: PostComposer, client: any ProtocolClientInterface) {
        let defaults = try #require(UserDefaults(suiteName: "post-on-map-\(UUID().uuidString)"))
        let backend = MockBackend(persistence: defaults)
        let client = backend.makeRPCClient()
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        return (PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            uploadTransport: MockMediaUploadTransport(store: backend.blobStore),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: channel, entities: entities,
            onPublished: { [published] in await published.add($0) },
            publishedVideos: PublishedVideoFiles(root: root),
            isMinor: { false },
            placeAreas: MockWorldSeed.placeAreas,
            serverKeepsPlaceLevels: true
        ), client)
    }

    /// The post's pin on a map framing `span` degrees around Paris.
    private func pin(
        _ id: PostID, span: Double, from client: any ProtocolClientInterface
    ) async throws -> GeoDiscovery_V1_RadarPin? {
        var request = GeoDiscovery_V1_QueryTileRequest()
        request.viewport.swLat = 48.85 - span / 2
        request.viewport.neLat = 48.85 + span / 2
        request.viewport.swLng = 2.36 - span
        request.viewport.neLng = 2.36 + span
        return try await GeoDiscovery_V1_GeoDiscoveryServiceClient(client: client)
            .queryTile(request: request, headers: [:]).result.get().pins.first { $0.postID == id.rawValue }
    }

    @Test func aPhotoIsOnTheMapAtEachLevel() async throws {
        let (composer, client) = try phone()
        let bercy = Self.bercy
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
        for level in PostPlacePrecision.allCases {
            let entry = try await composer.publish(
                media: [.image(PickedImage(picture))], caption: "\(level)", sound: nil, as: nil,
                place: PostPlaceChoice(place: bercy, level: level),
                idempotencyKey: "on-map-\(level.rawValue)", progress: { _ in }
            )
            let wide = try await pin(entry.post.id, span: 12, from: client)
            let near = try await pin(entry.post.id, span: 0.1, from: client)
            #expect((wide != nil) == (level != .offMap), "\(level) on a map of France")
            #expect((near != nil) == [.precise, .neighbourhood].contains(level), "\(level) in the street")
            #expect((entry.post.mapPoint != nil) == (level != .offMap))
            guard let wide else { continue }
            // The point the app draws it at before the map answers (#3108).
            let point = try #require(entry.post.mapPoint)
            #expect(point.level == level && point.latitude == wide.lat && point.longitude == wide.lng)
            #expect(wide.thumbnailURL == entry.post.attachments.first?.thumbnailURL?.absoluteString, "its picture")
            #expect((wide.lat == bercy.latitude) == (level == .precise))
        }
    }

    /// Every kind of post (#3108): on the map, first in its author's list, and
    /// whole in the app's store before any screen hears of it.
    @Test func everyKindIsOnTheMapAndInItsAuthorsPosts() async throws {
        let (composer, client) = try phone()
        let place = PostPlaceChoice(place: Self.bercy, level: .precise)
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 8, height: 8)).image { _ in }
        let take = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).m4a")
        try Data("a voice".utf8).write(to: take)
        defer { try? FileManager.default.removeItem(at: take) }
        var heard = await channel.entries().makeAsyncIterator()

        let carousel = try await composer.publish(
            media: [.image(PickedImage(picture)), .image(PickedImage(picture))], caption: "two", sound: nil, as: nil,
            place: place, idempotencyKey: "kind-carousel", progress: { _ in }
        )
        let text = try await composer.publish(
            media: [], caption: "words", sound: nil, as: nil, place: place, idempotencyKey: "kind-text",
            progress: { _ in }
        )
        let voice = try await composer.publishVoicePost(
            caption: "", voice: TextPostVoice(fileURL: take, duration: 2, waveform: []), place: place, as: nil,
            idempotencyKey: "kind-voice"
        )

        for entry in [carousel, text, voice] {
            let announced = await heard.next()
            #expect(announced == entry)
            #expect(published.contains(entry.post.id), "said to be out before its author can see it")
            #expect(try await pin(entry.post.id, span: 0.1, from: client) != nil)
            #expect(entry.post.mapPoint?.latitude == Self.bercy.latitude)
            let held = entities.post(entry.post.id)
            #expect(held?.post == entry.post && held?.likeCount == 0 && held?.commentCount == 0)
            let listed = await composer.earlierPosts(of: entry.author.id)
            #expect(listed?.newest.contains(entry.post.id) == true)
        }
    }
}
