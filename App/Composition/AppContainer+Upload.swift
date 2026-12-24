import Auth
import AuthInterface
import ChatInterface
import Connect
import CoreContracts
import CoreModels
import CoreNetworking
import CoreStorage
#if MOCK_BACKEND
import CoreNetworkingMocks
import MediaPlaybackFixtures
#endif
import FeedInterface
import Foundation
import LaunchArguments
import Maps
import MediaCore
import ProfileInterface
import UIKit
import Upload
import UploadInterface

// Compose and upload (#2375): the upload feature, the post composer and the
// media transport. Its properties are declared in `AppContainer.swift`, since
// an extension holds no stored property; they are built here.
extension AppContainer {
    // ⚠️ THE PIPELINE, WITH NO SCREEN IN FRONT OF IT. The compose screen was
    // deleted with the header "+" (#152): upload is being rebuilt from
    // scratch, and a half-designed screen is not a starting point.
    // `PostComposer` is — IssueUploadTicket → byte upload → CommitUpload →
    // ResolveDelivery → CreatePost → PublishPost is the same flow whatever
    // picks the media, it is covered by tests, and `-mock-compose-demo` still
    // drives it end to end. Whatever the new screens are, they talk to this.
    //
    // The "+" is back, beside the map's search, as a menu (`CreateBarItem`,
    // #2489; the tab bar's from #152 until then). Its Text
    // Post entry is Feed's text page, born empty, publishing through this
    // pipeline; Upload Media still opens an empty screen on purpose — see
    // `UploadFeatureBuilder`.

    /// Built on demand: its only state is what it is handed. The Text Post
    /// screen is Feed's, reached through a closure for the same lazy-cycle
    /// reason Chat's thread screens are (`chatFeature`).
    var uploadFeature: any UploadFeatureBuilding { uploadBuilder }

    /// The builder itself: Chat's send picker (`chatMediaPicker`) takes its
    /// picks, which the interface does not carry.
    var uploadBuilder: UploadFeatureBuilder {
        UploadFeatureBuilder(
            composer: postComposer, textPostScreens: { [unowned self] in self.feedFeature },
            fakeLibraryClips: Self.fakeLibraryClips, placeChoosers: postPlaceChoosers, drafts: postDraftStore,
            outbox: postOutbox
        )
    }

    /// The cities and countries a post's place becomes at those levels
    /// (#3100): the countries from the app's borders. City level is offered
    /// by the mock alone, so the known cities are the mock's.
    static let postPlaceAreas = PostPlaceAreas(cities: knownCities) { latitude, longitude in
        CountryAtlas.shared.postArea(latitude: latitude, longitude: longitude)
    }

    private static var knownCities: [PostPlaceArea] {
        #if MOCK_BACKEND
        return MockWorldSeed.placeCities
        #else
        return []
        #endif
    }

    /// The "Edit post" sheet (#3109): built on demand, holding nothing.
    var postEditor: EditPostAssembly {
        EditPostAssembly(
            editor: PostCaptionEditor(
                postClient: Post_V1_PostServiceClient(client: authenticatedRPCClient), entities: entityStore
            ),
            imagePipeline: imagePipeline,
            // Every open screen hears the store; the gallery kept for the next
            // visit is read again.
            onSaved: { [unowned self] author in self.profileFeature.invalidateGallery(of: author) }
        )
    }

    /// The posts on their way, as the shell and the profile follow them.
    var outgoingPosts: any OutgoingPostsHandling { postOutbox }

    /// Builds `postOutbox` (`AppContainer.swift`): publishes from the stored
    /// drafts, behind whatever the viewer is doing (#3107).
    func makePostOutbox() -> PostOutbox {
        PostOutbox(
            composer: postComposer, drafts: postDraftStore, justPublished: justPublishedPosts,
            fakeLibraryClips: Self.fakeLibraryClips, connectivity: .shared
        )
    }

    /// `-upload-fake-library`'s clips (DEBUG): the mock's synthesised ones
    /// (#2516). The production app ships no synthetic media.
    private static var fakeLibraryClips: FakeLibraryClips? {
        #if MOCK_BACKEND
        return { seconds in PlaceholderVideoFetcher(durationSeconds: seconds) }
        #else
        return nil
        #endif
    }

    /// Where media bytes go: the mock's blob store, or the fleet's object
    /// store. Shared by posts and messages (#681).
    var mediaUploadTransport: any MediaUploadTransport {
        switch environment {
        #if MOCK_BACKEND
        case .mock:
            return MockMediaUploadTransport(store: mockBackend.blobStore, faults: mockNetworkFaults)
        #endif
        case .remote:
            // The media service presigns object-store URLs against the
            // Docker-internal host (minio:9000), unreachable from the
            // client; rewrite to the published host, preserving the signed
            // Host header. Remove once the fleet presigns a reachable host.
            return URLSessionMediaUploadTransport(
                hostRewrite: HostRewrite(from: "minio:9000", to: "localhost:9000")
            )
        }
    }

