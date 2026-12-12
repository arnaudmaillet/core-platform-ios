import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CoreStorage
import Foundation
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

// A text page's opening warmed ahead (#2855): the Popular screenful it opens
// on (#2844) held where its panel reads it synchronously, keyed by post,
// order and size, and never the first page other surfaces share.

private func opening(_ post: String, limit: Int, order: CommentSortOrder = .popular) -> CommentOpeningKey {
    CommentOpeningKey(postID: PostID(post), order: order, limit: limit)
}

private func entry(_ id: String) -> CommentEntry {
    CommentEntry(
        id: id, authorID: ProfileID("a"), authorName: "Ava", authorHandle: "ava",
        body: "Comment \(id)", createdAt: Date(timeIntervalSince1970: 1_000)
    )
}

private func ids(_ list: [CommentEntry]) -> [String] { list.map(\.id) }

private func topLevel(_ list: [CommentEntry]) -> Int { list.filter { $0.parentID == nil }.count }

private func page(_ ids: [String], next: String? = nil) -> CommentPage {
    CommentPage(entries: ids.map(entry), nextPageToken: next)
}

/// A clock the cache reads, moved by the test.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current = Date(timeIntervalSince1970: 10_000)
    var now: Date { lock.withLock { current } }
    func advance(_ seconds: TimeInterval) { lock.withLock { current += seconds } }
}

struct CommentOpeningCacheTests {
    /// A page stands for its post, its order and its size only: another
    /// screen's screenful, or Recent's, is another page.
    @Test func aPageIsKeyedByPostOrderAndLimit() {
        let cache = CommentOpeningCache()
        cache.set(page(["c1", "c2"]), for: opening("p", limit: 15))
        let held: [String] = ids(cache.value(for: opening("p", limit: 15))?.entries ?? [])
        let expected: [String] = ["c1", "c2"]
        #expect(held == expected)
        #expect(cache.value(for: opening("p", limit: 16)) == nil)
        #expect(cache.value(for: opening("p", limit: 15, order: .recent)) == nil)
        #expect(cache.value(for: opening("q", limit: 15)) == nil)
    }

    /// Past its freshness a page is a miss, and is let go: the opening asks
    /// again rather than refreshing a ranking under the reader.
    @Test func aStalePageIsAMiss() {
        let clock = TestClock()
        let cache = CommentOpeningCache(freshFor: 60, now: { clock.now })
        cache.set(page(["c1"]), for: opening("p", limit: 15))
        clock.advance(59)
        #expect(cache.value(for: opening("p", limit: 15)) != nil)
        clock.advance(2)
        #expect(cache.value(for: opening("p", limit: 15)) == nil)
        #expect(cache.debugKeys.isEmpty)
    }

    /// Bounded: past its capacity the least recently used page goes first —
    /// a read counts as a use.
    @Test func theLeastRecentlyUsedPageIsEvictedFirst() {
        let cache = CommentOpeningCache(capacity: 2)
        cache.set(page(["a"]), for: opening("a", limit: 15))
        cache.set(page(["b"]), for: opening("b", limit: 15))
        _ = cache.value(for: opening("a", limit: 15))
        cache.set(page(["c"]), for: opening("c", limit: 15))
        #expect(cache.value(for: opening("b", limit: 15)) == nil)
        #expect(cache.value(for: opening("a", limit: 15)) != nil)
        #expect(cache.value(for: opening("c", limit: 15)) != nil)
        #expect(cache.debugKeys.count == 2)
    }

    /// A post's openings go together (a comment sent there), the others stay.
    @Test func aPostsOpeningsAreDroppedTogether() {
        let cache = CommentOpeningCache()
        cache.set(page(["a"]), for: opening("p", limit: 15))
        cache.set(page(["b"]), for: opening("p", limit: 23))
        cache.set(page(["c"]), for: opening("q", limit: 15))
        cache.removeAll(for: PostID("p"))
        #expect(cache.value(for: opening("p", limit: 15)) == nil)
        #expect(cache.value(for: opening("p", limit: 23)) == nil)
        #expect(cache.value(for: opening("q", limit: 15)) != nil)
    }
}

