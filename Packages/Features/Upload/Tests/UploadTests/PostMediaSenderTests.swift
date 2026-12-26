import AuthInterface
import Connect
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

/// A post's files leave together, before the app can be left (#3107): with the
/// phone locked, the post's creation is all that is left once they are in.
@MainActor
struct PostMediaSenderTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// Holds every upload until the test lets it in.
    private final class Depot: MediaUploadTransport {
        struct Held: Sendable {
            let isVideo: Bool
            let size: Int64
            let asset: String
            let progress: MediaUploadProgress
            let letIn: @Sendable () -> Void
        }

        private let store: MockMediaUploadTransport
        /// Those waiting, and the assets of all that ever came.
        private let state = Mutex<(held: [Held], assets: [String])>(([], []))

        init(store: MockBlobStore) { self.store = MockMediaUploadTransport(store: store) }

        var held: [Held] { state.withLock { $0.held } }
        var assets: [String] { state.withLock { $0.assets } }

        /// Lets in those that match, the last that came first.
        func letIn(where matches: (Held) -> Bool = { _ in true }) {
            let going = state.withLock { state in
                let going = state.held.filter(matches)
                state.held.removeAll(where: matches)
                return going
            }
            going.reversed().forEach { $0.letIn() }
        }

        /// Lets in the last that came, alone: a file sent again under its key
        /// has the same asset as the one still on its way.
        func letInNewest() {
            state.withLock { $0.held.popLast() }?.letIn()
        }

        private func hold(_ ticket: MediaUploadTicket, _ size: Int64, _ progress: @escaping MediaUploadProgress) async {
            await withCheckedContinuation { continuation in
                state.withLock { state in
                    let asset = ticket.uploadURL.lastPathComponent
                    state.assets.append(asset)
                    state.held.append(Held(
                        isVideo: ticket.requiredHeaders["Content-Type"] == "video/mp4", size: size, asset: asset,
                        progress: progress, letIn: { continuation.resume() }
                    ))
                }
            }
        }

        func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
            try await upload(data, using: ticket) { _ in }
        }
        func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
            try await upload(fileURL: fileURL, using: ticket) { _ in }
        }
        func upload(
            _ data: Data, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
        ) async throws -> String {
            await hold(ticket, Int64(data.count), progress)
            return try await store.upload(data, using: ticket)
        }
        func upload(
            fileURL: URL, using ticket: MediaUploadTicket, progress: @escaping MediaUploadProgress
        ) async throws -> String {
            let size = try fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            await hold(ticket, Int64(size), progress)
            return try await store.upload(fileURL: fileURL, using: ticket)
        }
    }

    /// The mock server, over a network that goes for the first calls on `path`:
    /// they never reach it.
    private final class Tunnel: HTTPClientInterface, @unchecked Sendable {
        private let bff: MockBFF
        private let path: String
        private let left: Mutex<Int>

        init(_ bff: MockBFF, stopping calls: Int, on path: String) {
            (self.bff, self.path) = (bff, path)
            left = Mutex(calls)
        }

        var isOver: Bool { left.withLock { $0 == 0 } }

        @discardableResult
        func unary(
            request: HTTPRequest<Data?>, onMetrics: @escaping @Sendable (HTTPMetrics) -> Void,
            onResponse: @escaping @Sendable (HTTPResponse) -> Void
        ) -> Cancelable {
            let isStopped = request.url.path.hasSuffix(path) && left.withLock { left in
                guard left > 0 else { return false }
                left -= 1
                return true
            }
            guard isStopped else { return bff.unary(request: request, onMetrics: onMetrics, onResponse: onResponse) }
            let error = ConnectError(
                code: .unavailable, message: "offline", exception: URLError(.notConnectedToInternet)
            )
            onResponse(HTTPResponse(
                code: error.code, headers: [:], message: nil, trailers: [:], error: error, tracingInfo: nil
            ))
            return Cancelable(cancel: {})
        }

        func stream(request: HTTPRequest<Data?>, responseCallbacks: ResponseCallbacks) -> RequestCallbacks<Data> {
            bff.stream(request: request, responseCallbacks: responseCallbacks)
        }
    }

    /// A clock the test holds: a wait lasts until it is let go.
    private final class Waits: Sendable {
        private let waiting = Mutex<[CheckedContinuation<Void, Never>]>([])
        var count: Int { waiting.withLock { $0.count } }

        func wait() async { await withCheckedContinuation { one in waiting.withLock { $0.append(one) } } }
        func letGo() {
            let going = waiting.withLock { waiting in
                defer { waiting = [] }
                return waiting
            }
            going.forEach { $0.resume() }
        }
    }

    private final class Library: MediaLibraryRecalling {
        let clip = MediaLibraryItem(id: "clip", kind: .video(duration: 0.4))
        let photo = MediaLibraryItem(id: "photo", kind: .photo)
        let file: URL
        init(file: URL) { self.file = file }

        var access: MediaLibraryAccess { .granted }
        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { [photo, clip] }
        func recall(_ ids: [MediaLibraryItem.ID]) async -> [MediaLibraryItem] {
            [photo, clip].filter { ids.contains($0.id) }
        }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            let square = CGRect(x: 0, y: 0, width: 8, height: 8)
            return UIGraphicsImageRenderer(size: square.size).image { $0.fill(square) }
        }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { file }
    }

    private let bff = MockBFF()
    private let blobs = MockBlobStore()
    private let depot: Depot
    private let phone = FakeSurroundings()
    private let name = "sender-test-\(UUID().uuidString)"

    init() {
        depot = Depot(store: blobs)
        let store = MockPostStore()
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: store).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: store).register(on: bff)
    }

    private func composer(
        posterFrame: @escaping @Sendable (ExportedVideo) async -> UIImage? = {
            await VideoExporter().posterImage(for: $0)
        },
        over tunnel: Tunnel? = nil,
        retry: NetworkRetry = NetworkRetry(delays: [.zero, .zero, .zero])
    ) -> PostComposer {
        let client = ConnectClientFactory.makeUnauthenticated(
            host: "https://mock.bff.local", httpClient: tunnel ?? bff
        )
        return PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(), uploadTransport: depot,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), composedChannel: ComposedPostChannel(),
            entities: EntityStore(), onPublished: { _ in }, posterFrame: posterFrame,
            publishedVideos: PublishedVideoFiles(
                root: FileManager.default.temporaryDirectory
                    .appending(path: UUID().uuidString, directoryHint: .isDirectory)
            ),
            retry: retry
        )
    }

    private func clip() async throws -> URL {
        let source = try #require(URL(string: "mock://video/sender-\(UUID().uuidString)?w=64&h=64"))
        return try await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10).playableURL(for: source)
    }

    private func photo(width: CGFloat = 40) -> PickedImage {
        let square = CGRect(x: 0, y: 0, width: width, height: 20)
        return PickedImage(UIGraphicsImageRenderer(size: square.size).image { $0.fill(square) })
    }

    private func requests(_ method: String) -> Int {
        bff.recordedRequests.filter { $0.path.hasSuffix("/" + method) }.count
    }

    /// The app as one launch builds it, over the same files as the last.
    private func launch(
        _ library: Library, composer: PostComposer? = nil
    ) -> (drafts: PostDraftStore, outbox: PostOutbox) {
        let drafts = PostDraftStore(name: name, scope: StorageScope(owner: .member(account: "acc", profile: nil)))
        let outbox = PostOutbox(
            publisher: PostPublisher(composer: composer ?? self.composer(), photoLibrary: PhotoLibrarySaver()),
            drafts: drafts.media, makeLibrary: { library }, surroundings: phone,
            defaults: .forTest(name)
        )
        return (drafts, outbox)
    }

    private func post(
        _ items: [MediaLibraryItem], from library: Library, through app: (drafts: PostDraftStore, outbox: PostOutbox)
    ) async {
        let flow = MediaPostFlow(library: library, work: app.drafts.media.begin(), places: FakePlaceChoosers())
        flow.draft.items = items
        #expect(await flow.keeper.post(through: app.outbox))
    }

    // MARK: - Together

    /// A photo, a video and its still are all on their way before any of them
    /// is in, and once they are, no other file is asked for.
    @Test func everyFileIsOnItsWayBeforeOneIsIn() async throws {
        let depot = depot
        let drawnBefore = Mutex<Int?>(nil)
        let composer = composer(posterFrame: { exported in
            drawnBefore.withLock { $0 = depot.assets.count }
            return await VideoExporter().posterImage(for: exported)
        })
        let media: [ComposeMedia] = [.image(photo()), .video(PickedVideo(sourceURL: try await clip()))]

        let publish = Task { try await composer.publish(media: media, caption: "Out", as: nil) }
        #expect(await settle(looks: 6_000) { depot.held.count == 3 })

        #expect(drawnBefore.withLock { $0 } == 0, "the still was drawn after a file had left")
        #expect(depot.held.filter { $0.isVideo }.count == 1)
        #expect(requests("IssueUploadTicket") == 3 && requests("CreatePost") == 0)
        depot.letIn()
        let entry = try await publish.value
        #expect(depot.assets.count == 3 && requests("CreatePost") == 1 && requests("PublishPost") == 1)
        #expect(entry.post.attachments.map(\.mimeType) == ["image/jpeg", "video/mp4"])
    }

    /// The carousel is the author's, whichever file is in first.
    @Test func theOrderIsTheAuthorsWhateverComesInFirst() async throws {
        let publish = Task { [composer = composer(), photos = [60, 40, 20].map { photo(width: $0) }] in
            try await composer.publish(media: photos.map { .image($0) }, caption: "Three", as: nil)
        }
        #expect(await settle { depot.held.count == 3 })
        let last = try #require(depot.held.last?.asset)
        depot.letIn { $0.asset == last }
        #expect(await settle { requests("CommitUpload") == 1 })
        depot.letIn()

        let shown = try await publish.value.post.attachments
        let widths = shown.map(\.pixelWidth)
        #expect(widths == widths.sorted(by: >) && Set(widths).count == 3, "\(widths)")
        #expect(Set(shown.compactMap(\.assetID)) == Set(depot.assets))
    }

    /// A photo is in, and the network goes before the server can be told: the
    /// one beside it stays on its way, and neither is sent again.
    @Test(arguments: ["/IssueUploadTicket", "/CommitUpload", "/ResolveDelivery", "/CreatePost", "/PublishPost"])
    func aShortCallCutCostsNoUpload(_ call: String) async throws {
        let tunnel = Tunnel(bff, stopping: 2, on: call)
        let publish = Task { [composer = composer(over: tunnel), photos = [photo(), photo(width: 60)]] in
            try await composer.publish(
                media: photos.map { .image($0) }, caption: "Tunnel", as: nil, idempotencyKey: "tunnel-\(name)"
            )
        }
        #expect(await settle { depot.held.count == 2 })
        let first = try #require(depot.held.first?.asset)
        depot.letIn { $0.asset == first }
        #expect(await settle { requests("ResolveDelivery") >= 1 })
        #expect(depot.held.count == 1, "the other upload was dropped")
        depot.letIn()

        _ = try await publish.value
        #expect(tunnel.isOver && depot.assets.count == 2)
        #expect(requests("CreatePost") == (call == "/PublishPost" ? 3 : 1))
    }

    /// Woken with the phone locked, no network yet, and iOS's time runs out
    /// while the post waits to ask again: nothing has failed, and it goes on
    /// from there when the app runs, with no file sent twice.
    @Test func timeRunningOutBetweenTwoTriesLosesNothing() async throws {
        let (tunnel, waits) = (Tunnel(bff, stopping: 2, on: "/CreatePost"), Waits())
        let library = Library(file: try await clip())
        let app = launch(library, composer: composer(
            over: tunnel, retry: NetworkRetry(delays: [.seconds(1), .seconds(2)], pause: { _ in await waits.wait() })
        ))
        var said: [OutgoingPostOutcome] = []
        let observation = app.outbox.observeOutcomes { said.append($0) }
        await post([library.photo], from: library, through: app)
        #expect(await settle { depot.held.count == 1 })
        phone.isInBackground = true
        app.outbox.wokeInBackground()
        depot.letIn()
        #expect(await settle { waits.count == 1 })

        // iOS takes the time back, and stops the app for a while.
        phone.holdBackgroundTime(false)
        #expect(said.isEmpty && app.drafts.media.drafts.isEmpty)
        if case .posting = app.outbox.posts.first?.phase {} else { Issue.record("no longer on its way") }

        phone.isInBackground = false
        waits.letGo()
        #expect(await settle { waits.count == 1 })
        waits.letGo()
        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(requests("CreatePost") == 1 && depot.assets.count == 1)
        if case .published = said.first {} else { Issue.record("\(said)") }
        withExtendedLifetime(observation) {}
    }

    /// Every try spent with the app away: the post waits for the app, not for
    /// its author, and goes out once.
    @Test func triesAllSpentWithTheAppAwayWaitForTheApp() async throws {
        let tunnel = Tunnel(bff, stopping: 2, on: "/CreatePost")
        let library = Library(file: try await clip())
        let app = launch(library, composer: composer(over: tunnel, retry: NetworkRetry(delays: [.zero])))
        await post([library.photo], from: library, through: app)
        #expect(await settle { depot.held.count == 1 })
        phone.isInBackground = true
        app.outbox.wokeInBackground()
        depot.letIn()

        #expect(await settle { tunnel.isOver && !phone.holdsTime })
        #expect(app.outbox.posts.count == 1 && app.drafts.media.drafts.isEmpty)
        phone.isInBackground = false
        #expect(await settle { depot.held.count == 1 })
        depot.letIn()

        #expect(await settle { app.outbox.posts.isEmpty })
        #expect(app.drafts.media.drafts.isEmpty)
        #expect(requests("CreatePost") == 1 && Set(depot.assets).count == 1)
    }

    /// A file the server refuses is the post's failure, in words, and the
    /// others stop with it.
    @Test func aFileRefusedFailsThePostInWords() async throws {
        bff.register(path: "/media.v1.MediaService/CommitUpload") {
            (_: Media_V1_CommitUploadRequest) -> Result<Media_V1_CommitUploadResponse, ConnectError> in
            .failure(ConnectError(code: .invalidArgument, message: "no"))
        }
        let publish = Task { [composer = composer(), photos = [photo(), photo(width: 60)]] in
            try await composer.publish(media: photos.map { .image($0) }, caption: "No", as: nil)
        }
        #expect(await settle { depot.held.count == 2 })
        depot.letIn()

        await #expect {
            _ = try await publish.value
        } throws: { error in
            guard case ComposeError.media(let words, _) = error else { return false }
            return words == "A photo or video couldn't be uploaded."
        }
        #expect(requests("CreatePost") == 0)
    }

    // MARK: - Once

    /// The app dies with the video on its way, its still in: the next launch
    /// sends the video, and the still it had is the post's.
    @Test func aStillAlreadySentIsNotSentAgainAfterARelaunch() async throws {
        let library = Library(file: try await clip())
        let first = launch(library)
        await post([library.clip], from: library, through: first)
        #expect(await settle(looks: 6_000) { depot.held.count == 2 })
        let still = try #require(depot.held.first { !$0.isVideo }?.asset)
        depot.letIn { !$0.isVideo }
        let folder = try #require(first.outbox.posts.first?.coverURL.deletingLastPathComponent())
        #expect(await settle(looks: 6_000) { isKept(still, in: folder) })

        let next = launch(library)
        #expect(await settle(looks: 6_000) { depot.held.filter { $0.isVideo }.count == 2 })
        #expect(depot.held.allSatisfy { $0.isVideo }, "the still went out again")
        // The first process's is nobody's any more: only the newest lands.
        depot.letInNewest()

        #expect(await settle(looks: 6_000) { next.outbox.posts.isEmpty })
        #expect(requests("CreatePost") == 1)
        withExtendedLifetime(first.outbox) {}
        first.outbox.cancel(first.outbox.posts.first?.id ?? "")
        depot.letIn()
    }

    private func isKept(_ asset: String, in folder: URL) -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.contains { (try? String(contentsOf: $0, encoding: .utf8))?.contains(asset) == true }
    }

    /// It goes with the clip's key, across a relaunch, and not for ever.
    @Test func aStillIsKeptWithItsClip() throws {
        let sent = SentStill(assetID: "a", url: URL(fileURLWithPath: "/a"), sentAt: Date(timeIntervalSince1970: 1_000))
        let keys = PublishKeyring()
        let key = keys.uploadKey(for: "clip", edits: .untouched)
        keys.keep(sent, for: key)
        keys.keep(sent, for: "nobody's")

        let next = PublishKeyring()
        next.restore(try #require(keys.data))
        #expect(next.sentStill(for: next.uploadKey(for: "clip", edits: .untouched)) == sent)
        var trimmed = MediaEdits()
        trimmed.soundtrack = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/song.m4a"), title: "Song")
        #expect(next.sentStill(for: next.uploadKey(for: "clip", edits: trimmed)) == nil, "another film's still")

        #expect(sent.isGood(at: Date(timeIntervalSince1970: 1_000 + SentStill.lifetime - 1)))
        #expect(!sent.isGood(at: Date(timeIntervalSince1970: 1_000 + SentStill.lifetime)))
        #expect(!sent.isGood(at: Date(timeIntervalSince1970: 0)))
    }

    // MARK: - How far

    /// The card follows the bytes, and holds when the system starts an upload
    /// over.
    @Test func theCardFollowsTheBytesAndNeverGoesBack() async throws {
        let library = Library(file: try await clip())
        let app = launch(library)
        await post([library.clip], from: library, through: app)
        #expect(await settle(looks: 6_000) { depot.held.count == 2 })
        func share() -> Double {
            if case .posting(let share) = app.outbox.posts.first?.phase { share } else { -1 }
        }
        let start = share()
        #expect(start < 0.35, "\(start) before a byte has gone")
        // The clip and its still alike: neither's weight is the test's.
        let files = depot.held
        func gone(_ part: Double) { files.forEach { $0.progress(Int64(Double($0.size) * part)) } }

        gone(0.5)
        #expect(await settle { share() > start + 0.3 })
        let half = share()
        #expect(half < 0.7)
        gone(0.1)
        gone(0.25)
        gone(0.75)
        #expect(await settle { share() > half + 0.1 })
        #expect(app.outbox.posts.first?.canCancel == true)
        gone(1)
        #expect(await settle { share() > 0.9 })
        #expect(app.outbox.posts.first?.canCancel == true, "sent is not in: it can still be taken back")

        depot.letIn()
        #expect(await settle(looks: 6_000) { app.outbox.posts.isEmpty })
    }

    /// A photo of a tenth of the weight is a tenth of the way.
    @Test func eachFileCountsForItsWeight() {
        let told = Mutex<[Double]>([])
        let tally = UploadTally(sizes: [100, 900]) { share in told.withLock { $0.append(share) } }
        tally.sent(100, of: 0)
        tally.sent(450, of: 1)
        tally.sent(3, of: 1)
        tally.sent(451, of: 1)
        tally.sent(900, of: 1)
        tally.isIn(1)

        #expect(told.withLock { $0 } == [0.1, 0.55, 1])
    }

    // MARK: - On the screen

    /// The network goes in the middle of an upload, the card on screen: it says
    /// so, and says when it goes on.
    @Test func aCardOnScreenSaysWhenTheNetworkGoes() async throws {
        let library = Library(file: try await clip())
        let app = launch(library)
        await post([library.photo], from: library, through: app)
        #expect(await settle { depot.held.count == 1 })
        let card = OutgoingPostsView(outgoing: app.outbox, actions: OutgoingPostActions(
            cancel: { _ in }, retry: { _ in }, edit: { _, _ in }, delete: { _, _ in }
        ))
        let row = try #require(card.debugRows.first)
        #expect(row.debugTitle?.hasPrefix("Posting") == true)

        phone.isOnline = false
        #expect(row.debugTitle == "Waiting for network")
        phone.isOnline = true
        #expect(row.debugTitle?.hasPrefix("Posting") == true)

        depot.letIn()
        #expect(await settle { app.outbox.posts.isEmpty })
    }
}
