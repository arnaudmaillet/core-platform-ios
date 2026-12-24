import AuthInterface
import AVFoundation
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CryptoKit
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import MediaPlaybackFixtures
import Testing
import UIKit
@testable import Upload

/// On the mock, a published post is served the media its author uploaded
/// (#3132): a clip used to come back as a flat colour, so neither its quality
/// nor its length could be judged.
@MainActor
struct PublishedMediaDeliveryTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// The mock's transport, keeping the hash of each file it is given.
    private final class Wire: MediaUploadTransport, @unchecked Sendable {
        private let transport: MockMediaUploadTransport
        private let lock = NSLock()
        private var hashes: [String] = []

        init(_ store: MockBlobStore) { transport = MockMediaUploadTransport(store: store) }

        var sent: [String] { lock.withLock { hashes } }

        func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
            try await transport.upload(data, using: ticket)
        }

        func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
            let hash = try PublishedMediaDeliveryTests.hash(fileURL)
            lock.withLock { hashes.append(hash) }
            return try await transport.upload(fileURL: fileURL, using: ticket)
        }
    }

    /// The app's own mock, and a composer over it.
    private struct Published {
        let backend: MockBackend
        let wire: Wire

        init() {
            backend = MockBackend()
            wire = Wire(backend.blobStore)
        }

        func post(_ media: ComposeMedia) async throws -> Post_V1_PostView {
            let client = backend.makeRPCClient()
            let clips = FileManager.default.temporaryDirectory
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            let composer = PostComposer(
                mediaClient: Media_V1_MediaServiceClient(client: client),
                postClient: Post_V1_PostServiceClient(client: client),
                profileClient: Profile_V1_ProfileServiceClient(client: client),
                authSession: Session(),
                uploadTransport: wire,
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
                composedChannel: ComposedPostChannel(), entities: EntityStore(), onPublished: { _ in },
                publishedVideos: PublishedVideoFiles(root: clips)
            )
            let entry = try await composer.publish(media: [media], caption: "mine", as: nil)
            var request = Post_V1_GetPostRequest()
            request.postID = entry.post.id.rawValue
            return try #require(await Post_V1_PostServiceClient(client: client)
                .getPost(request: request, headers: [:]).message)
        }
    }

    private nonisolated static func hash(_ file: URL) throws -> String {
        SHA256.hash(data: try Data(contentsOf: file, options: .mappedIfSafe)).map { String(format: "%02x", $0) }.joined()
    }

    /// Read back, the post is a video whose address plays the uploaded file:
    /// the same bytes, whole, with its sound.
    @Test func aPublishedClipPlaysTheFileThatWasUploaded() async throws {
        let clip = try #require(MockClipCatalog.shared.clip(id: "clip-209"))
        let address = try #require(URL(string: "mock://video/\(clip.id)"))
        let source = try #require(MockClipCatalog.shared.fileURL(forVideo: address))
        let length = try await AVURLAsset(url: source).load(.duration).seconds
        let published = Published()

        let view = try await published.post(.video(PickedVideo(sourceURL: source)))

        #expect(view.kind == .mainVideo)
        let attachment = try #require(view.attachments.first)
        #expect(attachment.mimeType == "video/mp4", "read back as \(attachment.mimeType)")
        #expect(MockMediaFixtures.frameZeroSource(of: attachment.thumbnailURL) == attachment.cdnURL)
        let store = published.backend.blobStore
        let player = PlaceholderVideoFetcher(bundledClip: { store.clip(for: $0) })
        let played = try await player.playableURL(for: try #require(URL(string: attachment.cdnURL)))
        #expect(try [Self.hash(played)] == published.wire.sent, "not the file that was uploaded")

        let asset = AVURLAsset(url: played)
        let seconds = try await asset.load(.duration).seconds
        #expect(abs(seconds - length) < 0.1, "\(seconds)s of \(length)s")
        #expect(try await !asset.loadTracks(withMediaType: .audio).isEmpty, "without its sound")
    }

    /// And a photo is drawn from its own bytes.
    @Test func aPublishedPhotoIsDrawnFromItsOwnBytes() async throws {
        let picture = UIGraphicsImageRenderer(size: CGSize(width: 60, height: 40)).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 30, height: 40))
            UIColor.blue.setFill()
            context.fill(CGRect(x: 30, y: 0, width: 30, height: 40))
        }
        let published = Published()

        let view = try await published.post(.image(PickedImage(picture)))

        let attachment = try #require(view.attachments.first)
        #expect(view.kind == .carousel && attachment.mimeType.hasPrefix("image/"))
        let store = published.backend.blobStore
        let fetcher = PlaceholderImageFetcher(bundledPhoto: { store.picture(for: $0) })
        let drawn = try await fetcher.fetchImageData(for: try #require(URL(string: attachment.cdnURL)))
        #expect(drawn == (try MediaEncoder().encode(picture).data))
    }
}
