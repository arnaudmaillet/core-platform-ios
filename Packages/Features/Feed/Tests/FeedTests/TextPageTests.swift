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

    /// The text page's own toolbar (#2844, #3090), in place of its composer
    /// bar: as this page opens — locked, its comments not known — the field
    /// alone, the jump and the read item out of the bar until they can be used
    /// (#3020).
    private static let textPageItems = [SnapPageToolbar.ID.write]

    /// A media page's: the read item is always up.
    private static let mediaPageItems = [SnapPageToolbar.ID.write, SnapPageToolbar.ID.read]

    private func identifiers(_ feed: SnapFeedViewController) -> [String] {
        (feed.toolbarComposer.readerBar.items ?? []).compactMap(\.identifier)
    }

    @Test func eachKindOfPageWearsItsToolbarAndNoBalance() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        #expect(identifiers(feed) == Self.textPageItems, "a text page's toolbar: \(identifiers(feed))")
        let field = feed.toolbarComposer.readerBar.items?[0].customView as? StretchedBarLabel
        #expect(field?.stretches == true && field?.title == "Add a comment…", "the field does not stretch")
        // The fade under it is the page's own (#2844): the bar names no list.
        #expect(feed.contentScrollView(for: .bottom) == nil, "the toolbar draws an edge of its own")
        #expect(feed.walletBadgeItem == nil, "a text page wears the balance")
        try settle(feed, on: 1)
        #expect(identifiers(feed) == Self.mediaPageItems, "a media page's toolbar: \(identifiers(feed))")
        #expect(feed.walletBadgeItem == nil, "a media page wears the balance")
        withExtendedLifetime(feed) {}
    }

    /// ⚠️ THE TOOLBAR CHANGES HANDS WITH THE PICTURE (the owner's device,
    /// 2026-11-01): once the next page covers more than half the screen, on
    /// the same scroll callback — not at the settle, a beat later — and back
    /// again below half.
    @Test func theToolbarChangesHandsAtHalfAPage() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        let collection = try pager(of: feed)
        let height = collection.bounds.height
        for (fraction, onText) in [(0.4, true), (0.6, false), (0.45, true)] as [(CGFloat, Bool)] {
            collection.setContentOffset(CGPoint(x: 0, y: height * fraction), animated: false)
            feed.scrollViewDidScroll(collection)
            #expect(identifiers(feed) == (onText ? Self.textPageItems : Self.mediaPageItems),
                    "at \(fraction) of a page the toolbar is \(identifiers(feed))")
        }
        withExtendedLifetime(feed) {}
    }

    /// The like is the card's on a text page and the author line's on a media
    /// one: no pill floats over either, and Repost is the share sheet's.
    @Test func noPageFloatsALikePillAndItsSheetReposts() throws {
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
        let line = try page("b").debugChrome.actionColumn.authorLine
        #expect(try page("b").debugChrome.debugBoostButton.isHidden, "a pill floats over the media page")
        #expect(!line.isHidden && line.actions?.debugButton(.like) != nil, "a media page lost its like")
        #expect(feed.shareSheetActions(for: PostID("b")).contains { $0.title == "Repost" }, "no repost in the sheet")
        withExtendedLifetime(feed) {}
    }

    // MARK: - The ground under the header

    /// ⚠️ ONE EVEN GROUND FROM THE TOP OF THE SCREEN DOWN (#2916): the page's
    /// own frost drew a lighter band there in Dark Mode, 41 against the
    /// ground's 28, which rode the page as it swiped. Nothing of the page's
    /// stands under the header: no band of ours, and no list's system edge.
    @Test func nothingIsDrawnUnderATextPagesHeader() throws {
        let feed = makeFeed([text("a"), text("b")])
        for (index, id) in ["a", "b"].enumerated() {
            try settle(feed, on: index)
            let page = try #require(try pager(of: feed).visibleCells.compactMap { $0 as? SnapFeedCell }
                .first { $0.representedPostID == PostID(id) })
            #expect(page.commentsEngagement.isShowingComments, "guard: page \(id) shows no panel")
            let views = Self.tree(page)
            #expect(!views.contains { $0 is ProgressiveFrostView }, "a frost band on page \(id)")
            // The emote rail and a panel's stand-in hide their edge as they
            // join a window, which this feed has none of: a text page does not
            // show the rail, `SnapRestingPanelStagingTests` holds the stand-in.
            let underHeader = views.compactMap { $0 as? UIScrollView }
                .filter { !($0 is SnapShortcutRailView) && !($0.superview is RestingCommentsPlaceholderView) }
                .filter { $0.bounds.height > 0 && $0.convert($0.bounds, to: page).minY < 100 }
            #expect(underHeader.count >= 2, "guard: page \(id)'s pager and streams were not found")
            for list in underHeader {
                #expect(list.topEdgeEffect.isHidden, "\(type(of: list)) draws the system's edge on page \(id)")
            }
        }
        withExtendedLifetime(feed) {}
    }

    private static func tree(_ view: UIView) -> [UIView] { [view] + view.subviews.flatMap(tree) }

    // MARK: - The card

    /// ⚠️ ONE CARD WHEREVER A POST'S COMMENTS ARE LISTED (#3174): the panel of
    /// a media page's sheet is wired as a text page's is. Only the text page's
    /// hidden stream holds its work.
    @Test func everyPanelWearsTheCard() {
        let feed = makeFeed([text("a"), media("b")])
        let posts = Posts()
        func panel(_ id: String) -> PostDetailViewController {
            let panel = PostDetailViewController(
                viewModel: PostDetailViewModel(postID: PostID(id), repository: posts),
                imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
            )
            feed.applyCaptionCard(to: panel, for: PostID(id))
            return panel
        }
        #expect(panel("a").captionCard?.standsOnTextPage == true)
        #expect(panel("b").captionCard?.standsOnTextPage == false, "a media page's panel has no card, or a text page's")
        withExtendedLifetime(feed) {}
    }

    private func boundCard(_ feed: SnapFeedViewController, id: String) -> PostGridListRowCell {
        let cell = TextPageCardCell(frame: CGRect(x: 0, y: 0, width: 358, height: 200))
        let post = GalleryPost(
            id: PostID(id), kind: .text, isRepost: false, thumbnailURL: nil, caption: "words", publishedAtMS: 0,
            authorID: ProfileID("x"), authorName: "X", authorHandle: "x", reactionCount: 3, commentCount: 2
        )
        cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
        feed.captionCard(for: PostID(id)).bind(cell.card)
        return cell.card
    }

    @Test func theCardsShareAndStarAreThePages() throws {
        let feed = makeFeed([text("a"), media("b")])
        try settle(feed, on: 0)
        let card = boundCard(feed, id: "a")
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