private struct OpeningSession: AuthSessionProviding {
    func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
    func stateUpdates() async -> AsyncStream<AuthState> {
        AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
    }
    func logout() async {}
}

/// The repository's side: one request per opening, held apart from the
/// shared first page.
struct CommentOpeningRepositoryTests {
    private let dataset = MockSocialDataset()
    private let bff = MockBFF()
    /// The densely seeded post: threads with replies, so a screenful fans out.
    private let post = PostID("post-0006")

    init() {
        MockSocialServices(dataset: dataset).register(on: bff)
        MockCommentService(dataset: dataset).register(on: bff)
    }

    private func makeRepository() -> CommentsRepository {
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        return CommentsRepository(
            commentClient: Comment_V1_CommentServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: OpeningSession()
        )
    }

    private func calls(to rpc: String) -> Int {
        bff.recordedRequests.filter { $0.path == "/comment.v1.CommentService/\(rpc)" }.count
    }

    /// Warmed, the opening is there synchronously, at its size — and warmed
    /// again, nothing is asked.
    @Test func aWarmedOpeningIsHeldAndNeverAskedTwice() async throws {
        let repository = makeRepository()
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 4) == nil)
        await repository.prefetchOpening(for: post, order: .popular, limit: 4)
        let held = try #require(repository.cachedOpening(for: post, order: .popular, limit: 4))
        #expect(topLevel(held.entries) == 4)
        #expect(calls(to: "ListTopLevel") == 1)
        let repliesAsked = calls(to: "ListReplies")
        await repository.prefetchOpening(for: post, order: .popular, limit: 4)
        #expect(calls(to: "ListTopLevel") == 1, "a held opening was asked again")
        #expect(calls(to: "ListReplies") == repliesAsked)
        // Another size is another page.
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 5) == nil)
    }

    /// ⚠️ NEVER THE SHARED FIRST PAGE: the band, the zone and the sheet read
    /// Recent's page of the source's size, and the warm of the first
    /// comments still asks for it.
    @Test func anOpeningIsNotTheSharedFirstPage() async throws {
        let repository = makeRepository()
        await repository.prefetchOpening(for: post, order: .popular, limit: 4)
        #expect(repository.cachedTopComments(for: post) == nil)
        #expect(!repository.holdsComments(for: post))
        _ = try await repository.loadCommentsPage(for: post, after: nil)
        #expect(calls(to: "ListTopLevel") == 2)
        let shared = try #require(repository.cachedTopComments(for: post))
        #expect(topLevel(shared) > 4)
        // And Recent's page held does not stand for the opening either.
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 4)?.entries.count != shared.count)
    }

    /// A warm and a mount asking for the same opening at once share one
    /// request.
    @Test func aMountJoinsTheWarmOnItsWay() async throws {
        bff.simulatedConditions = SimulatedConditions(latency: 0.05...0.05)
        let repository = makeRepository()
        let post = self.post
        async let warm: Void = repository.prefetchOpening(for: post, order: .popular, limit: 4)
        async let mount = repository.loadCommentsPage(for: post, after: nil, order: .popular, limit: 4)
        let (_, mounted) = try await (warm, mount)
        #expect(topLevel(mounted.entries) == 4)
        #expect(calls(to: "ListTopLevel") == 1, "the mount asked beside the warm")
    }

    /// The mount's own sized page is held too: a post opened again opens at once.
    @Test func aMountedOpeningIsHeldForTheNextOpening() async throws {
        let repository = makeRepository()
        _ = try await repository.loadCommentsPage(for: post, after: nil, order: .popular, limit: 4)
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 4) != nil)
        // A later page of the same order is not an opening.
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 50) == nil)
    }

    /// The server filters each page for its reader: a viewer change empties
    /// the openings, and a comment sent drops its post's, so the next one
    /// counts it.
    @Test func aViewerChangeAndASentCommentDropTheOpenings() async throws {
        let repository = makeRepository()
        await repository.prefetchOpening(for: post, order: .popular, limit: 4)
        await repository.viewerDidChange(.member(AccountID("acct-2"), activeProfile: ProfileID("prof-2")))
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 4) == nil)

        let other = PostID("post-0001")
        await repository.prefetchOpening(for: post, order: .popular, limit: 4)
        await repository.prefetchOpening(for: other, order: .popular, limit: 4)
        _ = try await repository.addComment("Mine", to: post, parentID: nil)
        #expect(repository.cachedOpening(for: post, order: .popular, limit: 4) == nil)
        #expect(repository.cachedOpening(for: other, order: .popular, limit: 4) != nil)
    }
}

