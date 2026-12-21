import CoreModels
import CoreNetworking
import CoreStorage
import DesignSystem
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import UIKit
@testable import Feed
@testable import PostSurfaces
@testable import ThreadKit

/// A text post's page (#2704, the owner 2026-12-04): no balance, its own
/// toolbar (#2844), the post drawn as its list card wired to the page's
/// actions, the author once, in the card, and no like pill floating over it.
/// A media page in the same feed keeps its bars and its pill.
@MainActor
struct TextPageTests {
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

    private func text(_ id: String) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("x"), authorName: "X", metaText: "", avatarURL: nil,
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

    private func makeWallet() -> WalletStore {
        let suite = "text-page-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let wallet = WalletStore(defaults: defaults, scope: StorageScope())
        wallet.credit(100)
        return wallet
    }

    private func makeFeed(_ models: [FeedItemDisplayModel]) -> SnapFeedViewController {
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
            wallet: makeWallet(),
            bookmarks: PostBookmarkStore(
                defaults: UserDefaults(suiteName: "text-page-bookmarks-\(UUID().uuidString)")!,
                scope: StorageScope(owner: .member(account: "acc-1", profile: "prof-1"))
            ), savedSounds: SavedSoundStore(scope: StorageScope()), viewer: { nil }
        )
        // The classic media page: its toolbar shows what a text page drops.
        controller.layout = .classic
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

    private func pager(of feed: SnapFeedViewController) throws -> UICollectionView {
        try #require(feed.view.subviews.compactMap { $0 as? UICollectionView }.first)
    }

    // MARK: - The bars

    /// The text page's own toolbar (#2844), each in its own bubble, in place
    /// of its composer bar: as a page opens — locked — `[══ centre ══] [💬]`,
    /// the jump out of the bar until it can be used (#3020).
    private static let textPageItems = [SnapTextPageToolbar.ID.more, SnapTextPageToolbar.ID.comment]

    private func identifiers(_ feed: SnapFeedViewController) -> [String] {
        (feed.toolbarItems ?? []).compactMap(\.identifier)
    }

