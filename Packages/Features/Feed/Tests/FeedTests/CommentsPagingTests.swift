import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
@testable import Feed
@testable import ThreadKit

// The comments stream, page by page (#589).

private struct PagingSessionStub: AuthSessionProviding {
    func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
    func stateUpdates() async -> AsyncStream<AuthState> {
        AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
    }
    func logout() async {}
}

private final class PagingFeedProvider: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPage(afterToken token: String) async throws -> FeedPage { FeedPage(entries: [], nextPageToken: nil, isCold: false) }
    func loadPost(_ id: PostID) async throws -> FeedEntry {
        FeedEntry(
            post: Post(id: id, authorID: ProfileID("prof-1"), caption: "hi", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
            author: AuthorSummary(id: ProfileID("prof-1"), handle: "ava", displayName: "Ava", avatarURL: nil),
            likeCount: 0
        )
    }
}

/// Serves `pages` by token (nil = the first page) and records every ask.
private actor PagedComments: CommentsProviding {
    private var pages: [String?: CommentPage]
    private var failuresLeft: [String: Int] = [:]
    /// How many first-page asks (token nil) still throw (#798).
    private var firstPageFailuresLeft = 0
    /// Why those first-page asks fail (#794); nil is a server fault.
    private var firstPageFailure: NetworkFailure?
    /// First-page asks are numbered from 1 as they arrive; these numbers throw.
    private var failingFirstPageAsks: Set<Int> = []
    private var firstPageAsks = 0
    /// First-page asks wait for `releaseOldestFirstPage` while set.
    private var firstPageGated = false
    private var firstPageWaiting: [CheckedContinuation<Void, Never>] = []
    private(set) var requests: [String?] = []
    /// Tokens whose pages wait for `release`, in the order they were asked.
    private var gated: Set<String> = []
    private var waiting: [(token: String, resume: CheckedContinuation<Void, Never>)] = []

    init(_ pages: [String?: CommentPage]) { self.pages = pages }

    func gate(_ token: String) { gated.insert(token) }
    func waitingCount(_ token: String) -> Int { waiting.count { $0.token == token } }
    /// Lets the OLDEST ask held for `token` answer.
    func releaseOldest(_ token: String) {
        guard let index = waiting.firstIndex(where: { $0.token == token }) else { return }
        waiting.remove(at: index).resume.resume()
    }

    func setPage(_ page: CommentPage, for token: String?) { pages[token] = page }
    func failOnce(_ token: String) { failuresLeft[token] = 1 }
    func failFirstPageOnce(_ failure: NetworkFailure? = nil) {
        firstPageFailuresLeft = 1
        firstPageFailure = failure
    }
    func failFirstPageAsk(_ number: Int) { failingFirstPageAsks.insert(number) }
    func gateFirstPage() { firstPageGated = true }
    var firstPageWaitingCount: Int { firstPageWaiting.count }
    func releaseOldestFirstPage() {
        guard !firstPageWaiting.isEmpty else { return }
        firstPageWaiting.removeFirst().resume()
    }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] {
        try await loadCommentsPage(for: postID, after: nil).entries
    }

    /// Popular's ranked pages are asked for every post now (#2287: no
    /// threshold): these cases are about Recent's paging, so a ranked ask is
    /// answered empty and never counted among `requests`.
    func loadCommentsPage(for postID: PostID, after pageToken: String?, order: CommentSortOrder) async throws -> CommentPage {
        guard order == .recent else { return CommentPage(entries: [], nextPageToken: nil) }
        return try await loadCommentsPage(for: postID, after: pageToken)
    }

    func loadCommentsPage(for postID: PostID, after pageToken: String?) async throws -> CommentPage {
        requests.append(pageToken)
        if pageToken == nil {
            firstPageAsks += 1
            let number = firstPageAsks
            if firstPageGated { await withCheckedContinuation { firstPageWaiting.append($0) } }
            if failingFirstPageAsks.contains(number) { throw CommentsError.transport(message: "offline") }
        }
        if let token = pageToken, gated.contains(token) {
            await withCheckedContinuation { waiting.append((token, $0)) }
        }
        if pageToken == nil, firstPageFailuresLeft > 0 {
            firstPageFailuresLeft -= 1
            throw CommentsError.transport(message: "offline", failure: firstPageFailure)
        }
        if let token = pageToken, let left = failuresLeft[token], left > 0 {
            failuresLeft[token] = left - 1
            throw CommentsError.transport(message: "offline")
        }
        return pages[pageToken] ?? CommentPage(entries: [], nextPageToken: nil)
    }

    /// Comments posted while set are accepted, as the server's newest.
    private var acceptsComments = false
    func acceptComments() { acceptsComments = true }

    func addComment(
        _ body: String, to postID: PostID, parentID: String?, commentID: String
    ) async throws -> CommentEntry {
        guard acceptsComments else { throw CommentsError.transport(message: "not used") }
        return CommentEntry(
            id: commentID, authorID: ProfileID("me"), authorName: "Me", authorHandle: "me",
            body: body, createdAt: Date(timeIntervalSince1970: 10_000), parentID: parentID
        )
    }
}