/// Counts the Popular first pages asked, and holds openings by key.
private final class OpeningComments: CommentsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private let held: [CommentOpeningKey: CommentPage]
    private var limits: [Int?] = []
    private var later = 0
    private let recent: [CommentEntry]

    init(held: [CommentOpeningKey: CommentPage] = [:], recent: [CommentEntry] = []) {
        self.held = held
        self.recent = recent
    }

    /// The limits of the first pages asked.
    var askedLimits: [Int?] { lock.withLock { limits } }
    /// The pages past the first asked.
    var laterPagesAsked: Int { lock.withLock { later } }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] { recent }

    func loadCommentsPage(
        for postID: PostID, after pageToken: String?, order: CommentSortOrder, limit: Int?
    ) async throws -> CommentPage {
        guard pageToken == nil else {
            lock.withLock { later += 1 }
            return page([])
        }
        lock.withLock { limits.append(limit) }
        return page(["n1", "n2"])
    }

    func cachedOpening(for postID: PostID, order: CommentSortOrder, limit: Int) -> CommentPage? {
        held[CommentOpeningKey(postID: postID, order: order, limit: limit)]
    }

    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        entry(commentID)
    }
}

@MainActor
private func settle(until condition: () -> Bool) async -> Bool {
    for _ in 0..<2_000 {
        if condition() { return true }
        await Task.yield()
    }
    return condition()
}

/// The panel's side: the Popular stream opens on what is held, in the turn
/// it mounts, and asks otherwise.
@MainActor
struct RankedOpeningTests {
    private let post = PostID("p")

    /// A held screenful is shown in the mount's own turn, and nothing is asked.
    @Test func aHeldOpeningIsShownAtMountWithNothingAsked() async {
        let provider = OpeningComments(held: [opening("p", limit: 15): page(["h1", "h2"], next: "t")])
        let stream = RankedCommentsStream()
        stream.firstPageLimit = { 15 }
        var changes = 0
        stream.onChange = { changes += 1 }
        stream.loadFirst(postID: post, from: provider)
        #expect(stream.hasAnswered, "the held opening was not shown in the mount's turn")
        let shown: [String] = ids(stream.shown)
        let expectedShown: [String] = ["h1", "h2"]
        #expect(shown == expectedShown)
        #expect(stream.hasMore)
        #expect(changes == 1)
        await Task.yield()
        #expect(provider.askedLimits.isEmpty, "a held opening was asked again at mount")
    }

    /// A miss asks as before, at the screenful's size.
    @Test func aMissAsksForTheScreenful() async {
        let provider = OpeningComments()
        let stream = RankedCommentsStream()
        stream.firstPageLimit = { 15 }
        stream.loadFirst(postID: post, from: provider)
        #expect(!stream.hasAnswered)
        #expect(await settle { stream.hasAnswered })
        let shown: [String] = ids(stream.shown)
        let expectedShown: [String] = ["n1", "n2"]
        #expect(shown == expectedShown)
        let asked: [Int?] = provider.askedLimits
        let expectedAsked: [Int?] = [15]
        #expect(asked == expectedAsked)
    }

