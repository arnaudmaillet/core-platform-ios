import CoreModels
import CoreNetworking
import CoreStorage
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import PostSurfaces
import Testing
import ThreadKit
import UIKit
@testable import Feed

/// A followed post's grouped notification lands on its first unseen comment
/// (#2715, piece B): the text page opens on Recent, at the comment that
/// brings the row's number of people counting back from the newest.
@MainActor
struct UnseenCommentsLandingTests {
    private final class Posts: FeedProviding, @unchecked Sendable {
        private struct SeededOnly: Error {}
        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage { throw SeededOnly() }
        func loadPage(afterToken token: String) async throws -> FeedPage { throw SeededOnly() }
        func loadPost(_ id: PostID) async throws -> FeedEntry {
            FeedEntry(
                post: Post(id: id, authorID: ProfileID("x"), caption: "words", attachments: [], publishedAt: Date(timeIntervalSince1970: 0)),
                author: AuthorSummary(id: ProfileID("x"), handle: "x", displayName: "X", avatarURL: nil),
                likeCount: 3
            )
        }
    }

    private func comment(
        _ id: String, by author: String, parent: String? = nil, held: Bool = false
    ) -> CommentDisplayModel {
        CommentDisplayModel(entry: CommentEntry(
            id: id, authorID: ProfileID(author), authorName: author, authorHandle: author, body: "…",
            createdAt: Date(timeIntervalSince1970: 0), parentID: parent, isHeld: held
        ))
    }

    /// Newest first: the comment that brings the third person, skipping the
    /// viewer's own, replies, a held comment and a second comment by someone
    /// already counted.
    @Test func theFirstUnseenCommentBringsTheRowsPeople() {
        let newestFirst = [
            comment("c9", by: "lena"),
            comment("c9-r", by: "noah", parent: "c9"),
            comment("c8", by: "me"),
            comment("c7", by: "lena"),
            comment("c6", by: "omar", held: true),
            comment("c5", by: "ava"),
            comment("c4", by: "wes"),
            comment("c3", by: "kim"),
        ]
        #expect(PostDetailViewController.firstUnseenCommentID(in: newestFirst, newCommenters: 3, viewer: ProfileID("me")) == "c4")
        #expect(PostDetailViewController.firstUnseenCommentID(in: newestFirst, newCommenters: 1, viewer: ProfileID("me")) == "c9")
        #expect(PostDetailViewController.firstUnseenCommentID(in: newestFirst, newCommenters: 5, viewer: ProfileID("me")) == nil,
                "fewer people than the row: it waits")
    }

    /// The screen keeps the landing for its first post's panel, taken once.
    @Test func theLandingWaitsForItsPostsPanelAndIsTakenOnce() {
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(repository: Posts(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { id in
                PostDetailViewController(
                    viewModel: PostDetailViewModel(postID: id, repository: Posts()),
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                )
            },
            bookmarks: PostBookmarkStore(
                defaults: UserDefaults(suiteName: "unseen-landing-\(UUID().uuidString)")!,
                scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
            ), savedSounds: SavedSoundStore(scope: StorageScope()), viewer: { nil }
        )
        feed.openingRequests.landOnUnseenComments(3, for: PostID("p-1"))
        #expect(feed.openingRequests.takeUnseenLanding(for: PostID("p-2")) == nil, "another post's panel")
        #expect(feed.openingRequests.takeUnseenLanding(for: PostID("p-1")) == 3)
        #expect(feed.openingRequests.takeUnseenLanding(for: PostID("p-1")) == nil, "taken once")
    }

    /// The panel opens on Recent and stays there when Popular comes in; the
    /// landing waits for Recent's comments, and the reader's scroll cancels it.
    @Test func aLandingOpensOnRecentAndWaitsForItsComments() {
        let panel = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p-1"), repository: Posts()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        panel.landOnUnseenComments(newCommenters: 3)
        panel.loadViewIfNeeded()
        panel.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        panel.seedCommentCount(12)
        panel.view.layoutIfNeeded()
        #expect(panel.showsPopular, "guard: Popular came in")
        #expect(panel.visibleStreamKind == .recent)
        #expect(panel.unseenLanding == 3, "nothing to land on yet")

        panel.readerDidScroll()
        #expect(panel.unseenLanding == nil)
    }

    /// Without a landing the panel opens on Popular, as today.
    @Test func withoutALandingThePanelOpensOnPopular() {
        let panel = PostDetailViewController(
            viewModel: PostDetailViewModel(postID: PostID("p-1"), repository: Posts()),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        panel.loadViewIfNeeded()
        panel.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        panel.seedCommentCount(12)
        panel.view.layoutIfNeeded()
        #expect(panel.visibleStreamKind == .popular)
    }
}
