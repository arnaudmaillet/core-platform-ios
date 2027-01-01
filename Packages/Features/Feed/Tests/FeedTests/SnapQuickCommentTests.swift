import CoreContracts
import CoreModels
import CoreNetworking
import EntityStore
import Foundation
import PostSurfaces
import Testing
import TestSupport
import ThreadKit
@testable import Feed

// The quick comment over a media post (#2760): the page's own comment joins
// its comments and plays next (#2759); the footer's field raises the one
// shared composer, never a sheet.

private final class NoFeed: FeedProviding, @unchecked Sendable {
    func cachedFirstPage() async -> [FeedEntry]? { nil }
    func loadFirstPage() async throws -> FeedPage { throw FeedError.transport(message: "unused") }
    func loadPage(afterToken token: String) async throws -> FeedPage { throw FeedError.transport(message: "unused") }
    func loadPost(_ id: PostID) async throws -> FeedEntry { throw FeedError.transport(message: "unused") }
}

private final class TwoComments: CommentsProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var refuses = false
    private var holds = false
    func refuse() { lock.withLock { refuses = true } }
    /// The author reviews comments before they show (#416).
    func hold() { lock.withLock { holds = true } }

    private static func entry(_ id: String, _ body: String, held: Bool = false) -> CommentEntry {
        CommentEntry(id: id, authorID: ProfileID("a-\(id)"), authorName: "A", authorHandle: "a",
                     body: body, createdAt: Date(timeIntervalSince1970: 1000), isHeld: held)
    }

    func loadComments(for postID: PostID) async throws -> [CommentEntry] {
        try await loadCommentsPage(for: postID, after: nil).entries
    }

    func loadCommentsPage(for postID: PostID, after pageToken: String?) async throws -> CommentPage {
        CommentPage(entries: [Self.entry("c1", "Where is this?"), Self.entry("c2", "The light in this one")],
                    nextPageToken: nil)
    }

    func addComment(
        _ body: String, to postID: PostID, parentID: String?, commentID: String
    ) async throws -> CommentEntry {
        if lock.withLock({ refuses }) { throw CommentsError.transport(message: "refused") }
        return Self.entry(commentID, body, held: lock.withLock { holds })
    }
}

private final class Counters: PostCounterReading, @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var reads: Int { lock.withLock { count } }

    func counters(forPostIDs ids: [String]) async -> [String: PostCounters] {
        lock.withLock { count += 1 }
        return Dictionary(uniqueKeysWithValues: ids.map { ($0, PostCounters(likes: 9, comments: 31, shares: 7)) })
    }
}

@MainActor
struct SnapQuickCommentTests {
    private let id = PostID("post-0042")

    private func loaded(_ provider: TwoComments, entities: EntityStore? = nil) async -> FeedViewModel {
        let viewModel = FeedViewModel(repository: NoFeed(), commentsProvider: provider, entities: entities,
                                      unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()))
        await withCheckedContinuation { continuation in
            viewModel.onCommentStreamsChange = { _, _ in
                viewModel.onCommentStreamsChange = nil
                continuation.resume()
            }
            viewModel.pageDidBecomeActive(id)
        }
        return viewModel
    }

    /// A quick comment joins the post's comments at once, first, and the
    /// surface on show plays it next.
    @Test func aPostedCommentJoinsTheStreamUpNext() async throws {
        let viewModel = await loaded(TwoComments())
        var pushed: FeedViewModel.CommentStreams?
        viewModel.onCommentStreamsChange = { _, streams in pushed = streams }
        try await viewModel.postComment("So good", to: id)
        let streams = try #require(pushed)
        #expect(streams.commentCount == 3)
        let mine = try #require(streams.everyCue.first)
        #expect(mine.text == "So good" && streams.upNextID == mine.id)
    }

    /// The page says the post's counter, never the comments it loaded
    /// (#3253): the same number before and after they load. One sent moves it.
    @Test func theCountIsThePostsAndACommentMovesIt() async throws {
        let store = EntityStore()
        store.mergeCounts([id: PostCounts(comments: 215)], tier: .recent, freshness: .fresh)
        let viewModel = await loaded(TwoComments(), entities: store)
        #expect(viewModel.commentStreams(for: id).commentCount == 2, "precondition: two are loaded")
        #expect(viewModel.visibleCommentCount(for: id, opener: nil) == 215)
        try await viewModel.postComment("So good", to: id)
        #expect(viewModel.visibleCommentCount(for: id, opener: nil) == 216)
        #expect(store.post(id)?.commentCount == 216, "what its card in a list draws")
    }

    /// A comment its post's author has to approve is not one of the post's yet:
    /// the count waits with it, as the server's does.
    @Test func aCommentAwaitingReviewIsNotCounted() async throws {
        let store = EntityStore(), provider = TwoComments()
        store.mergeCounts([id: PostCounts(comments: 215)], tier: .recent, freshness: .fresh)
        let viewModel = await loaded(provider, entities: store)
        provider.hold()
        try await viewModel.postComment("So good", to: id)
        #expect(viewModel.commentStreams(for: id).commentCount == 3, "the viewer still sees it")
        #expect(store.post(id)?.commentCount == 215)
    }

    /// A post no list gave its counts (a link's, the map's) asks for them,
    /// once, its comments already known or not.
    @Test(arguments: [nil, 31] as [Int64?])
    func aPostWithACountMissingReadsThem(comments: Int64?) async {
        let store = EntityStore(), counters = Counters()
        store.mergeCounts([id: PostCounts(likes: 9, comments: comments)], tier: .recent, freshness: .fresh)
        let viewModel = await loaded(TwoComments(), entities: store)
        viewModel.postCounters = counters
        viewModel.readMissingCounters(of: [id])
        #expect(await settle { store.post(id)?.shareCount == 7 })
        #expect(store.post(id)?.commentCount == 31)
        viewModel.readMissingCounters(of: [id])
        #expect(counters.reads == 1, "known: nothing left to read")
    }

    /// A refused comment throws — the composer keeps the words — and the
    /// post's comments don't move.
    @Test func aRefusedCommentThrowsAndChangesNothing() async {
        let provider = TwoComments()
        let viewModel = await loaded(provider)
        provider.refuse()
        await #expect(throws: CommentsError.self) { try await viewModel.postComment("So good", to: id) }
        #expect(viewModel.commentStreams(for: id).commentCount == 2)
    }
}