    /// Another size held — another screen's — is no hit.
    @Test func anOpeningOfAnotherSizeIsNoHit() async {
        let provider = OpeningComments(held: [opening("p", limit: 23): page(["h1"])])
        let stream = RankedCommentsStream()
        stream.firstPageLimit = { 15 }
        stream.loadFirst(postID: post, from: provider)
        #expect(await settle { stream.hasAnswered })
        let asked: [Int?] = provider.askedLimits
        let expectedAsked: [Int?] = [15]
        #expect(asked == expectedAsked)
    }

    /// A Popular with no opening size (the comments sheet, a media page)
    /// never reads an opening: it asks for the source's page.
    @Test func aStreamWithNoOpeningSizeNeverReadsOne() async {
        let provider = OpeningComments(held: [opening("p", limit: 15): page(["h1"])])
        let stream = RankedCommentsStream()
        stream.loadFirst(postID: post, from: provider)
        #expect(await settle { stream.hasAnswered })
        let shown: [String] = ids(stream.shown)
        let expectedShown: [String] = ["n1", "n2"]
        #expect(shown == expectedShown)
        let asked: [Int?] = provider.askedLimits
        let expectedAsked: [Int?] = [nil]
        #expect(asked == expectedAsked)
    }
}

/// The text page's panel built ahead, before it joins its feed (#2855): its
/// held opening is laid out at once, and asks for no next page — a text
/// page's loads are its toolbar's (#2844).
@MainActor
struct WarmedPanelTests {
    @Test func aPanelBuiltOnAHeldOpeningAsksNoNextPage() async throws {
        let ranked = (0..<12).map { entry("h\($0)") }
        let provider = OpeningComments(
            held: [opening("p", limit: 5): CommentPage(entries: ranked, nextPageToken: "more")],
            recent: (0..<12).map { entry("r\($0)") }
        )
        let viewModel = PostDetailViewModel(postID: PostID("p"), repository: NoOpeningFeed(), commentsProvider: provider)
        viewModel.popular.firstPageLimit = { 5 }
        let panel = PostDetailViewController(
            viewModel: viewModel, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), threadChrome: true
        )
        // As the feed builds a neighbour: laid out at the page's size, in no feed yet.
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = panel
        window.isHidden = false
        defer { window.isHidden = true }
        panel.view.layoutIfNeeded()
        #expect(await settle { viewModel.popular.hasAnswered })
        for _ in 0..<20 {
            panel.view.layoutIfNeeded()
            await Task.yield()
        }
        let firstPages: [Int?] = provider.askedLimits.filter { $0 != nil }
        #expect(firstPages.isEmpty, "the held opening was asked again")
        #expect(provider.laterPagesAsked == 0, "the opening laid out off its feed asked for the next page")
    }
}

/// The warm of openings itself: text posts asked once, at the screen's size.
@MainActor
struct TextOpeningWarmTests {
    /// Warmed twice, a post is asked once; held, it is not asked.
    @Test func thePostIsAskedOnceAtTheScreensSize() async {
        let held = OpeningComments(held: [opening("held", limit: 15): page(["h"])])
        let recorder = OpeningRecorder(provider: held)
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { 15 })
        warm.warmNow([PostID("a"), PostID("held")])
        warm.warmNow([PostID("a")])
        #expect(await settle { recorder.asked.count == 1 && warm.debugInFlight.isEmpty })
        let expected = [OpeningRecorder.Ask(post: PostID("a"), limit: 15)]
        #expect(recorder.asked == expected)
    }

    /// No window to size the screenful for: nothing is warmed.
    @Test func withNoScreenNothingIsWarmed() async {
        let recorder = OpeningRecorder(provider: OpeningComments())
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { nil })
        warm.warmNow([PostID("a")])
        await Task.yield()
        #expect(warm.debugInFlight.isEmpty)
        #expect(recorder.asked.isEmpty)
    }
}

/// Records the openings a warm asks for, and holds them once asked.
private final class OpeningRecorder: CommentsProviding, @unchecked Sendable {
    struct Ask: Equatable {
        let post: PostID
        let limit: Int
    }