    /// A post's own (#3107): a background session on the fleet, so an upload
    /// goes on when the app is left. Messages keep the plain one.
    private var postUploadTransport: any MediaUploadTransport {
        switch environment {
        #if MOCK_BACKEND
        case .mock:
            #if DEBUG
            if let sink = Self.uploadSink {
                return UploadSinkTransport(sink: sink, uploads: postUploads, mock: mediaUploadTransport)
            }
            #endif
            return mediaUploadTransport
        #endif
        case .remote: return postUploads
        }
    }

    /// iOS woke the app for `identifier`'s uploads: the outbox is built, so a
    /// post the last process left goes on, and holds the time it needs.
    func postUploadsWoke(_ identifier: String, done: @escaping () -> Void) {
        guard identifier == BackgroundMediaUploadTransport.identifier else { return done() }
        postUploads.handleEvents { done() }
        postOutbox.wokeInBackground()
    }

    #if DEBUG
    /// `-mock-upload-sink http://my-mac.local:8787` (DEBUG, mock): a post's
    /// bytes really cross the network, to `Scripts/upload-sink.py`, through
    /// the background session, before the mock takes them. The one way to see
    /// a background upload on an iPhone without the fleet.
    static var uploadSink: URL? { LaunchArgument.mockUploadSink.value().flatMap { URL(string: $0) } }
    #endif

    // Computed (not lazy): the PostComposer init is actor-isolated, which a
    // stored-property initializer can't call under default-MainActor isolation.
    private(set) var postComposer: PostComposer {
        get {
            if let cachedPostComposer {
                return cachedPostComposer
            }
            let uploadTransport = postUploadTransport
            let composer = PostComposer(
                mediaClient: Media_V1_MediaServiceClient(client: authenticatedRPCClient),
                postClient: Post_V1_PostServiceClient(client: authenticatedRPCClient),
                profileClient: Profile_V1_ProfileServiceClient(client: authenticatedRPCClient),
                authSession: sessionManager,
                viewer: viewerSession,
                uploadTransport: uploadTransport,
                imagePipeline: imagePipeline,
                composedChannel: composedPostChannel,
                entities: entityStore,
                onPublished: { [justPublishedPosts, storageScope] entry in
                    await justPublishedPosts.add(entry, viewedBy: storageScope.owner)
                },
                // The author's just-published clips (#898): the app's one.
                publishedVideos: publishedVideos,
                // A call cut short costs no upload (#3107).
                retry: .patient,
                // A teen's place is a neighbourhood's, always (#2930).
                isMinor: { [teenProtections] in teenProtections.isMinor },
                placeAreas: Self.postPlaceAreas,
                // The server holds a post's point, not its level, until
                // core-platform-backend#1014: City and Country exist in mock
                // mode only (`PostPlaceRules.offered`).
                serverKeepsPlaceLevels: environment.isMock
            )
            cachedPostComposer = composer
            return composer
        }
        set { cachedPostComposer = newValue }
    }

    #if DEBUG
    /// The publisher of `-mock-compose-demo` and `-mock-compose-video-demo`,
    /// over the composer — built when this is read.
    var composeDemo: ComposeDemo { ComposeDemo(composer: postComposer) }
    #endif
}

#if DEBUG
/// Exercises the real upload + create + publish flow, so the compose wiring
/// is verifiable without driving the picker (the app coordinator's
/// `-mock-compose-demo` and `-mock-compose-video-demo`).
struct ComposeDemo: Sendable {
    let composer: PostComposer

    func publish(image: UIImage, caption: String) async {
        _ = try? await composer.publish(media: .image(PickedImage(image)), caption: caption)
    }

    func publish(videoAt source: URL, caption: String) async {
        _ = try? await composer.publish(media: .video(PickedVideo(sourceURL: source)), caption: caption)
    }
}
#endif

#if DEBUG && MOCK_BACKEND
/// See `AppContainer.uploadSink`.
struct UploadSinkTransport: MediaUploadTransport {
    let sink: URL
    let uploads: BackgroundMediaUploadTransport
    let mock: any MediaUploadTransport

    func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
        try await upload(data, using: ticket) { _ in }
    }

    func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
        try await upload(fileURL: fileURL, using: ticket) { _ in }
    }

    func upload(
        _ data: Data, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        _ = try await uploads.upload(data, using: toTheSink(ticket), progress: progress)
        return try await mock.upload(data, using: ticket)
    }

    func upload(
        fileURL: URL, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
    ) async throws -> String {
        _ = try await uploads.upload(fileURL: fileURL, using: toTheSink(ticket), progress: progress)
        return try await mock.upload(fileURL: fileURL, using: ticket)
    }

    private func toTheSink(_ ticket: MediaUploadTicket) -> MediaUploadTicket {
        MediaUploadTicket(
            uploadURL: sink.appending(path: ticket.uploadURL.lastPathComponent), httpMethod: "PUT",
            requiredHeaders: [:], maxSizeBytes: ticket.maxSizeBytes
        )
    }
}
#endif
