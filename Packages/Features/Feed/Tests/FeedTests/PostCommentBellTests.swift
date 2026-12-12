import CoreModels
import CoreNetworking
import CoreStorage
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import TestSupport
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// A post's bell (#2715, `-post-comment-bell`): the text page's top bar ends
/// on it, every post menu offers the same switch, and they read and write one
/// state per post. With no store (the flag off) there is neither.
@MainActor
struct PostCommentBellTests {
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

    /// The server's answer to every change.
    private final class Server: PostCommentFollowSyncing, @unchecked Sendable {
        let refuses: Bool
        init(refuses: Bool = false) { self.refuses = refuses }
        func setFollowing(_ isOn: Bool, postID: String) async throws {
            if refuses { throw URLError(.notConnectedToInternet) }
        }
    }

    private static func store(refuses: Bool = false, profile: String? = "prof-1") -> PostCommentFollowStore {
        let suite = "post-comment-bell-\(UUID().uuidString)"
        let owner: StorageScope.Owner = profile.map { .member(account: "acc-1", profile: $0) } ?? .guest
        return PostCommentFollowStore(
            defaults: UserDefaults(suiteName: suite)!, scope: StorageScope(owner: owner),
            sync: Server(refuses: refuses)
        )
    }

    private func text(_ id: String, author: String = "x") -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID(author), authorName: "X", metaText: "", avatarURL: nil,
            caption: "words", mediaURL: nil, mediaKind: .image, thumbnailURL: nil, audioText: nil, likeCount: 3
        )
    }

    private func media(_ id: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("x"), authorName: "X", metaText: "", avatarURL: nil,
            caption: "caption", mediaURL: URL(string: "https://example.test/\(id).jpg"), mediaKind: .image,
            thumbnailURL: nil, audioText: nil, likeCount: 3
        )
    }

    private func makeFeed(_ models: [FeedItemDisplayModel], store: PostCommentFollowStore?) -> SnapFeedViewController {
        let posts = Posts()
        let controller = SnapFeedViewController(
            viewModel: FeedViewModel(repository: posts, unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { id in
                PostDetailViewController(
                    viewModel: PostDetailViewModel(postID: id, repository: posts),
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                )
            },
            bookmarks: PostBookmarkStore(
                defaults: UserDefaults(suiteName: "post-comment-bell-saves-\(UUID().uuidString)")!,
                scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
            ), savedSounds: SavedSoundStore(scope: StorageScope()), viewer: { nil }
        )
        controller.commentBell.store = store
        controller.commentBell.screen = controller
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.seedProjection(models)
        controller.view.layoutIfNeeded()
        controller.beginAppearanceTransition(true, animated: false)
        controller.endAppearanceTransition()
        // The quiet turns after it, which build the text pages either side (#2855).
        controller.debugRunStagedPanels()
        return controller
    }

    private func settle(_ feed: SnapFeedViewController, on index: Int) throws {
        let collection = try #require(feed.view.subviews.compactMap { $0 as? UICollectionView }.first)
        collection.setContentOffset(CGPoint(x: 0, y: CGFloat(index) * collection.bounds.height), animated: false)
        collection.layoutIfNeeded()
        feed.scrollViewDidEndDecelerating(collection)
        // The quiet turns after it, which build the text pages either side (#2855).
        feed.debugRunStagedPanels()
        feed.view.layoutIfNeeded()
    }

    /// Waits for `condition`, up to 30 s. A deadline, not a count of turns:
    /// the store's write runs on the shared executor, which a loaded CI
    /// runner (every suite in parallel) can hold off for seconds.
    /// ⚠️ A BUDGET OF LOOKS, never a clock (`settle`, #2392): a 30 s
    /// deadline ran out on a starved hosted runner while the main actor
    /// was held (CI 2026-12-11, 261 s).
    private func wait(_ condition: () -> Bool) async {
        await TestSupport.settle { condition() }
    }

    // MARK: - The bell in the bar

    /// The text page's bar ends on the bell; a media page has none.
    @Test func aTextPagesBarEndsOnTheBell() throws {
        let feed = makeFeed([text("a"), media("b")], store: Self.store())
        try settle(feed, on: 0)
        #expect(feed.engagedTrailingItems().first?.identifier == SnapCommentBell.itemID,
                "the bar: \(feed.engagedTrailingItems().map { $0.identifier ?? "-" })")
        try settle(feed, on: 1)
        #expect(!feed.engagedTrailingItems().contains { $0.identifier == SnapCommentBell.itemID })
        withExtendedLifetime(feed) {}
    }

    /// Flag off (no store): no bell, and no menu row anywhere.
    @Test func flagOffShowsNoBellAndNoRow() throws {
        let feed = makeFeed([text("a"), media("b")], store: nil)
        try settle(feed, on: 0)
        #expect(!feed.engagedTrailingItems().contains { $0.identifier == SnapCommentBell.itemID })
        try settle(feed, on: 1)
        #expect(!feed.shareSheetActions(for: PostID("b")).contains { $0.title.contains("notifications") })
        let rows = PostMenuRows(comment: {}).rows(for: Self.galleryPost, anchor: UIView())
        #expect(!rows.contains { $0.title.contains("notifications") })
        withExtendedLifetime(feed) {}
    }

    /// Off: the outline bell in the bar's ink. On: the filled bell in the
    /// primary. VoiceOver reads its name and its state.
    @Test func theBellReadsItsState() async throws {
        let store = Self.store()
        let bell = SnapCommentBell()
        bell.store = store
        let item = try #require(bell.barItem(for: PostID("p-1"), authorID: ProfileID("x")))
        #expect(item.accessibilityLabel == "Notify me of new comments")
        #expect(item.accessibilityValue == "Off")
        #expect(item.tintColor == .label)

        await store.setFollowing(true, postID: "p-1")
        await wait { item.accessibilityValue == "On" }
        #expect(item.accessibilityValue == "On")
        #expect(item.tintColor == Palette.tint)
        #expect(item === bell.barItem(for: PostID("p-2"), authorID: ProfileID("x")), "one item, kept")
        #expect(item.accessibilityValue == "Off", "dressed for the next post")
    }

    /// A guest has no bell; the viewer's own post's bell is on by default.
    @Test func aGuestHasNoBellAndTheViewersOwnPostFollows() {
        let guest = SnapCommentBell()
        guest.store = Self.store(profile: nil)
        #expect(guest.barItem(for: PostID("p-1"), authorID: ProfileID("x")) == nil)

        let own = SnapCommentBell()
        own.store = Self.store()
        _ = own.barItem(for: PostID("p-mine"), authorID: ProfileID("prof-1"))
        #expect(own.isOn, "the viewer's own post follows by default")
    }

    // MARK: - One state

    private static let galleryPost = GalleryPost(
        id: PostID("p-1"), kind: .text, isRepost: false, thumbnailURL: nil,
        caption: "Third coffee.", publishedAtMS: 1_800_000_000_000,
        authorID: ProfileID("x"), authorName: "X", authorHandle: "x", reactionCount: 1
    )

    private static func notificationsRow(_ rows: [PostCardMenuAction]) -> PostCardMenuAction? {
        rows.first { if case .commentNotifications = $0 { true } else { false } }
    }

    /// A card's ⋯ and the bell are one switch: turned on from the menu, the
    /// bell is on, and the menu then offers to turn it off.
    @Test func theMenuAndTheBellShareOneState() async throws {
        let store = Self.store()
        let bell = SnapCommentBell()
        bell.store = store
        _ = bell.barItem(for: PostID("p-1"), authorID: ProfileID("x"))

        let anchor = UIView()
        let rows = PostMenuRows(comment: {}, commentFollows: store).rows(for: Self.galleryPost, anchor: anchor)
        let row = try #require(Self.notificationsRow(rows))
        #expect(row.title == "Turn on notifications")
        guard case .commentNotifications(_, let perform) = row else { return }
        perform()
        await wait { bell.isOn }
        #expect(bell.isOn, "the bell did not hear the menu")

        let again = PostMenuRows(comment: {}, commentFollows: store).rows(for: Self.galleryPost, anchor: anchor)
        #expect(Self.notificationsRow(again)?.title == "Turn off notifications")
    }

    /// The media page's sheet offers the same switch; a text page has its
    /// bell instead.
    @Test func theMediaPagesSheetOffersTheSwitch() throws {
        let feed = makeFeed([text("a"), media("b")], store: Self.store())
        try settle(feed, on: 1)
        #expect(feed.shareSheetActions(for: PostID("b")).contains { $0.title == "Turn on notifications" })
        #expect(!feed.shareSheetActions(for: PostID("a")).contains { $0.title.contains("notifications") })
        withExtendedLifetime(feed) {}
    }

    // MARK: - Commenting, and a refusal

    /// The first comment turns the bell on, with the toast's "Turn off"; a
    /// post where the viewer turned it off stays off.
    @Test func commentingTurnsTheBellOnOnce() async throws {
        let store = Self.store()
        let screen = UIViewController()
        screen.loadViewIfNeeded()
        let first = PostCommentNotifications.didComment(on: "p-1", authorID: "x", store: store, from: screen)
        #expect(await first?.value == .turnedOn)
        #expect(store.isFollowing("p-1", authorID: "x"))
        let toast = try #require(screen.view.subviews.compactMap { $0 as? ToastView }.last)
        #expect(toast.message == "You'll be notified of new comments")
        // Its "Turn off" switches it back.
        toast.debugTapAction()
        await wait { !store.isFollowing("p-1", authorID: "x") }
        #expect(!store.isFollowing("p-1", authorID: "x"), "Turn off did not turn it off")

        await store.setFollowing(false, postID: "p-2")
        let second = PostCommentNotifications.didComment(on: "p-2", authorID: "x", store: store, from: screen)
        #expect(await second?.value == .unchanged)
        #expect(!store.isFollowing("p-2", authorID: "x"))
    }

    /// A refused change rolls back, and says so.
    @Test func aRefusedTapRollsBackWithAnErrorToast() async throws {
        let store = Self.store(refuses: true)
        let screen = UIViewController()
        screen.loadViewIfNeeded()
        let landed = await PostCommentNotifications.set(true, postID: "p-1", in: store, from: screen).value
        #expect(!landed)
        #expect(!store.isFollowing("p-1", authorID: "x"))
        let toast = try #require(screen.view.subviews.compactMap { $0 as? ToastView }.last)
        #expect(toast.message == "Couldn't turn on notifications")
    }
}