    private let lock = NSLock()
    private var asks: [Ask] = []
    private let provider: OpeningComments

    init(provider: OpeningComments) {
        self.provider = provider
    }

    var asked: [Ask] { lock.withLock { asks } }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] { [] }

    func cachedOpening(for postID: PostID, order: CommentSortOrder, limit: Int) -> CommentPage? {
        let warmed = lock.withLock { asks.contains(Ask(post: postID, limit: limit)) }
        return warmed ? page(["w"]) : provider.cachedOpening(for: postID, order: order, limit: limit)
    }

    func prefetchOpening(for postID: PostID, order: CommentSortOrder, limit: Int) async {
        lock.withLock { asks.append(Ask(post: postID, limit: limit)) }
    }

    func addComment(_ body: String, to postID: PostID, parentID: String?, commentID: String) async throws -> CommentEntry {
        entry(commentID)
    }
}

/// The feed's window: at each settle the text pages of −1…+2 warm their
/// openings, the media pages do not.
@MainActor
struct SnapOpeningWindowTests {
    private func model(_ id: String, media: URL?) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "", avatarURL: nil,
            caption: "caption", mediaURL: media, mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 0
        )
    }

    private func media(_ id: String) -> FeedItemDisplayModel {
        model(id, media: URL(string: "https://example.test/\(id).jpg"))
    }

    private func text(_ id: String) -> FeedItemDisplayModel {
        model(id, media: nil)
    }

    private func feed(
        _ models: [FeedItemDisplayModel], warm: PostOpenWarm, clock: SettleClock? = nil
    ) -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: NoOpeningFeed(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.textOpeningWarm = warm
        if let clock { controller.warmPlanner.clock = { clock.now } }
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection(models)
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        return controller
    }

    private func page(_ feed: SnapFeedViewController, to index: Int) {
        guard let collection = feed.view.subviews.compactMap({ $0 as? UICollectionView }).first else { return }
        collection.setContentOffset(CGPoint(x: 0, y: collection.bounds.height * CGFloat(index)), animated: false)
        feed.scrollViewDidEndDecelerating(collection)
    }

    /// Settled on page 2 of six: +1, −1 and +2 — the text ones only, nearest
    /// first — and nothing past the window.
    @Test func theSettleWarmsTheTextOpeningsOfTheDataWindow() async {
        let recorder = OpeningRecorder(provider: OpeningComments())
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { 15 })
        // At a reader's pace: the settle comes seconds after the feed opened.
        let clock = SettleClock()
        let models = [text("t0"), text("t1"), media("m2"), media("m3"), text("t4"), text("t5")]
        let feed = feed(models, warm: warm, clock: clock)

        clock.now = 5
        page(feed, to: 2)

        let warmed: [PostID] = feed.warmPlanner.debugLastWarmedOpenings
        let window: [PostID] = [PostID("t1"), PostID("t4")]
        #expect(warmed == window)
        #expect(await settle { recorder.asked.count == 2 })
        let askedPosts: Set<PostID> = Set(recorder.asked.map(\.post))
        let expectedPosts: Set<PostID> = [PostID("t4"), PostID("t1")]
        #expect(askedPosts == expectedPosts)
        #expect(recorder.asked.allSatisfy { $0.limit == 15 })
    }

    /// Settled again on a page whose window holds the same text posts: the
    /// warm asks nothing twice.
    @Test func aPostWarmedByTwoSettlesIsAskedOnce() async {
        let recorder = OpeningRecorder(provider: OpeningComments())
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { 15 })
        let clock = SettleClock()
        let feed = feed([media("m0"), media("m1"), text("t2"), media("m3")], warm: warm, clock: clock)

        for (step, index) in [1, 0, 1].enumerated() {
            clock.now = TimeInterval(step + 1) * 5
            page(feed, to: index)
        }

        #expect(await settle { warm.debugInFlight.isEmpty && !recorder.asked.isEmpty })
        let expected = [OpeningRecorder.Ask(post: PostID("t2"), limit: 15)]
        #expect(recorder.asked == expected)
    }

    /// ⚠️ A FAST SWIPE WARMS ±1 ONLY (the owner 2026-12-11): +2 waits until
    /// the swipe pauses, then is warmed without another settle.
    @Test func aFastSwipeWarmsPlusTwoOnlyOnceItPauses() async {
        let recorder = OpeningRecorder(provider: OpeningComments())
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { 15 })
        let clock = SettleClock()
        let feed = feed((0..<7).map { text("t\($0)") }, warm: warm, clock: clock)

        page(feed, to: 1)
        clock.now = 0.3
        page(feed, to: 2)
        let fast: [PostID] = feed.warmPlanner.debugLastWarmedOpenings
        let plusOne: [PostID] = [PostID("t3"), PostID("t1")]
        #expect(fast == plusOne, "a fast settle warmed past +1")
        // The swipe paused: +2 comes on its own.
        let plusTwo = OpeningRecorder.Ask(post: PostID("t4"), limit: 15)
        #expect(await settleSlowly { recorder.asked.contains(plusTwo) }, "+2 was never warmed after the pause")
    }

    /// The same settles at a reader's pace warm +2 at once.
    @Test func aSettleAtAReadersPaceWarmsPlusTwoAtOnce() {
        let recorder = OpeningRecorder(provider: OpeningComments())
        let warm = PostOpenWarm.textOpenings(of: recorder, limit: { 15 })
        let clock = SettleClock()
        let feed = feed((0..<7).map { text("t\($0)") }, warm: warm, clock: clock)

        page(feed, to: 1)
        clock.now = 5
        page(feed, to: 2)
        let slow: [PostID] = feed.warmPlanner.debugLastWarmedOpenings
        let window: [PostID] = [PostID("t3"), PostID("t1"), PostID("t4")]
        #expect(slow == window)
    }
}

