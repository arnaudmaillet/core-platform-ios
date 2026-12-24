import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CoreStorage
import EntityStore
import Foundation
import MediaCore
import MediaCoreFixtures
import MediaPlayback
import MediaPlaybackFixtures
import Synchronization
import Testing
import TestSupport
import UIKit
import UploadInterface
@testable import Upload

/// The outbox over the real composer (#3107), against a mock that refuses what
/// the server refuses: a step that fails goes through the one Retry, and what
/// the server ends up with is one post.
@MainActor
struct OutboxRealComposerTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// Takes the clips, and the pictures only when told to.
    private final class Transport: MediaUploadTransport {
        let takesPictures = Mutex(false)
        private let store: MockMediaUploadTransport

        init(store: MockBlobStore) { self.store = MockMediaUploadTransport(store: store) }

        func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
            guard takesPictures.withLock({ $0 }) else { throw MediaUploadError.transport("storage said no") }
            return try await store.upload(data, using: ticket)
        }

        func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
            try await store.upload(fileURL: fileURL, using: ticket)
        }
    }

    private final class Library: MediaLibraryRecalling {
        let clip = MediaLibraryItem(id: "clip", kind: .video(duration: 0.4))
        let file: URL
        init(file: URL) { self.file = file }

        var access: MediaLibraryAccess { .granted }
        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { [clip] }
        func recall(_ ids: [MediaLibraryItem.ID]) async -> [MediaLibraryItem] { ids.contains(clip.id) ? [clip] : [] }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? { nil }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { file }
    }

    private func isFailed(_ outbox: PostOutbox) -> Bool {
        if case .failed = outbox.posts.first?.phase { true } else { false }
    }

    /// A video whose still does not go up (#3134) fails like any post: its card
    /// says so in words, and its Retry sends it, once.
    @Test func aVideoWhoseStillFailsGoesThroughRetryAndLandsOnce() async throws {
        let (bff, blobs, store) = (MockBFF(), MockBlobStore(), MockPostStore())
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: store).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: store).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let transport = Transport(store: blobs)
        let composer = PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(), uploadTransport: transport,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            composedChannel: ComposedPostChannel(), entities: EntityStore(), onPublished: { _ in },
            publishedVideos: PublishedVideoFiles(
                root: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
            )
        )
        let source = try #require(URL(string: "mock://video/outbox-\(UUID().uuidString)?w=64&h=64"))
        let file = try await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10).playableURL(for: source)
        let library = Library(file: file)
        let drafts = PostDraftStore.forTest(scope: StorageScope(owner: .member(account: "acc", profile: nil)))
        let outbox = PostOutbox(
            publisher: PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver()), drafts: drafts.media,
            makeLibrary: { library }, surroundings: FakeSurroundings(), defaults: .forTest()
        )
        var published: [PostID] = []
        let observation = outbox.observeOutcomes { outcome in
            if case .published(let post) = outcome { published.append(post.id) }
        }
        defer { withExtendedLifetime(observation) {} }
        let flow = MediaPostFlow(library: library, work: drafts.media.begin(), places: FakePlaceChoosers())
        flow.draft.items = [library.clip]

        #expect(await flow.keeper.post(through: outbox))
        // An export and an upload, on a machine that may be busy.
        #expect(await settle(looks: 6_000) { isFailed(outbox) })
        #expect(outbox.posts.first?.phase == .failed("A photo or video couldn't be uploaded."))
        #expect(outbox.posts.first?.canRetry == true)
        func sent(_ method: String) -> Int { bff.recordedRequests.filter { $0.path.hasSuffix("/" + method) }.count }
        #expect(sent("CreatePost") == 0, "a video was posted without its still")

        transport.takesPictures.withLock { $0 = true }
        outbox.retry(try #require(outbox.posts.first?.id))
        #expect(await settle(looks: 6_000) { !published.isEmpty })
        #expect(outbox.posts.isEmpty && drafts.media.drafts.isEmpty)

        #expect(sent("CreatePost") == 1 && sent("PublishPost") == 1)
        var request = Post_V1_GetPostRequest()
        request.postID = try #require(published.first).rawValue
        let post = try await Post_V1_PostServiceClient(client: client).getPost(request: request, headers: [:]).result.get()
        #expect(published.count == 1 && post.kind == .mainVideo)
    }
}
