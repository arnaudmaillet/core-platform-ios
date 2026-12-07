import CoreContracts
import CoreModels
import CoreNetworking
import Foundation
import PostSurfaces
import Testing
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
    func refuse() { lock.withLock { refuses = true } }

    private static func entry(_ id: String, _ body: String) -> CommentEntry {
        CommentEntry(id: id, authorID: ProfileID("a-\(id)"), authorName: "A", authorHandle: "a",
                     body: body, createdAt: Date(timeIntervalSince1970: 1000))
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
        return Self.entry(commentID, body)
    }
}

@MainActor
struct SnapQuickCommentTests {
    private let id = PostID("post-0042")

    private func loaded(_ provider: TwoComments) async -> FeedViewModel {
        let viewModel = FeedViewModel(repository: NoFeed(), commentsProvider: provider,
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
