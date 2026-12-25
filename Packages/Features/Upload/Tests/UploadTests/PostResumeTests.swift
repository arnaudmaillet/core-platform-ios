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

/// A post cut short goes on from what had arrived (#3158): no file is sent
/// twice, no video is made twice, and nothing outlives the post.
@MainActor
struct PostResumeTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// The uploads of one launch: each waits for the test, which lets some in
    /// and breaks the others.
    private final class Line: MediaUploadTransport {
        private struct Waiting {
            let isVideo: Bool
            let answer: CheckedContinuation<Void, any Error>
        }

        private let store: MockMediaUploadTransport
        private let state = Mutex<(waiting: [Waiting], assets: [String], isOpen: Bool)>(([], [], false))

        init(store: MockBlobStore) { self.store = MockMediaUploadTransport(store: store) }

        /// Every file that was put on this line, let in or not.
        var assets: [String] { state.withLock { $0.assets } }
        var waiting: Int { state.withLock { $0.waiting.count } }

        func letIn(_ count: Int = .max, where matches: (_ isVideo: Bool) -> Bool = { _ in true }) {
            take(count, matches).forEach { $0.answer.resume() }
        }
        /// Whatever waits, and whatever comes from now on.
        func open() {
            state.withLock { $0.isOpen = true }
            letIn()
        }
        func fail(_ error: any Error) { take(.max) { _ in true }.forEach { $0.answer.resume(throwing: error) } }

        private func take(_ count: Int, _ matches: (Bool) -> Bool) -> [Waiting] {
            state.withLock { state in
                var taken: [Waiting] = [], left: [Waiting] = []
                for one in state.waiting {
                    if taken.count < count, matches(one.isVideo) { taken.append(one) } else { left.append(one) }
                }
                state.waiting = left
                return taken
            }
        }

        private func wait(_ ticket: MediaUploadTicket, isVideo: Bool) async throws {
            try await withCheckedThrowingContinuation { answer in
                let isOpen = state.withLock { state in
                    state.assets.append(ticket.uploadURL.lastPathComponent)
                    if !state.isOpen { state.waiting.append(Waiting(isVideo: isVideo, answer: answer)) }
                    return state.isOpen
                }
                if isOpen { answer.resume() }
            }
        }

        func upload(_ data: Data, using ticket: MediaUploadTicket) async throws -> String {
            try await wait(ticket, isVideo: false)
            return try await store.upload(data, using: ticket)
        }

        func upload(fileURL: URL, using ticket: MediaUploadTicket) async throws -> String {
            try await wait(ticket, isVideo: true)
            return try await store.upload(fileURL: fileURL, using: ticket)
        }
    }

    /// The mock server, whose first CreatePost calls are refused over a file.
    private final class Refusing: HTTPClientInterface, @unchecked Sendable {
        private let bff: MockBFF
        private let left: Mutex<Int>
        init(_ bff: MockBFF, refusals: Int) {
            self.bff = bff
            left = Mutex(refusals)
        }

        @discardableResult
        func unary(
            request: HTTPRequest<Data?>, onMetrics: @escaping @Sendable (HTTPMetrics) -> Void,
            onResponse: @escaping @Sendable (HTTPResponse) -> Void
        ) -> Cancelable {
            let isRefused = request.url.path.hasSuffix("/CreatePost") && left.withLock { left in
                defer { left = max(left - 1, 0) }
                return left > 0
            }
            guard isRefused else { return bff.unary(request: request, onMetrics: onMetrics, onResponse: onResponse) }
            let error = ConnectError(code: .failedPrecondition, message: "media asset is not usable")
            onResponse(HTTPResponse(
                code: error.code, headers: [:], message: nil, trailers: [:], error: error, tracingInfo: nil
            ))
            return Cancelable(cancel: {})
        }

        func stream(request: HTTPRequest<Data?>, responseCallbacks: ResponseCallbacks) -> RequestCallbacks<Data> {
            bff.stream(request: request, responseCallbacks: responseCallbacks)
        }
    }

    private final class Library: MediaLibraryRecalling {
        var items: [MediaLibraryItem]
        /// Each clip's own film.
        private(set) var films: [String: URL] = [:]
        var versions: [String: String] = [:]

        init(photos: Int, clips: [URL] = []) {
            items = (0..<photos).map { MediaLibraryItem(id: "photo-\($0)", kind: .photo) }
            for (index, film) in clips.enumerated() {
                films["clip-\(index)"] = film
                items.append(MediaLibraryItem(id: "clip-\(index)", kind: .video(duration: 0.4)))
            }
        }

        /// A film made again now would fail: whatever goes out was made before.
        func spoilTheFilms() throws { for film in films.values { try Data([0]).write(to: film) } }

        var access: MediaLibraryAccess { .granted }
        func requestAccess() async -> MediaLibraryAccess { access }
        func presentLimitedPicker(from host: UIViewController) {}
        func albums() async -> [MediaLibraryAlbum] { [] }
        func items(in album: MediaLibraryAlbum.ID) async -> [MediaLibraryItem] { items }
        func recall(_ ids: [MediaLibraryItem.ID]) async -> [MediaLibraryItem] { items.filter { ids.contains($0.id) } }
        func version(of item: MediaLibraryItem.ID) -> String? { versions[item] }
        func thumbnail(for item: MediaLibraryItem.ID, size: CGSize) async -> UIImage? {
            let index = items.firstIndex { $0.id == item } ?? 0
            let own = CGRect(x: 0, y: 0, width: 20 + index * 4, height: 20)
            return UIGraphicsImageRenderer(size: own.size).image { $0.fill(own) }
        }
        func videoFile(for item: MediaLibraryItem.ID) async -> URL? { films[item] }
    }

    private struct App {
        let drafts: PostDraftStore
        let outbox: PostOutbox
        let line: Line
    }

    private let bff = MockBFF()
    private let blobs = MockBlobStore()
    private let phone = FakeSurroundings()
    private let name = "resume-test-\(UUID().uuidString)"

    init() {
        let store = MockPostStore()
        MockAuthService().register(on: bff)
        MockSocialServices(postStore: store).register(on: bff)
        MockMediaService(store: blobs).register(on: bff)
        MockPostAuthoringService(store: store).register(on: bff)
    }

    /// The app as one launch builds it, over the same files as the last.
    private func launch(_ library: Library, refusals: Int = 0) -> App {
        let line = Line(store: blobs)
        let client = ConnectClientFactory.makeUnauthenticated(
            host: "https://mock.bff.local", httpClient: Refusing(bff, refusals: refusals)
        )
        let composer = PostComposer(
            mediaClient: Media_V1_MediaServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(), uploadTransport: line,
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), composedChannel: ComposedPostChannel(),
            entities: EntityStore(), onPublished: { _ in },
            publishedVideos: PublishedVideoFiles(
                root: FileManager.default.temporaryDirectory
                    .appending(path: UUID().uuidString, directoryHint: .isDirectory)
            )
        )
        let drafts = PostDraftStore(name: name, scope: StorageScope(owner: .member(account: "acc", profile: nil)))
        let outbox = PostOutbox(
            publisher: PostPublisher(composer: composer, photoLibrary: PhotoLibrarySaver()), drafts: drafts.media,
            makeLibrary: { library }, surroundings: phone, defaults: .forTest(name)
        )
        return App(drafts: drafts, outbox: outbox, line: line)
    }

    private func post(_ library: Library, through app: App) async {
        let flow = MediaPostFlow(library: library, work: app.drafts.media.begin(), places: FakePlaceChoosers())
        flow.draft.items = library.items
        #expect(await flow.keeper.post(through: app.outbox))
    }

    private func film() async throws -> URL {
        let source = try #require(URL(string: "mock://video/resume-\(UUID().uuidString)?w=64&h=64"))
        let made = try await PlaceholderVideoFetcher(durationSeconds: 0.4, framesPerSecond: 10).playableURL(for: source)
        let own = FileManager.default.temporaryDirectory.appending(path: "film-\(UUID().uuidString).mp4")
        try FileManager.default.copyItem(at: made, to: own)
        return own
    }

    private func requests(_ method: String) -> Int {
        bff.recordedRequests.filter { $0.path.hasSuffix("/" + method) }.count
    }

    private func isFailed(_ app: App) -> Bool {
        if case .failed = app.outbox.posts.first?.phase { true } else { false }
    }

    private func share(_ app: App) -> Double? {
        switch app.outbox.posts.first?.phase {
        case .posting(let share), .waiting(let share): share
        default: nil
        }
    }

    /// What this test's posts keep on the phone.
    private var files: [URL] {
        let root = URL.applicationSupportDirectory.appending(path: "MediaDrafts/\(name)", directoryHint: .isDirectory)
        return FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
    }
    private var preparedFilms: [URL] { files.filter { $0.deletingLastPathComponent().lastPathComponent == "prepared" } }

    /// How many files the post on its way knows to have arrived.
    private func kept() -> Int {
        files.filter { $0.lastPathComponent == "publish.json" }.reduce(0) { count, file in
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            return max(count, text.components(separatedBy: "\"assetID\"").count - 1)
        }
    }

    /// Lets `count` in, and waits until the post has them down.
    private func arrive(_ count: Int, on app: App, of total: Int) async {
        #expect(await settle(looks: 6_000) { app.line.waiting == total })
        app.line.letIn(count)
        #expect(await settle(looks: 6_000) { kept() == count })
    }

    // MARK: - After a cut

    /// Ten items, a clip among them: eleven files, four in when the app dies.
    @Test func afterARelaunchOnlyWhatHadNotArrivedIsSent() async throws {
        let library = Library(photos: 9, clips: [try await film()])
        let first = launch(library)
        await post(library, through: first)
        await arrive(4, on: first, of: 11)
        try library.spoilTheFilms()

        let next = launch(library)
        #expect(await settle { !next.outbox.posts.isEmpty })
        var shares = [try #require(share(next))]
        let watching = next.outbox.observePosts { [weak outbox = next.outbox] in
            if case .posting(let share) = outbox?.posts.first?.phase { shares.append(share) }
        }
        // A file is written down a moment before the first card counts it.
        #expect(
            await settle { abs((share(first) ?? 0) - shares[0]) < 0.02 },
            "\(shares[0]) after \(share(first) ?? 0)"
        )
        #expect(shares[0] > 0.2)
        #expect(await settle(looks: 6_000) { next.line.waiting == 7 })
        next.line.open()
        #expect(await settle(looks: 6_000) { next.outbox.posts.isEmpty })

        #expect(next.line.assets.count == 7, "what had arrived was sent again")
        #expect(requests("CreatePost") == 1 && requests("PublishPost") == 1)
        #expect(shares == shares.sorted(), "it went back: \(shares)")
        #expect(preparedFilms.isEmpty)
        withExtendedLifetime((first.outbox, watching)) {}
        first.line.fail(URLError(.cancelled))
    }

    @Test func whenTheNetworkIsBackOnlyWhatHadNotArrivedIsSent() async throws {
        let library = Library(photos: 9, clips: [try await film()])
        let app = launch(library)
        await post(library, through: app)
        await arrive(4, on: app, of: 11)
        try library.spoilTheFilms()

        phone.isOnline = false
        app.line.fail(URLError(.notConnectedToInternet))
        #expect(await settle { if case .waiting = app.outbox.posts.first?.phase { true } else { false } })
        phone.isOnline = true
        #expect(await settle(looks: 6_000) { app.line.waiting == 7 })
        app.line.open()

        #expect(await settle(looks: 6_000) { app.outbox.posts.isEmpty })
        #expect(app.line.assets.count == 11 + 7 && Set(app.line.assets).count == 11)
        #expect(requests("CreatePost") == 1)
    }

    /// The clip fails, its still in: Retry sends the clip as it was made, and
    /// nothing else.
    @Test func retrySendsTheVideoItHadMade() async throws {
        let library = Library(photos: 1, clips: [try await film()])
        let app = launch(library)
        await post(library, through: app)
        #expect(await settle(looks: 6_000) { app.line.waiting == 3 })
        app.line.letIn { isVideo in !isVideo }
        #expect(await settle { kept() == 2 })
        app.line.fail(MediaUploadError.transport("no"))
        #expect(await settle { isFailed(app) })
        #expect(preparedFilms.count == 1)
        try library.spoilTheFilms()

        app.outbox.retry(try #require(app.outbox.posts.first?.id))
        #expect((share(app) ?? 0) > 0.2, "back to 0")
        #expect(await settle(looks: 6_000) { app.line.waiting == 1 })
        app.line.open()

        #expect(await settle(looks: 6_000) { app.outbox.posts.isEmpty })
        #expect(app.line.assets.count == 4 && Set(app.line.assets).count == 3, "not the file it had begun with")
        #expect(requests("CreatePost") == 1 && app.drafts.media.drafts.isEmpty)
        #expect(preparedFilms.isEmpty)
    }

    // MARK: - Changed, or lost

    /// One photo of a failed post edited by its author: it goes again, alone,
    /// and the clip beside it is not made again.
    @Test(arguments: [false, true])
    func onlyTheItemThatChangedIsSentAgain(_ isChangedInPhotos: Bool) async throws {
        let library = Library(photos: 3, clips: [try await film()])
        library.versions = ["photo-0": "1", "photo-1": "1", "photo-2": "1", "clip-0": "1"]
        let app = launch(library)
        await post(library, through: app)
        #expect(await settle(looks: 6_000) { app.line.waiting == 5 })
        app.line.letIn { isVideo in !isVideo }
        #expect(await settle { kept() == 4 })
        app.line.fail(MediaUploadError.transport("no"))
        #expect(await settle { isFailed(app) })
        try library.spoilTheFilms()

        let opened = try await MediaPostFlow.restore(
            app.drafts.media.open(try #require(app.outbox.posts.first?.id)), library: library,
            places: FakePlaceChoosers(), isSaved: true
        ).flow
        if isChangedInPhotos {
            library.versions["photo-1"] = "2"
        } else {
            var dressed = MediaEdits()
            dressed.filter = .mono
            opened.draft.adopt(["photo-1": dressed], for: [library.items[1]])
        }
        #expect(await opened.keeper.post(through: app.outbox))
        #expect(await settle(looks: 6_000) { app.line.waiting == 2 })
        app.line.open()

        #expect(await settle(looks: 6_000) { app.outbox.posts.isEmpty })
        #expect(app.line.assets.count == 5 + 2, "the photo, and the clip that had not arrived")
        #expect(requests("CreatePost") == 1)
        #expect(preparedFilms.isEmpty)
    }

    /// Gone from the server before the next try, it is sent again unasked.
    @Test func aFileTheServerLostIsSentAgain() async throws {
        let library = Library(photos: 4)
        let first = launch(library)
        await post(library, through: first)
        await arrive(3, on: first, of: 4)
        blobs.lose(try #require(first.line.assets.first))

        let next = launch(library)
        #expect(await settle(looks: 6_000) { next.line.waiting == 2 })
        next.line.open()

        #expect(await settle(looks: 6_000) { next.outbox.posts.isEmpty })
        #expect(next.line.assets.count == 2 && next.drafts.media.drafts.isEmpty)
        #expect(requests("CreatePost") == 1)
        withExtendedLifetime(first.outbox) {}
        first.line.fail(URLError(.cancelled))
    }

    /// Gone between the question and the post, which the server refuses: every
    /// file goes again, and the author hears nothing of it.
    @Test func aPostRefusedOverALostFileGoesAgainWhole() async throws {
        let library = Library(photos: 3)
        let first = launch(library)
        await post(library, through: first)
        await arrive(2, on: first, of: 3)

        let next = launch(library, refusals: 1)
        var said: [OutgoingPostOutcome] = []
        let hearing = next.outbox.observeOutcomes { said.append($0) }
        // Read back first: until then nothing is on its way.
        #expect(await settle(looks: 6_000) { next.line.waiting == 1 })
        next.line.open()

        #expect(await settle(looks: 6_000) { next.outbox.posts.isEmpty })
        #expect(next.line.assets.count == 1 + 3)
        #expect(await settle { said.count == 1 })
        if case .published = said.first {} else { Issue.record("\(said)") }
        #expect(requests("CreatePost") == 1, "the refused one never reached the store")
        withExtendedLifetime((first.outbox, hearing)) {}
        first.line.fail(URLError(.cancelled))
    }

    // MARK: - Nothing left behind

    /// Taken back, the post is a draft: its film is made again if it is ever
    /// posted, and what had arrived is not sent again.
    @Test func aPostTakenBackLeavesNoFilm() async throws {
        let library = Library(photos: 1, clips: [try await film()])
        let app = launch(library)
        await post(library, through: app)
        #expect(await settle(looks: 6_000) { app.line.waiting == 3 && preparedFilms.count == 1 })
        app.line.letIn { isVideo in !isVideo }
        #expect(await settle { kept() == 2 })

        app.outbox.cancel(try #require(app.outbox.posts.first?.id))
        app.line.fail(URLError(.cancelled))
        #expect(await settle { app.outbox.posts.isEmpty })

        #expect(app.drafts.media.drafts.count == 1 && preparedFilms.isEmpty)
        #expect(kept() == 2)
    }

    @Test func aFailedPostDeletedLeavesNothing() async throws {
        let library = Library(photos: 0, clips: [try await film()])
        let app = launch(library)
        await post(library, through: app)
        #expect(await settle(looks: 6_000) { app.line.waiting == 2 })
        app.line.fail(MediaUploadError.transport("no"))
        #expect(await settle { isFailed(app) })
        #expect(preparedFilms.count == 1)

        app.drafts.media.remove([try #require(app.outbox.posts.first?.id)]).commit()
        await app.drafts.media.waitForDisk()

        #expect(preparedFilms.isEmpty)
    }

    /// Nearly full, the phone keeps no film: it is made again, and goes out.
    @Test func aPhoneNearlyFullKeepsNoFilm() async throws {
        phone.isFull = true
        let library = Library(photos: 1, clips: [try await film()])
        let app = launch(library)
        await post(library, through: app)
        #expect(await settle(looks: 6_000) { app.line.waiting == 3 })
        #expect(preparedFilms.isEmpty)
        app.line.fail(MediaUploadError.transport("no"))
        #expect(await settle { isFailed(app) })

        app.line.open()
        app.outbox.retry(try #require(app.outbox.posts.first?.id))
        #expect(await settle(looks: 6_000) { app.outbox.posts.isEmpty })
        #expect(requests("CreatePost") == 1)
    }

    // MARK: - A recording

    /// Its words changed after it had arrived: the recording is not sent again.
    @Test func aVoicePostWhoseWordsChangeSendsItsRecordingOnce() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "take-\(UUID().uuidString).m4a")
        try Data([1, 2, 3]).write(to: file)
        let voice = TextPostVoice(fileURL: file, duration: 4, waveform: [1, 2])
        let app = launch(Library(photos: 0), refusals: 1)
        app.line.open()
        let page = OutboxTextPostPublisher(
            outbox: app.outbox, showcases: ComposerTextPostPublisher(composer: PostComposerStandIn())
        )

        await #expect(throws: ComposeError.self) {
            _ = try await page.publishTextPost("One", voice: voice, as: nil)
        }
        _ = try await page.publishTextPost("Two", voice: voice, as: nil)

        #expect(app.line.assets.count == 1)
    }

    /// Only a showcase goes through it: none here.
    private struct PostComposerStandIn: PostComposing {
        func publish(media: [ComposeMedia], caption: String, as author: AuthorSummary?) async throws -> FeedEntry {
            throw ComposeError.emptyPost
        }
    }

    // MARK: - What is remembered

    private func sent(_ id: String) -> SentFile {
        SentFile(
            assetID: id, url: URL(fileURLWithPath: "/" + id), mimeType: "image/jpeg", pixelWidth: 1, pixelHeight: 1,
            byteSize: 100
        )
    }

    /// Two files arrive together, and the disk is slow with the first: what is
    /// written last has both, or one would be sent again after a relaunch.
    @Test func aSlowWriteNeverErasesALaterArrival() async throws {
        let keys = PublishKeyring()
        let one = keys.uploadKey(for: "a", edits: .untouched), two = keys.uploadKey(for: "b", edits: .untouched)
        var written: [Data] = [], begun = 0
        let work = launch(Library(photos: 0)).drafts.media.begin()
        let files = OutboxFiles(keys: keys, work: work, surroundings: phone) { data in
            begun += 1
            if begun == 1 { try? await Task.sleep(for: .milliseconds(100)) }
            written.append(data)
        }

        let first = Task { await files.keep(sent("one"), for: one) }
        #expect(await settle { begun == 1 })
        await files.keep(sent("two"), for: two)
        await first.value

        let next = PublishKeyring()
        next.restore(try #require(written.last))
        #expect(written.count == 2)
        #expect(next.sentFile(for: one) != nil && next.sentFile(for: two) != nil)
    }

    /// With the upload's key, across a launch; not once the picture is another.
    @Test func whatArrivedGoesWithItsKey() throws {
        let keys = PublishKeyring()
        let photo = keys.uploadKey(for: "a", edits: .untouched), clip = keys.uploadKey(for: "b", edits: .untouched)
        keys.keep(sent("photo"), for: photo)
        keys.keep(sent("still"), for: clip + ".poster")
        keys.keep(sent("nobody's"), for: "nobody's")

        let next = PublishKeyring()
        next.restore(try #require(keys.data))
        #expect(next.sentFile(for: photo)?.assetID == "photo")
        #expect(next.sentFile(for: clip + ".poster")?.assetID == "still" && next.sentFile(for: clip) == nil)

        var dressed = MediaEdits()
        dressed.filter = .mono
        next.hold([.init(id: "a", edits: dressed), .init(id: "b")])
        #expect(next.sentFile(for: photo) == nil)
        #expect(next.sentFile(for: next.uploadKey(for: "a", edits: dressed)) == nil)
        #expect(next.sentFile(for: clip + ".poster") != nil)
        next.hold([.init(id: "a", edits: dressed)])
        #expect(next.sentFile(for: clip + ".poster") == nil, "a piece the post no longer has")
    }

    /// Changed in Photos, it is sent again under the same key: a post whose
    /// answer was lost stays the same post.
    @Test func aPictureChangedInPhotosKeepsItsKey() {
        let keys = PublishKeyring()
        keys.hold([.init(id: "a", version: "1")])
        let key = keys.uploadKey(for: "a", edits: .untouched)
        keys.keep(sent("photo"), for: key)
        keys.hold([.init(id: "a", version: "1")])
        keys.hold([.init(id: "a")])
        #expect(keys.sentFile(for: key) != nil)

        keys.hold([.init(id: "a", version: "2")])
        #expect(keys.sentFile(for: key) == nil)
        #expect(keys.uploadKey(for: "a", edits: .untouched) == key)
    }

    /// Left alone in its post, a clip carries the song in its file (#3113): the
    /// film made while it had company would go out without it.
    @Test func aClipLeftAloneWithItsSongIsMadeAgain() {
        let draft = PostDraft(placeChoosers: FakePlaceChoosers())
        let clip = MediaLibraryItem(id: "clip", kind: .video(duration: 1))
        var edits = MediaEdits()
        edits.soundtrack = VideoSoundtrack(fileURL: URL(fileURLWithPath: "/song.m4a"), title: "Song")
        draft.items = [clip, MediaLibraryItem(id: "photo", kind: .photo)]
        draft.adopt(["clip": edits], for: [clip])
        let keys = draft.keys
        keys.hold(draft.uploads)
        let key = keys.uploadKey(for: "clip", edits: edits)
        keys.keep(sent("clip"), for: key)
        keys.hold(draft.uploads)
        #expect(keys.sentFile(for: key) != nil)

        draft.items = [clip]
        keys.hold(draft.uploads)
        #expect(keys.sentFile(for: key) == nil)
        #expect(keys.uploadKey(for: "clip", edits: edits) == key)
    }

    /// By what has arrived, a file not made yet counting like the others.
    @Test func theShareIsWhatHasArrived() {
        let keys = PublishKeyring()
        keys.hold([.init(id: "a"), .init(id: "b")])
        #expect(keys.mediaShare == 0)
        let (one, two) = (keys.uploadKey(for: "a", edits: .untouched), keys.uploadKey(for: "b", edits: .untouched))
        keys.keepSizes([one: 100])
        keys.keep(sent("a"), for: one)
        #expect(keys.mediaShare == 0.5)
        keys.keepSizes([two: 300])
        #expect(keys.mediaShare == 0.25)
        keys.keep(sent("b"), for: two)
        #expect(keys.mediaShare == 1)
    }
}
