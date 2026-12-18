import CoreModels
import CoreStorage
import FeedInterface
import Foundation
import MediaCore
import MediaCoreFixtures
import PostSurfaces
import Testing
import TestSupport
import UIKit
@testable import Feed

/// ONE PAGE PER POST (#3025). Opening `#travel`'s tile 4 crashed the feed:
/// the window was the discover mosaic's tiles from the tapped one on, its
/// continuation walked the search's own order, and what followed the window's
/// last tile there was the opened post again — `[…, post-0117, post-0117]`,
/// which `Dictionary(uniqueKeysWithValues:)` in `render` trapped on. A post
/// brought twice now keeps its FIRST place, at every layer that merges.
@MainActor
struct DuplicatePostTests {
    /// Media posts by id; the first page and the next are scripted.
    private final class Source: FeedProviding, @unchecked Sendable {
        let firstPage: [FeedEntry]
        let nextPage: [FeedEntry]

        init(firstPage: [FeedEntry] = [], nextPage: [FeedEntry] = []) {
            self.firstPage = firstPage
            self.nextPage = nextPage
        }

        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage {
            FeedPage(entries: firstPage, nextPageToken: nextPage.isEmpty ? nil : "next", isCold: false)
        }
        func loadPage(afterToken token: String) async throws -> FeedPage {
            FeedPage(entries: nextPage, nextPageToken: nil, isCold: false, isEndOfSource: true)
        }
        func loadPost(_ id: PostID) async throws -> FeedEntry { DuplicatePostTests.entry(id.rawValue) }
    }

    nonisolated private static func entry(_ id: String, caption: String? = nil) -> FeedEntry {
        FeedEntry(
            post: Post(
                id: PostID(id), authorID: ProfileID("author-\(id)"), caption: caption ?? "caption \(id)",
                attachments: [MediaAttachment(
                    url: URL(string: "https://cdn.example/\(id).jpg"), thumbnailURL: nil,
                    mimeType: "image/jpeg", pixelWidth: 720, pixelHeight: 1280
                )],
                publishedAt: Date(timeIntervalSince1970: 0)
            ),
            author: AuthorSummary(id: ProfileID("author-\(id)"), handle: id, displayName: id, avatarURL: nil),
            likeCount: 1
        )
    }

    private func ids(_ raw: String...) -> [PostID] { raw.map { PostID($0) } }

    private func makeFeed(_ viewModel: FeedViewModel) -> SnapFeedViewController {
        let controller = SnapFeedViewController(
            viewModel: viewModel, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewer: { nil }
        )
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()
        return controller
    }

    // MARK: - The window's provider

    /// The crash's own shape: a window in the mosaic's order, short of media
    /// posts, filled from a continuation in the search's order that hands the
    /// opened post back. The fill skips it and keeps looking.
    @Test func aWindowFilledFromItsSourceNeverServesTheOpenedPostAgain() async throws {
        let next: [String: [PostID]] = ["last": ids("opened", "more")]
        let provider = FixedPostsFeedProvider(
            base: Source(), ids: ids("opened", "middle", "last"),
            continuation: { after in next[after.rawValue] },
            keepsToOpeningKind: true
        )

        let page = try await provider.loadFirstPage()

        #expect(page.entries.map(\.post.id) == ids("opened", "middle", "last", "more"))
    }

    // MARK: - The view model's merges

    /// A first page that lists a post twice: the first place wins, with its
    /// own content.
    @Test func aFirstPageThatRepeatsAPostKeepsItsFirstPlace() async throws {
        let viewModel = FeedViewModel(
            repository: Source(firstPage: [Self.entry("a"), Self.entry("b"), Self.entry("a", caption: "again")]),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        var rendered: [FeedItemDisplayModel] = []
        viewModel.onStateChange = { rendered = $0.items }
        viewModel.viewDidLoad()

        #expect(await settle { rendered.map(\.id) == self.ids("a", "b") }, "rendered \(rendered.map(\.id.rawValue))")
        #expect(rendered.first?.caption == "caption a")
    }

    /// A next page that brings a post already in the feed, and one of its own
    /// twice: each lands once, after what was there.
    @Test func aNextPageThatBringsAPostAlreadyInTheFeedAddsOnlyTheNewOnesOnce() async throws {
        let viewModel = FeedViewModel(
            repository: Source(
                firstPage: [Self.entry("a"), Self.entry("b")],
                nextPage: [Self.entry("c"), Self.entry("a"), Self.entry("c")]
            ),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        var rendered: [FeedItemDisplayModel] = []
        viewModel.onStateChange = { rendered = $0.items }
        viewModel.viewDidLoad()
        try #require(await settle { rendered.map(\.id) == self.ids("a", "b") })

        viewModel.askNextPage(near: 1)

        #expect(await settle { rendered.map(\.id) == self.ids("a", "b", "c") }, "rendered \(rendered.map(\.id.rawValue))")
    }

    // MARK: - The render

    /// A render handed a post twice lays it out once, at its first place,
    /// with the first copy's content — it never traps.
    @Test func aRenderWithAPostTwiceShowsItOnceAtItsFirstPlace() {
        let feed = makeFeed(FeedViewModel(
            repository: Source(), unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
        ))
        let models = FeedDisplayModelBuilder().build(
            [Self.entry("a"), Self.entry("b"), Self.entry("a", caption: "again")], relativeTo: Date()
        )

        feed.render(FeedViewModel.RenderState(phase: .content, items: models, isColdRefreshing: false, pagination: .idle))

        #expect(feed.orderedIDs == ids("a", "b"))
        #expect(feed.modelsByID[PostID("a")]?.caption == "caption a")
        withExtendedLifetime(feed) {}
    }
}