    @Test func aTextPageWearsItsOwnToolbarAndNoBalanceAndAMediaPageKeepsItsBars() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        #expect(identifiers(feed) == Self.textPageItems, "a text page's toolbar: \(identifiers(feed))")
        // Opened, locked: the centre leads, then its separator and 💬 (#3020).
        #expect(feed.toolbarItems?.count == 3, "the items share a bubble: \(feed.toolbarItems?.count ?? 0)")
        let centre = feed.toolbarItems?[0].customView as? StretchedBarLabel
        #expect(centre?.stretches == true, "the centre does not stretch")
        // 💬 is the comment glyph, the action row's — not the private messages' (#2844).
        let comment = feed.toolbarItems?.first { $0.identifier == SnapTextPageToolbar.ID.comment }
        let glyph = comment?.image?.pngData()
        #expect(glyph != nil && glyph == AppSymbol.comment.image()?.pngData(), "💬 is not the comment glyph")
        #expect(glyph != AppSymbol.message.image()?.pngData(), "💬 is the private messages' glyph")
        // The fade under it is the page's own (#2844): the bar names no list.
        #expect(feed.contentScrollView(for: .bottom) == nil, "the toolbar draws an edge of its own")
        #expect(feed.walletBadgeItem == nil, "a text page wears the balance")
        try settle(feed, on: 1)
        #expect(feed.toolbarItems?.contains { $0.identifier == SnapFooterToolbar.ID.save } == true, "a media page lost its toolbar")
        #expect(feed.walletBadgeItem != nil, "a media page lost its balance")
        withExtendedLifetime(feed) {}
    }

    /// ⚠️ THE TOOLBAR CHANGES HANDS WITH THE AUTHOR (the owner's device,
    /// 2026-11-01): once the next page covers more than half the screen, on
    /// the same scroll callback as the author's pill — not at the settle, a
    /// beat later — and back again below half.
    @Test func theToolbarChangesHandsAtHalfAPage() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        let collection = try pager(of: feed)
        let height = collection.bounds.height
        for (fraction, onText) in [(0.4, true), (0.6, false), (0.45, true)] as [(CGFloat, Bool)] {
            collection.setContentOffset(CGPoint(x: 0, y: height * fraction), animated: false)
            feed.scrollViewDidScroll(collection)
            #expect((identifiers(feed) == Self.textPageItems) == onText,
                    "at \(fraction) of a page the toolbar is \(identifiers(feed))")
        }
        withExtendedLifetime(feed) {}
    }

    /// The like is the card's: no pill floats over a text page,
    /// and Repost is the share sheet's. A media page keeps its pill, and its
    /// toolbar repost.
    @Test func aTextPageFloatsNoLikePillAndItsSheetReposts() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        let collection = try pager(of: feed)
        collection.layoutIfNeeded()
        func page(_ id: String) throws -> SnapFeedCell {
            try #require(collection.visibleCells.compactMap { $0 as? SnapFeedCell }.first { $0.representedPostID == PostID(id) })
        }
        #expect(try page("a").debugChrome.debugBoostButton.isHidden, "a pill floats over the text page")
        #expect(feed.shareSheetActions(for: PostID("a")).contains { $0.title == "Repost" }, "no repost in the sheet")
        try settle(feed, on: 1)
        collection.layoutIfNeeded()
        #expect(try !page("b").debugChrome.debugBoostButton.isHidden, "a media page lost its pill")
        #expect(!feed.shareSheetActions(for: PostID("b")).contains { $0.title == "Repost" })
        withExtendedLifetime(feed) {}
    }

    // MARK: - The card

    @Test func theCardIsAskedOnlyOnATextPage() {
        let feed = makeFeed([text("a"), media("b")])
        #expect(feed.textCaptionCard(for: PostID("a")) != nil, "a text page draws no card")
        #expect(feed.textCaptionCard(for: PostID("b")) == nil, "a media page draws the card")
        withExtendedLifetime(feed) {}
    }

    /// The panel the screen mounts is dressed for its page: the card on a
    /// text page, the caption row on a media one.
    @Test func thePanelWearsTheCardOnlyOnATextPage() {
        let feed = makeFeed([text("a"), media("b")])
        let posts = Posts()
        func panel(_ id: String) -> PostDetailViewController {
            let panel = PostDetailViewController(
                viewModel: PostDetailViewModel(postID: PostID(id), repository: posts),
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
            )
            feed.applyTextPageCard(to: panel, for: PostID(id))
            return panel
        }
        #expect(panel("a").captionCard != nil, "a text page's panel draws its caption row")
        #expect(panel("b").captionCard == nil, "a media page's panel draws the card")
        withExtendedLifetime(feed) {}
    }

    private func boundCard(_ feed: SnapFeedViewController, id: String) throws -> PostGridListRowCell {
        let cell = TextPageCardCell(frame: CGRect(x: 0, y: 0, width: 358, height: 200))
        let post = GalleryPost(
            id: PostID(id), kind: .text, isRepost: false, thumbnailURL: nil, caption: "words", publishedAtMS: 0,
            authorID: ProfileID("x"), authorName: "X", authorHandle: "x", reactionCount: 3, commentCount: 2
        )
        cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        try #require(feed.textCaptionCard(for: PostID(id))).bind(cell.card)
        return cell.card
    }

    @Test func theCardsShareAndStarAreThePages() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        let card = try boundCard(feed, id: "a")
        #expect(card.authorBandModel?.showsIdentity == true, "the card does not name its author")
        let share = try #require(card.onShareTapped, "the card draws no share")
        share()
        #expect(feed.postActions.debugSharedPostIDs == [PostID("a")])
        let save = try #require(card.onBookmarkTapped, "the card draws no star")
        #expect(!feed.bookmarks.isSaved("a"))
        save()
        #expect(feed.bookmarks.isSaved("a"), "the card's star saved nothing")
        #expect(card.isBookmarked, "the card's star does not say it")
        #expect(card.onStake != nil && card.onCommentsTapped != nil, "the like or the comments are not wired")
        let menu = try #require(card.authorMenuActions?(), "the card's ... offers nothing")
        #expect(!menu.isEmpty)
        withExtendedLifetime(feed) {}
    }

    /// The card stands where a list's row stands, its words on the comments'
    /// column, and the hairline under it spans the screen.
    @Test func theCardBleedsToAListsRowAndItsHairlineSpansTheScreen() {
        let cell = TextPageCardCell(frame: CGRect(x: 0, y: 0, width: 358, height: 200))
        cell.configure(
            with: GalleryPost(id: PostID("a"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "words", publishedAtMS: 0),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        cell.layoutIfNeeded()
        #expect(cell.card.frame.minX == -12 && cell.card.frame.width == 382)
        #expect(cell.debugRuleFrame.minX == -Spacing.lg && cell.debugRuleFrame.width == 358 + 2 * Spacing.lg)
        #expect(cell.debugRuleFrame.minY > cell.card.frame.maxY)
        let fitted = cell.preferredLayoutAttributesFitting(UICollectionViewLayoutAttributes(forCellWith: IndexPath(item: 0, section: 0)).with(width: 358))
        #expect(fitted.size.height > cell.debugRuleFrame.maxY - 0.5, "the row is shorter than its card and hairline")
    }
}

private extension UICollectionViewLayoutAttributes {
    func with(width: CGFloat) -> UICollectionViewLayoutAttributes {
        frame = CGRect(x: 0, y: 0, width: width, height: 200)
        return self
    }
}