/// The settles' time, moved by the test.
@MainActor
private final class SettleClock {
    var now: TimeInterval = 0
}

/// Waits for work that comes after a real pause (`fastSettleInterval`), by a
/// budget of looks.
@MainActor
private func settleSlowly(until condition: () -> Bool) async -> Bool {
    for _ in 0..<500 where !condition() {
        try? await Task.sleep(for: .milliseconds(10))
    }
    return condition()
}

/// A fast swipe's text openings stop at +1 (#2855, the owner 2026-12-11).
struct SnapFastSwipeWindowTests {
    @Test func aSettleFasterThanTheThresholdReachesOnePageAhead() {
        #expect(SnapWarmWindow.openingsAhead(sincePreviousSettle: nil) == 2)
        #expect(SnapWarmWindow.openingsAhead(sincePreviousSettle: 0.3) == 1)
        #expect(SnapWarmWindow.openingsAhead(sincePreviousSettle: SnapWarmWindow.fastSettleInterval) == 2)
        #expect(SnapWarmWindow.openingsAhead(sincePreviousSettle: 1.5) == 2)
    }

    /// Settles every 0.3 s, then one after a pause: ±1 while fast, and the
    /// next settle after the pause reaches +2 again. The page behind stays.
    @Test func theNextSettleAfterAPauseReachesPlusTwoAgain() {
        let times: [TimeInterval] = [0, 0.3, 0.6, 2.4]
        var previous: TimeInterval?
        var windows: [[Int]] = []
        for (step, time) in times.enumerated() {
            let interval = previous.map { time - $0 }
            windows.append(SnapWarmWindow.openings(around: step + 2, count: 10, sincePreviousSettle: interval))
            previous = time
        }
        let expected: [[Int]] = [[3, 1, 4], [4, 2], [5, 3], [6, 4, 7]]
        #expect(windows == expected)
    }
}

/// Vends nothing: the window is the subject, not what the feed loads.
private final class NoOpeningFeed: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage {
        FeedPage(entries: [], nextPageToken: nil, isCold: false)
    }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("p"), caption: "", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("p"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}
