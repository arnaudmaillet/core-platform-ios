import CoreModels
import CoreNavigation
import CoreStorage
import EntityStore
import FeedInterface
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import TestSupport
import ThreadKit
import UIKit
@testable import Feed
@testable import PostSurfaces

/// A caption its author edited (#3109) shows changed on every surface drawing
/// the post, without a reload — the reader, the post's page, the cards, the
/// posts the app holds — and goes back when the server refuses it.
@MainActor
struct CaptionEditSurfacesTests {
    private let id = PostID("p1")

    private func entry(_ caption: String = "old") -> FeedEntry {
        let author = AuthorSummary(id: ProfileID("me"), handle: "me", displayName: "Me", avatarURL: nil)
        return FeedEntry(
            post: Post(id: id, authorID: author.id, caption: caption, attachments: [], publishedAt: Date()),
            author: author, likeCount: 7
        )
    }

    /// A feed of one post, whose copy always says the old words.
    private struct OnePost: FeedProviding {
        let entry: FeedEntry
        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage {
            FeedPage(entries: [entry], nextPageToken: nil, isCold: false)
        }
        func loadPage(afterToken token: String) async throws -> FeedPage { try await loadFirstPage() }
        func loadPost(_ id: PostID) async throws -> FeedEntry { entry }
        nonisolated func peekPost(_ id: PostID) -> FeedEntry? { entry }
    }

    // MARK: - The reader

    @Test func theReadersPageSaysTheNewWordsAndGoesBack() async {
        let entities = EntityStore()
        let model = FeedViewModel(
            repository: OnePost(entry: entry()), entities: entities,
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        var shown: [String?] = []
        model.onStateChange = { state in if let first = state.items.first { shown.append(first.caption) } }
        model.viewDidLoad()
        #expect(await settle { shown.last == "old" })

        entities.editCaption("new", of: id)
        #expect(shown.last == "new", "the page waited for a reload")

        let renders = shown.count
        entities.addLikes(1, to: id)
        #expect(shown.count == renders, "a like re-rendered the feed")

        // A refresh's copy still says the old words.
        model.refresh()
        #expect(await settle { shown.count > renders })
        #expect(shown.last == "new")

        entities.revertCaption(to: "old", of: id)
        #expect(shown.last == "old")
    }

    // MARK: - The post's page

    @Test func thePostsPageSaysTheNewWords() async {
        let entities = EntityStore()
        let model = PostDetailViewModel(postID: id, repository: OnePost(entry: entry()), entities: entities)
        var captions: [String] = []
        model.onPhaseChange = { phase in if case .content(let post) = phase { captions.append(post.caption) } }
        model.viewDidLoad()
        #expect(await settle { captions.last == "old" })
        entities.editCaption("new", of: id)
        #expect(captions.last == "new")
        entities.revertCaption(to: "old", of: id)
        #expect(captions.last == "old")
    }

    /// Opened after the edit, from a repository still holding the old copy.
    @Test func aPageOpenedLaterSaysThemToo() async {
        let entities = EntityStore()
        entities.editCaption("new", of: id)
        let model = PostDetailViewModel(postID: id, repository: OnePost(entry: entry()), entities: entities)
        var captions: [String] = []
        model.onPhaseChange = { phase in if case .content(let post) = phase { captions.append(post.caption) } }
        model.viewDidLoad()
        #expect(await settle { !captions.isEmpty })
        #expect(captions.allSatisfy { $0 == "new" })
    }

    // MARK: - Cards

    private func gallery(_ caption: String) -> GalleryPost {
        GalleryPost(id: id, kind: .text, isRepost: false, thumbnailURL: nil, caption: caption, publishedAtMS: 0)
    }

    private func page(_ entities: EntityStore) -> PostGridPageView {
        let name = "caption-edits-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        let page = PostGridPageView(
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()), style: .list, videoPlayback: nil,
            bookmarks: nil, withheldPosts: UnavailablePosts(viewerEvents: ViewerEvents())
        )
        page.staking = PostCardStaking(
            wallet: WalletStore(defaults: defaults, scope: StorageScope()), entities: entities,
            saves: PostBookmarkStore(scope: StorageScope())
        )
        return page
    }

    /// A profile's page, shown its gallery's own copies.
    @Test func aHostedPagesCardSaysTheNewWordsAndGoesBack() {
        let entities = EntityStore()
        let page = page(entities)
        page.show(.content([gallery("old")]))
        #expect(page.posts.map(\.caption) == ["old"])

        entities.editCaption("new", of: id)
        #expect(page.posts.map(\.caption) == ["new"])
        // The gallery hands its old copy again (a tab left and come back to).
        page.show(.content([gallery("old")]))
        #expect(page.posts.map(\.caption) == ["new"])

        entities.revertCaption(to: "old", of: id)
        #expect(page.posts.map(\.caption) == ["old"])
    }

    /// A page rendered directly (a search's, a place's list).
    @Test func aRenderedPagesCardSaysTheNewWordsAndGoesBack() {
        let entities = EntityStore()
        let page = page(entities)
        page.render(.content([gallery("old")]))
        entities.editCaption("new", of: id)
        #expect(page.posts.map(\.caption) == ["new"])
        entities.revertCaption(to: "old", of: id)
        #expect(page.posts.map(\.caption) == ["old"])
    }

    // MARK: - What the app holds, and the map

    @Test func theHeldPostSaysTheNewWordsAndTheMapIsTold() {
        let entities = EntityStore()
        let feed = FeedFeatureBuilder(dependencies: .testing(
            repository: OnePost(entry: entry()), imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            postDrafts: PostDraftStore(scope: StorageScope()), entities: entities,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            viewHistory: PostViewHistoryStore(scope: StorageScope()),
            unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents()),
            savedSounds: SavedSoundStore(scope: StorageScope()),
            viewerProfile: { nil }
        ))
        var heard: [String] = []
        let observation = feed.observeCaptionEdits { _, text in heard.append(text) }
        #expect(feed.heldGalleryPost(id)?.caption == "old")
        entities.editCaption("new", of: id)
        #expect(feed.heldGalleryPost(id)?.caption == "new")
        #expect(heard == ["new"])
        withExtendedLifetime(observation) {}
    }
}