private func entry(_ id: String, at seconds: TimeInterval = 0, parent: String? = nil) -> CommentEntry {
    CommentEntry(
        id: id, authorID: ProfileID("prof-1"), authorName: "Ava", authorHandle: "ava",
        body: id, createdAt: Date(timeIntervalSince1970: seconds), parentID: parent
    )
}

@MainActor
struct CommentsPagingTests {
    /// Waits for STATE, in looks (6,000 × 10 ms), never wall-clock time: a
    /// starved runner spends none of the budget (#1115). Returns whether
    /// `condition` came to hold; every caller asserts it.
    private func settle(until condition: @MainActor () -> Bool) async -> Bool {
        await settle(untilAsync: condition)
    }

    /// ⚠️ `@MainActor`, WRITTEN OUT (#3208): a plain check passed on to an
    /// async parameter runs off the main actor, and read the test's array
    /// while the main actor grew it.
    private func settle(untilAsync condition: @MainActor () async -> Bool) async -> Bool {
        for _ in 0..<6_000 {
            await Task.yield()
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    /// Grace for "nothing more should happen".
    private func settle() async {
        await Task.yield()
        try? await Task.sleep(for: .milliseconds(100))
    }

    private final class Shown {
        var ids: [String] = []
        var loaded = false
    }

    /// `waitingForThePost`: also until the post itself and the first page
    /// have landed — `refresh()` is a no-op before.
    private func load(
        _ provider: PagedComments, waitingForThePost: Bool = false
    ) async -> (PostDetailViewModel, Shown) {
        let viewModel = PostDetailViewModel(
            postID: PostID("post-1"), repository: PagingFeedProvider(), commentsProvider: provider
        )
        let shown = Shown()
        viewModel.onCommentsChange = {
            guard case .loaded(let models) = $0 else { return }
            shown.ids = models.map(\.id)
            shown.loaded = true
        }
        var postLoads = 0
        viewModel.onPhaseChange = { if case .content = $0 { postLoads += 1 } }
        viewModel.viewDidLoad()
        #expect(await settle { shown.loaded })
        if waitingForThePost {
            #expect(await settle { postLoads >= 1 && !viewModel.isLoadingFirstPage })
        }
        return (viewModel, shown)
    }

    // MARK: - The view model

    /// ⚠️ A first page asked for BEFORE the viewer's comment cannot carry it
    /// (#993): the refresh a stream opened on its cached page starts at once,
    /// and when it lands after a post — late, on a loaded machine — its
    /// answer must not take the viewer's comment back off the screen.
    @Test func aFirstPageAskedBeforeAPostKeepsThePostedComment() async throws {
        let provider = PagedComments([nil: CommentPage(entries: [entry("a"), entry("b")], nextPageToken: nil)])
        await provider.acceptComments()
        let (viewModel, shown) = await load(provider, waitingForThePost: true)
        await provider.gateFirstPage()
        viewModel.refresh()
        #expect(await settle(untilAsync: { await provider.firstPageWaitingCount == 1 }))

        viewModel.submitComment("mine")
        try #require(await settle { shown.ids.count == 3 })
        let mine = shown.ids[0]
        #expect(!["a", "b"].contains(mine))
        #expect(shown.ids == [mine, "a", "b"])

        await provider.releaseOldestFirstPage() // asked before the post: no "mine"
        #expect(await settle { !viewModel.isLoadingFirstPage })
        await settle()
        #expect(shown.ids == [mine, "a", "b"])

        // A page asked for after it is the truth about it.
        viewModel.refresh()
        #expect(await settle(untilAsync: { await provider.firstPageWaitingCount == 1 }))
        await provider.releaseOldestFirstPage()
        #expect(await settle { shown.ids == ["a", "b"] })
        #expect(shown.ids == ["a", "b"])
    }

    /// The same with later pages on screen: the refreshed first page goes
    /// over the old one (`merging`), and still keeps the viewer's comment.
    @Test func aMergedFirstPageAskedBeforeAPostKeepsThePostedComment() async throws {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a", at: 20), entry("b", at: 10)], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("c", at: 5)], nextPageToken: nil),
        ])
        await provider.acceptComments()
        let (viewModel, shown) = await load(provider, waitingForThePost: true)
        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 3 })
        await provider.gateFirstPage()
        viewModel.refresh()
        #expect(await settle(untilAsync: { await provider.firstPageWaitingCount == 1 }))

        viewModel.submitComment("mine")
        try #require(await settle { shown.ids.count == 4 })
        let mine = shown.ids[0]
        await provider.releaseOldestFirstPage()
        #expect(await settle { !viewModel.isLoadingFirstPage })
        await settle()
        #expect(shown.ids == [mine, "a", "b", "c"])
    }

    @Test func nearingTheEndAppendsTheNextPageOnceAndStopsAtTheEnd() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a"), entry("b")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("c"), entry("d")], nextPageToken: nil),
        ])
        let (viewModel, shown) = await load(provider)
        #expect(shown.ids == ["a", "b"])

        viewModel.loadMoreComments()
        viewModel.loadMoreComments() // the same approach, reported twice
        #expect(await settle { shown.ids.count == 4 })
        #expect(shown.ids == ["a", "b", "c", "d"])

        viewModel.loadMoreComments() // the end: nothing left to ask
        await settle()
        #expect(await provider.requests == [nil, "p2"])
    }

    /// A page that lands wholly on screen asks for the next one WHILE it
    /// renders — its rows' `willDisplay`, inside the stream's apply. That ask
    /// must be taken, or the stream stops there: every row has displayed, and
    /// none will ask again.
    @Test func aPageAskingForTheNextWhileItRendersIsHeard() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("b")], nextPageToken: "p3"),
            "p3": CommentPage(entries: [entry("c")], nextPageToken: nil),
        ])
        let (viewModel, shown) = await load(provider)
        let render = viewModel.onCommentsChange
        viewModel.onCommentsChange = { state in
            render?(state)
            // The view's near-end rows, displayed by this very render.
            if case .loaded(let models) = state, models.count > 1 { viewModel.loadMoreComments() }
        }

        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 3 })

        #expect(shown.ids == ["a", "b", "c"])
        #expect(await provider.requests == [nil, "p2", "p3"])
    }

    /// A page from before a reset neither lands nor frees the slot of the
    /// fetch that started after it: the stale answer arrives FIRST, while the
    /// new fetch is still out, and a further near-end ask must still find the
    /// slot taken — one request, not two, and the page lands once.
    @Test func aPageFromBeforeAResetNeitherLandsNorFreesTheNewFetch() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("b")], nextPageToken: nil),
        ])
        await provider.gate("p2")
        let (viewModel, shown) = await load(provider)

        viewModel.loadMoreComments() // the stale fetch
        #expect(await settle(untilAsync: { await provider.waitingCount("p2") == 1 }))
        viewModel.resetPaging()
        viewModel.refresh() // the first page again, and its token
        #expect(await settle(untilAsync: { await provider.requests.count == 3 }))
        // The refreshed first page has landed.
        #expect(await settle { !viewModel.isLoadingFirstPage })
        viewModel.loadMoreComments() // the new fetch
        #expect(await settle(untilAsync: { await provider.waitingCount("p2") == 2 }))

        await provider.releaseOldest("p2") // the stale page answers first
        await settle()
        #expect(shown.ids == ["a"])
        viewModel.loadMoreComments() // the slot is still the new fetch's
        await settle()
        #expect(await provider.requests == [nil, "p2", nil, "p2"])

        await provider.releaseOldest("p2")
        #expect(await settle { shown.ids.count == 2 })
        #expect(shown.ids == ["a", "b"])
    }

    @Test func aPageFilteredToNothingMovesStraightOnToTheNext() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [], nextPageToken: "p3"),
            "p3": CommentPage(entries: [entry("b")], nextPageToken: nil),
        ])
        let (viewModel, shown) = await load(provider)

        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 2 })

        #expect(shown.ids == ["a", "b"])
        #expect(await provider.requests == [nil, "p2", "p3"])
    }

    @Test func aFailedPageKeepsTheStreamAndIsRetriedOnTheNextApproach() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("b")], nextPageToken: nil),
        ])
        await provider.failOnce("p2")
        let (viewModel, shown) = await load(provider)

        viewModel.loadMoreComments()
        #expect(await settle(untilAsync: { await provider.requests.count == 2 }))
        // "Nothing more happens": the failed page leaves the stream as it
        // was, so there is no landing to wait for.
        await settle()
        #expect(shown.ids == ["a"])

        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 2 })
        #expect(shown.ids == ["a", "b"])
    }

    /// #798: a first page that fails with nothing on screen is a FAILURE —
    /// never the empty stream that read as "No comments yet" — and Try Again
    /// asks for it again, through the skeleton, to the comments.
    @Test func aFailedFirstPageIsAFailureNotAnEmptyStreamAndTryAgainReloadsIt() async {
        let provider = PagedComments([nil: CommentPage(entries: [entry("a")], nextPageToken: nil)])
        await provider.failFirstPageOnce()
        let viewModel = PostDetailViewModel(
            postID: PostID("post-1"), repository: PagingFeedProvider(), commentsProvider: provider
        )
        var states: [PostDetailViewModel.CommentsState] = []
        viewModel.onCommentsChange = { states.append($0) }
        viewModel.viewDidLoad()
        #expect(await settle { states.last == .failed(message: PostDetailViewModel.commentsFailureMessage) })

        #expect(states == [.loading, .failed(message: "Couldn't load comments")])

        viewModel.retryComments()
        viewModel.retryComments() // a second tap while the first is out
        #expect(await settle { if case .loaded = states.last { true } else { false } })

        guard case .loaded(let models) = states.last else {
            Issue.record("the retry should land the comments, got \(states)")
            return
        }
        #expect(models.map(\.id) == ["a"])
        #expect(states.dropLast() == [.loading, .failed(message: "Couldn't load comments"), .loading])
        #expect(await provider.requests == [nil, nil])
    }

    /// A first page that failed offline says so (#794); a server fault keeps
    /// "Couldn't load comments" (above).
    @Test func anOfflineFirstPageSaysYoureOffline() async {
        let provider = PagedComments([nil: CommentPage(entries: [entry("a")], nextPageToken: nil)])
        await provider.failFirstPageOnce(.offline)
        let viewModel = PostDetailViewModel(
            postID: PostID("post-1"), repository: PagingFeedProvider(), commentsProvider: provider
        )
        var states: [PostDetailViewModel.CommentsState] = []
        viewModel.onCommentsChange = { states.append($0) }
        viewModel.viewDidLoad()
        #expect(await settle { if case .failed = states.last { true } else { false } })

        #expect(states == [.loading, .failed(message: FailureCopy.offline)])
    }

    /// The failed row's headline: "You're offline" when it is, the view
    /// model's words otherwise (#794).
    @Test func theFailedRowSaysYoureOfflineOnlyWhenItIs() {
        typealias Screen = PostDetailViewController
        #expect(Screen.commentsFailedPageCopy(FailureCopy.offline).title == "You\u{2019}re offline")
        #expect(Screen.commentsFailedPageCopy(FailureCopy.timeout).title == "That took too long")
        #expect(
            Screen.commentsFailedPageCopy(PostDetailViewModel.commentsFailureMessage).title == "Couldn't load comments"
        )
    }

    /// #798: comments already on screen are kept when a refresh's first page
    /// fails — no failed state, no empty stream.
    @Test func aFailedRefreshLeavesTheCommentsOnScreen() async {
        let provider = PagedComments([nil: CommentPage(entries: [entry("a")], nextPageToken: nil)])
        let viewModel = PostDetailViewModel(
            postID: PostID("post-1"), repository: PagingFeedProvider(), commentsProvider: provider
        )
        var states: [PostDetailViewModel.CommentsState] = []
        var shownIDs: [String] = []
        viewModel.onCommentsChange = { state in
            states.append(state)
            if case .loaded(let models) = state { shownIDs = models.map(\.id) }
        }
        // `refresh()` is a no-op while the POST's load is out, so each step
        // waits for that load to land (it lands as a phase change).
        var postLoads = 0
        viewModel.onPhaseChange = { if case .content = $0 { postLoads += 1 } }
        viewModel.viewDidLoad()
        #expect(await settle { shownIDs == ["a"] && postLoads == 1 })

        await provider.failFirstPageOnce()
        viewModel.refresh() // fails
        #expect(await settle { postLoads == 2 })
        #expect(await settle(untilAsync: { await provider.requests.count == 2 }))
        // A later refresh that succeeds: whatever the failed one was going to
        // say has been said by the time this one's page is on screen.
        await provider.setPage(CommentPage(entries: [entry("b"), entry("a")], nextPageToken: nil), for: nil)
        viewModel.refresh()
        #expect(await settle { shownIDs == ["b", "a"] })

        #expect(!states.contains { if case .failed = $0 { true } else { false } })
        #expect(!states.contains(.loaded([])))
        #expect(shownIDs == ["b", "a"])
    }

    /// #798: two first-page loads out at once (a pull while the first is
    /// out). The first answers — an empty, valid stream — and the pull's
    /// failure lands after it: the failure must not cover that answer, and the
    /// first load ending must not clear the flag the pull's load still holds.
    @Test func anOverlappingPullsFailureNeverCoversAnAnswerThatLanded() async {
        let provider = PagedComments([nil: CommentPage(entries: [], nextPageToken: nil)])
        await provider.gateFirstPage()
        await provider.failFirstPageAsk(2)
        let viewModel = PostDetailViewModel(
            postID: PostID("post-1"), repository: PagingFeedProvider(), commentsProvider: provider
        )
        var states: [PostDetailViewModel.CommentsState] = []
        viewModel.onCommentsChange = { states.append($0) }
        var postLoads = 0
        viewModel.onPhaseChange = { if case .content = $0 { postLoads += 1 } }
        viewModel.viewDidLoad()
        #expect(await settle(untilAsync: { await provider.firstPageWaitingCount == 1 }))
        #expect(await settle { postLoads == 1 }) // `refresh()` waits for the post's load

        viewModel.refresh()
        #expect(await settle(untilAsync: { await provider.firstPageWaitingCount == 2 }))
        await provider.releaseOldestFirstPage() // the first load: empty, valid
        #expect(await settle { states.contains(.loaded([])) })
        #expect(viewModel.isLoadingFirstPage, "the pull's load is still out")

        await provider.releaseOldestFirstPage() // the pull's: fails
        #expect(await settle { !viewModel.isLoadingFirstPage })

        #expect(!states.contains { if case .failed = $0 { true } else { false } })
        #expect(states.last == .loaded([]))
    }

    /// A comment on both sides of a page boundary is shown once.
    @Test func aCommentRepeatedAcrossPagesIsShownOnce() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a"), entry("b")], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("b"), entry("c")], nextPageToken: nil),
        ])
        let (viewModel, shown) = await load(provider)

        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 3 })

        #expect(shown.ids == ["a", "b", "c"])
    }

    /// Pull-to-refresh with a second page on screen: the first page is
    /// refreshed, the second stays.
    @Test func aRefreshKeepsThePagesBelowTheFirst() async {
        let provider = PagedComments([
            nil: CommentPage(entries: [entry("a", at: 100), entry("b", at: 90)], nextPageToken: "p2"),
            "p2": CommentPage(entries: [entry("c", at: 80), entry("d", at: 70)], nextPageToken: nil),
        ])
        let (viewModel, shown) = await load(provider)
        viewModel.loadMoreComments()
        #expect(await settle { shown.ids.count == 4 })

        await provider.setPage(
            CommentPage(entries: [entry("new", at: 110), entry("a", at: 100)], nextPageToken: "p2"), for: nil
        )
        viewModel.refresh()
        #expect(await settle { shown.ids.first == "new" })

        #expect(shown.ids == ["new", "a", "b", "c", "d"])
    }

    // MARK: - Pure rules

    /// The fresh first page replaces every thread at least as new as its
    /// oldest — a deleted one goes — and older threads stay, replies and all.
    @Test func mergingAFreshFirstPageOverLaterPages() {
        let shown = [
            entry("x", at: 105), // deleted since
            entry("a", at: 100),
            entry("b", at: 90), entry("b-r", at: 95, parent: "b"),
            entry("c", at: 80),
        ]
        let fresh = [entry("new", at: 110), entry("a", at: 100)]

        let merged = PostDetailViewModel.merging(firstPage: fresh, over: shown)

        #expect(merged.map(\.id) == ["new", "a", "b", "b-r", "c"])
    }

    // MARK: - The repository, against the mock

    /// The first request sends a page size, the next ones the token the
    /// previous page returned, until the server has no more: post-0011's
    /// long conversation, crossing three page boundaries.
    @Test func theRepositoryFollowsTheTokenThroughTheMocksLongConversation() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockCommentService(dataset: dataset).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = CommentsRepository(
            commentClient: Comment_V1_CommentServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: PagingSessionStub(),
            pageSize: 30
        )
        let post = PostID("post-0011")

        var pages: [CommentPage] = [try await repository.loadCommentsPage(for: post, after: nil)]
        while let token = pages.last?.nextPageToken, pages.count < 10 {
            pages.append(try await repository.loadCommentsPage(for: post, after: token))
        }

        #expect(pages.map(\.entries.count) == [30, 30, 30, 30])
        #expect(pages.last?.nextPageToken == nil)
        let ids = pages.flatMap(\.entries).map(\.id)
        #expect(Set(ids).count == MockCommentService.longConversationCount)
        #expect(ids.first == "post-0011-long-0")
        // Only the first page is the cache the panel mounts from.
        #expect(repository.cachedTopComments(for: post)?.count == 30)
    }

    /// A text page's opening asks for one screenful (#2844, `TextPageOpening`)
    /// in the request's own `limit`, in either order; that page is never the
    /// warmed first page another surface opens on.
    @Test func aPageOfItsOwnSizeIsAskedInTheLimitAndNeverKept() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockCommentService(dataset: dataset).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = CommentsRepository(
            commentClient: Comment_V1_CommentServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: PagingSessionStub(),
            pageSize: 30
        )
        let post = PostID("post-0011")
        let opening = try await repository.loadCommentsPage(for: post, after: nil, order: .recent, limit: 15)
        #expect(opening.entries.count == 15)
        #expect(opening.nextPageToken != nil)
        #expect(repository.cachedTopComments(for: post) == nil, "a page of its own size became the warmed first page")
        let ranked = try await repository.loadCommentsPage(for: post, after: nil, order: .popular, limit: 12)
        #expect(ranked.entries.count == 12)
        let shared: Int = try await repository.loadCommentsPage(for: post, after: nil).entries.count
        #expect(shared == 30, "the source's own page size moved")
    }

    /// The cached first pages were filtered for their reader (blocks, hidden
    /// words, held comments): a viewer change drops them, so the next
    /// viewer's panel loads its own (#892).
    @Test func aViewerChangeDropsTheCachedFirstPages() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockCommentService(dataset: dataset).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = CommentsRepository(
            commentClient: Comment_V1_CommentServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: PagingSessionStub(),
            pageSize: 30
        )
        let fetched = PostID("post-0011")
        let seeded = PostID("post-0001")
        await repository.prefetchTopComments(for: fetched)
        repository.seedTopComments(try await repository.loadComments(for: fetched), for: seeded)
        #expect(repository.cachedTopComments(for: fetched) != nil)
        #expect(repository.cachedTopComments(for: seeded) != nil)

        await repository.viewerDidChange(.member(AccountID("acct-2"), activeProfile: ProfileID("prof-2")))

        #expect(repository.cachedTopComments(for: fetched) == nil, "the previous viewer's page survived")
        #expect(repository.cachedTopComments(for: seeded) == nil)
        // And the next prefetch reads again rather than finding it cached.
        await repository.prefetchTopComments(for: fetched)
        #expect(repository.cachedTopComments(for: fetched)?.count == 30)
    }
}
