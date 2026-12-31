import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import Foundation
import MediaCore
import MediaCoreFixtures
import PostGrid
import Testing
import TestSupport
import UIKit
@testable import Feed
@testable import PostSurfaces

/// The post pages' reaction rail (#3077): a long press on ♥ — the media
/// page's author line, the text page's card — opens it for the page's post;
/// its row (#3086) is ❤️, then every emote counted at least once, most
/// counted first, then the viewer's recents and the default list to fill
/// it; a tap reacts once, the page's way, and the pager is held while it is
/// up. Its ❤️ is the page's ♥ (the owner,
/// 2026-12-21): the like count, the viewer's like, the ♥'s own tap. The full
/// panel (#3078): offered by the chevron and the pull, the hold's finger
/// handed over, the post's reactions leading it (the rail's slots, ❤️ in
/// place); a tap there reacts once, the page's way, and ❤️ there likes.
@MainActor
@Suite(.serialized)
struct SnapReactionRailTests {
    // MARK: - Fixtures

    private static func recents(_ ids: [String] = []) -> EmoteRecents {
        let suite = "snap-reaction-rail-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let recents = EmoteRecents(defaults: defaults)
        for id in ids.reversed() {
            if let emote = EmoteCatalog.shared.emote(id: id) { recents.record(emote) }
        }
        return recents
    }

    /// Counts by emote id: the pool's others count nothing.
    private static func source(
        counts: [String: Int], recents: EmoteRecents = recents()
    ) -> SimulatedPostReactions {
        SimulatedPostReactions(catalog: .shared, recents: recents) { emote, _ in counts[emote.id] ?? 0 }
    }

    private final class Posts: FeedProviding, @unchecked Sendable {
        private struct SeededOnly: Error {}
        func cachedFirstPage() async -> [FeedEntry]? { nil }
        func loadFirstPage() async throws -> FeedPage { throw SeededOnly() }
        func loadPage(afterToken token: String) async throws -> FeedPage { throw SeededOnly() }
        func loadPost(_ id: PostID) async throws -> FeedEntry { throw SeededOnly() }
    }

    /// The screen a rail opens over, what it reacted, and its post's like.
    private final class Screen: UIViewController, SnapReactionRailHost {
        private(set) var reactions: [String] = []
        var like = SnapReactionRail.LikeState(count: 14, liked: false)
        lazy var pagerScrollLock = SnapPagerScrollLock { nil }
        func react(_ text: String, to id: PostID) { reactions.append("\(text)→\(id.rawValue)") }
        func likeState(for id: PostID) -> SnapReactionRail.LikeState { like }
    }

    private func model(_ id: String, media: Bool) -> FeedItemDisplayModel {
        FeedItemDisplayModel(
            id: PostID(id), authorID: ProfileID("a"), authorName: "A", metaText: "",
            avatarURL: nil, caption: "words", mediaURL: media ? URL(string: "https://example.test/\(id).mp4") : nil,
            mediaKind: .video, thumbnailURL: nil, audioText: nil, likeCount: 3
        )
    }

    private func makeFeed(_ models: [FeedItemDisplayModel], in window: UIWindow) -> SnapFeedViewController {
        let posts = Posts()
        let feed = SnapFeedViewController(
            viewModel: FeedViewModel(
                repository: posts, unavailablePosts: UnavailablePosts(viewerEvents: ViewerEvents())
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()),
            makeCommentsPanelContent: { id in
                PostDetailViewController(
                    viewModel: PostDetailViewModel(postID: id, repository: posts),
                    imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
                )
            },
            wallet: nil,
            bookmarks: PostBookmarkStore(scope: StorageScope()),
            savedSounds: SavedSoundStore(scope: StorageScope()), viewer: { nil }
        )
        window.rootViewController = feed
        feed.view.frame = window.bounds
        feed.seedProjection(models)
        feed.view.layoutIfNeeded()
        return feed
    }

    private func hosting(_ body: (UIWindow) async throws -> Void) async rethrows {
        ReactionRailOverlay.debugStandsInTheWindow = true
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 440, height: 956))
        window.isHidden = false
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        try await body(window)
    }

    // MARK: - What it shows

    /// Every emote the post was given, most counted first (ties keep the
    /// wheel's order), each with its count — no limit since #3086, the row
    /// scrolls; no ❤️ — the like leads the row on its own.
    @Test func theRowShowsEveryCountedEmoteMostCountedFirst() {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let counts = [
            pool[4].id: 900, pool[1].id: 30, pool[2].id: 30, pool[9].id: 1_200, SnapQuickComment.heartID: 5_000,
        ]
        var allCounted: [String: Int] = [:]
        for (index, emote) in pool.enumerated() { allCounted[emote.id] = 100 - index }
        let row = Self.source(counts: counts).reactions(for: PostID("p"), filling: 8)
        #expect(row.prefix(4).map(\.emote.id) == [pool[9].id, pool[4].id, pool[1].id, pool[2].id])
        #expect(row.prefix(4).map(\.count) == [1_200, 900, 30, 30])
        #expect(!row.contains { $0.emote.id == SnapQuickComment.heartID }, "❤️ among the reactions")
        let full = Self.source(counts: allCounted).reactions(for: PostID("p"), filling: 8)
        #expect(full.count == pool.count, "the row is cut: \(full.count) of \(pool.count) counted")
        #expect(full.map(\.emote.id) == pool.map(\.id))
        #expect(full.allSatisfy { ($0.count ?? 0) >= 1 }, "a filler among more counted than the row's places")
    }

    /// Fewer counted than the row's places: the viewer's recents, then the
    /// default list, with no count, each emote once — as before #3086.
    @Test func freeSlotsTakeTheRecentsThenTheDefaultsWithNoCount() {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let recent = "noto:1f62e"
        let row = Self.source(counts: [pool[3].id: 8], recents: Self.recents([recent, pool[3].id]))
            .reactions(for: PostID("p"), filling: 8)
        #expect(row.count == 8)
        #expect(row[0].emote.id == pool[3].id && row[0].count == 8)
        #expect(row[1].emote.id == recent && row[1].count == nil, "the recent did not take the first free slot")
        #expect(Array(row.dropFirst(2).map(\.emote.id)) == pool.filter { $0.id != pool[3].id }.prefix(6).map(\.id))
        #expect(Set(row.map(\.emote.id)).count == row.count, "an emote shows twice")
        #expect(row.dropFirst().allSatisfy { $0.count == nil })
    }

    /// A reaction counts one more and wears the viewer's tint on the next
    /// opening; one given from the recents joins the counted ones.
    @Test func aReactionCountsOneMoreAndIsTheViewers() throws {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let source = Self.source(counts: [pool[0].id: 4, pool[1].id: 4])
        source.didReact(pool[1], on: PostID("p"))
        let row = source.reactions(for: PostID("p"), filling: 8)
        #expect(row[0].emote == pool[1] && row[0].count == 5 && row[0].isMine)
        #expect(row[1].emote == pool[0] && !row[1].isMine)
        let other = try #require(EmoteCatalog.shared.emote(id: "noto:1f62e"))
        source.didReact(other, on: PostID("p"))
        #expect(source.reactions(for: PostID("p"), filling: 8).contains {
            $0.emote == other && $0.count == 1 && $0.isMine
        })
        let elsewhere = source.reactions(for: PostID("q"), filling: 8)
        #expect(elsewhere.allSatisfy { !$0.isMine }, "a reaction reached another post")
    }

    // MARK: - Reacting

    /// Up for a post: the pager held; a tap reacts ONCE, the page's way
    /// (`react`, the emote posted as a comment), and the rail closes, the
    /// pager let go.
    @Test func aTapReactsOnceThePagesWayAndTheRailCloses() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 760, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let source = Self.source(counts: [:])
            // The rule with `-economy` alone; one per viewer is the next test's.
            let rail = SnapReactionRail(
                host: screen, source: source, engine: .shared, recents: Self.recents(), togglesReactions: false
            )
            rail.reducesMotion = { true }
            var liked = 0
            rail.open(for: PostID("p"), from: .init(view: pressed)) { liked += 1 }
            #expect(rail.isOpen)
            #expect(screen.pagerScrollLock.holders.contains(.reactionRail), "the page can swipe under the rail")
            let overlay = try #require(rail.debugOverlay)
            let index = try #require(overlay.rail.items.firstIndex { !$0.isLike })
            let first = overlay.rail.items[index]
            overlay.rail.debugTap(index)
            overlay.rail.debugTap(index)
            #expect(liked == 0, "a reaction liked the post")
            #expect(screen.reactions == ["\(first.emote.insertionText)→p"], "the tap did not react exactly once")
            #expect(source.reactions(for: PostID("p"), filling: 8).contains { $0.emote == first.emote && $0.isMine })
            #expect(await settle { !rail.isOpen }, "the rail did not close after the reaction")
            // Let go once the rail's fade has ended.
            #expect(await settle { !screen.pagerScrollLock.holders.contains(.reactionRail) }, "the pager stays held")
        }
    }

    /// One per viewer (#3084, the default since #3095): a tap gives the emote and
    /// posts NO comment; on the next opening, a tap on it takes it back. Off
    /// the flag, the same tap posts the emote as a comment, as before.
    @Test func oneReactionPerViewerPostsNoCommentAndASecondTapTakesItBack() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 760, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let source = Self.source(counts: [:])
            let rail = SnapReactionRail(
                host: screen, source: source, engine: .shared, recents: Self.recents(), togglesReactions: true
            )
            rail.reducesMotion = { true }
            rail.open(for: PostID("p"), from: .init(view: pressed)) {}
            let overlay = try #require(rail.debugOverlay)
            let index = try #require(overlay.rail.items.firstIndex { !$0.isLike })
            let emote = overlay.rail.items[index].emote
            overlay.rail.debugTap(index)
            #expect(screen.reactions.isEmpty, "a reaction was posted as a comment")
            let given = source.reactions(for: PostID("p"), filling: 8)
            #expect(given.contains { $0.emote == emote && $0.isMine && $0.count == 1 })
            #expect(await settle { !rail.isOpen })

            rail.open(for: PostID("p"), from: .init(view: pressed)) {}
            let again = try #require(rail.debugOverlay)
            let mine = try #require(again.rail.items.firstIndex { $0.emote == emote })
            #expect(again.rail.items[mine].isMine, "the viewer's emote is not tinted on the next opening")
            again.rail.debugTap(mine)
            #expect(again.rail.items[mine].isMine == false && again.rail.items[mine].count == 0)
            let taken = source.reactions(for: PostID("p"), filling: 8)
            #expect(!taken.contains { $0.emote == emote && $0.isMine }, "it was not taken back")
            #expect(screen.reactions.isEmpty)
            #expect(await settle { !rail.isOpen })

            let before = SnapReactionRail(
                host: screen, source: Self.source(counts: [:]), engine: .shared, recents: Self.recents(),
                togglesReactions: false
            )
            before.reducesMotion = { true }
            before.open(for: PostID("p"), from: .init(view: pressed)) {}
            let old = try #require(before.debugOverlay)
            let first = try #require(old.rail.items.firstIndex { !$0.isLike })
            old.rail.debugTap(first)
            #expect(screen.reactions == ["\(old.rail.items[first].emote.insertionText)→p"], "off the flag, no comment")
            #expect(await settle { !before.isOpen })
        }
    }

    // MARK: - ❤️, the page's like

    /// The row (#3086): ❤️ first as the page's like — the like count and
    /// the viewer's like, the host's — then every counted emote, however
    /// many, then the fillers up to the panel's row; no other ❤️.
    @Test func theRowIsTheLikeThenEveryCountedEmoteThenTheFillers() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            screen.like = SnapReactionRail.LikeState(count: 1_240, liked: true)
            let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
            var counts: [String: Int] = [:]
            for (index, emote) in pool.prefix(12).enumerated() { counts[emote.id] = 50 - index }
            let rail = SnapReactionRail(
                host: screen, source: Self.source(counts: counts), engine: .shared, recents: Self.recents()
            )
            let columns = ReactionRailLayout.columns(availableWidth: 440 - 2 * ReactionRailLayout.screenMargin)
            let items = rail.items(for: PostID("p"), columns: columns)
            let like = try #require(items.first)
            #expect(like.isLike && like.emote.id == SnapQuickComment.heartID)
            #expect(like.count == 1_240 && like.isMine, "❤️ is not the page's like")
            #expect(items.count == 13, "not every counted emote: \(items.count)")
            #expect(items.dropFirst().map(\.count) == (0..<12).map { Optional(50 - $0) }, "not most counted first")
            #expect(items.dropFirst().allSatisfy { !$0.isLike && $0.emote.id != SnapQuickComment.heartID })
            let few = SnapReactionRail(
                host: screen, source: Self.source(counts: [pool[5].id: 3]), engine: .shared, recents: Self.recents()
            ).items(for: PostID("p"), columns: columns)
            #expect(few.count == columns, "the fillers do not complete the row")
            #expect(few[1].emote == pool[5] && few[1].count == 3)
            #expect(few.dropFirst(2).allSatisfy { $0.count == nil })
        }
    }

    /// A tap on ❤️ IS the like: the pressed ♥'s own tap, once — no comment
    /// posted — then ❤️ reads the page's like again (its count, its tint,
    /// VoiceOver's "Like") and the rail closes as after any reaction; and
    /// while it is up, ❤️ follows the post's like wherever it moves.
    @Test func aTapOnTheHeartIsThePagesLikeAndBothCountsMove() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 760, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let rail = SnapReactionRail(
                host: screen, source: Self.source(counts: [:]), engine: .shared, recents: Self.recents()
            )
            rail.reducesMotion = { true }
            var liked = 0
            rail.open(for: PostID("p"), from: .init(view: pressed)) {
                liked += 1
                screen.like = SnapReactionRail.LikeState(count: 15, liked: true)
            }
            let overlay = try #require(rail.debugOverlay)
            let index = try #require(overlay.rail.likeIndex)
            let slot = overlay.rail.debugSlot(index)
            #expect(slot.accessibilityLabel == "Like" && slot.accessibilityValue == "14")
            // The post's like moved elsewhere: ❤️ follows; another post's does not.
            screen.like = SnapReactionRail.LikeState(count: 20, liked: false)
            rail.likeChanged(on: PostID("q"))
            #expect(overlay.rail.debugCountText(index) == "14")
            rail.likeChanged(on: PostID("p"))
            #expect(overlay.rail.debugCountText(index) == "20")
            overlay.rail.debugTap(index)
            overlay.rail.debugTap(index)
            #expect(liked == 1, "the tap was not the page's like, once")
            #expect(screen.reactions.isEmpty, "the like was posted as a comment")
            #expect(overlay.rail.items[index].count == 15 && overlay.rail.items[index].isMine)
            #expect(slot.accessibilityValue == "15" && slot.accessibilityTraits.contains(.selected))
            #expect(await settle { !rail.isOpen }, "the like did not close the rail")
        }
    }

    // MARK: - The long presses

    /// The media page's ♥: a hold at the card actions' time that takes the
    /// finger (no like on the lift), VoiceOver's "Choose a reaction", and the rail for
    /// the page's post.
    @Test func theMediaPagesHeartHoldOpensTheRailForItsPost() async throws {
        try await hosting { window in
            let feed = makeFeed([model("m", media: true)], in: window)
            let chrome = SnapChromeView(frame: window.bounds)
            feed.view.addSubview(chrome)
            feed.applyColumnLayout(to: chrome, for: model("m", media: true))
            chrome.layoutIfNeeded()
            let group = try #require(SnapPageFooter.installed(in: chrome)?.actionGroup)
            let hold = group.debugLikeHold
            #expect(hold.isEnabled && hold.view === group.debugButton(.like))
            #expect(hold.minimumPressDuration == AppControl.Metrics.holdDuration)
            #expect(hold.cancelsTouchesInView, "the lift after the hold still likes")
            let like = try #require(group.actionElements.first { $0.action == .like })
            #expect(like.accessibilityCustomActions?.map(\.name) == ["Choose a reaction"])
            #expect(group.likeHoldFinger === hold, "the hold's finger is not the one the panel follows")
            var actions: [SnapAuthorLineActions.Action] = []
            let page = group.onAction
            group.onAction = { action in
                actions.append(action)
                page?(action)
            }
            feed.reactionRail.reducesMotion = { true }
            let strip = chrome.mediaPageBar.alpha
            group.onLikeHold?()
            #expect(feed.reactionRail.isOpen)
            #expect(feed.reactionRail.debugOpenings == [PostID("m")])
            // Right over the author's row, which stays; the caption gives way
            // (#3215).
            let overlay = try #require(feed.reactionRail.debugOverlay)
            overlay.debugSettle()
            let line = chrome.actionColumn.authorLine
            #expect(line.alpha == 1 && chrome.captionLabel.alpha == 0 && chrome.mediaPageBar.alpha == strip)
            // The ♥ is in the bubble, and the rest of the post's interface dims
            // (#3216); the strip's own opacity is not touched.
            let lineActions = try #require(line.actions)
            let shown = SnapAuthorLineActions.Action.allCases.map { lineActions.debugButton($0)?.alpha ?? 0 }
            #expect(shown[0] == 0 && shown.dropFirst().allSatisfy { abs($0 - 0.35) < 0.001 })
            #expect(chrome.mediaPageBar.layer.mask != nil && abs(chrome.subtitleView.alpha - 0.35) < 0.001)
            #expect(abs(chrome.commentTicker.alpha - 0.35 * SnapBandRest.restingOpacity) < 0.001)
            let row = line.convert(line.bounds, to: nil)
            let placed = try #require(overlay.debugPlacement)
            #expect(abs(row.minY - placed.rail.maxY - RailPlacement.gap) < 0.01, "the rail is not over the ♥'s row")
            #expect(placed.direction == .up)
            // ❤️: the post's like count, and its tap the author line's ♥'s.
            let heart = try #require(overlay.rail.likeIndex)
            #expect(overlay.rail.items[heart].count == 3 && !overlay.rail.items[heart].isMine)
            // Its tap closes the rail by itself, and the ♥ is the last one back: a
            // picture of it lands first, and it shows once that is still.
            overlay.rail.debugTap(heart)
            #expect(actions == [.like], "the rail's ❤️ is not the page's ♥")
            #expect(await settle { !feed.reactionRail.isOpen })
            #expect(await settle { chrome.captionLabel.alpha == 1 }, "the caption did not come back")
            let shares = { SnapAuthorLineActions.Action.allCases.map { lineActions.debugButton($0)?.alpha ?? -1 } }
            #expect(await settle { shares() == [1, 1, 1] }, "♥, ☆ and ↗ came back at \(shares())")
            #expect(chrome.mediaPageBar.layer.mask == nil && chrome.subtitleView.alpha == 1)
            #expect(abs(chrome.commentTicker.alpha - SnapBandRest.restingOpacity) < 0.001, "the band did not come back")
        }
    }

    /// The text page's card ♥: the chip's hold opens the rail for its post.
    @Test func theTextPagesCardHoldOpensTheRailForItsPost() async throws {
        try await hosting { window in
            let feed = makeFeed([model("t", media: false)], in: window)
            let cell = TextPageCardCell(frame: CGRect(x: 16, y: 500, width: 408, height: 200))
            let post = GalleryPost(
                id: PostID("t"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "words",
                publishedAtMS: 0, authorID: ProfileID("a"), authorName: "A", authorHandle: "a",
                reactionCount: 3, commentCount: 2
            )
            cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
            feed.captionCard(for: PostID("t")).bind(cell.card)
            feed.view.addSubview(cell)
            cell.layoutIfNeeded()
            let hold = try #require(cell.card.onLikeHold, "the card's ♥ has no long press")
            #expect(cell.card.likeHoldFinger is UILongPressGestureRecognizer, "the chip's finger is not handed over")
            var stakes: [Int] = []
            cell.card.onStake = { stakes.append($0) }
            feed.reactionRail.reducesMotion = { true }
            hold()
            #expect(feed.reactionRail.debugOpenings == [PostID("t")])
            // Right over the row of actions, nothing of the card giving way
            // (#3215).
            let overlay = try #require(feed.reactionRail.debugOverlay)
            overlay.debugSettle()
            #expect(cell.card.actionRow.alpha == 1 && cell.card.alpha == 1 && cell.card.likeOpacity == 0)
            let row = cell.card.actionRow.convert(cell.card.actionRow.bounds, to: nil)
            let placed = try #require(overlay.debugPlacement)
            #expect(abs(row.minY - placed.rail.maxY - RailPlacement.gap) < 0.01, "the rail is not over the ♥'s row")
            // ❤️'s tap is the chip's: one stake of its amount.
            overlay.rail.debugTap(try #require(overlay.rail.likeIndex))
            #expect(stakes == [cell.card.stakeTapAmount], "the rail's ❤️ is not the card's ♥")
            #expect(await settle { !feed.reactionRail.isOpen })
        }
    }

    /// High on the page, the library opens down over the row: the card's own ♥
    /// and count are in the bubble meanwhile, and are back with the close, the
    /// count as it stands by then.
    @Test func theTextPagesHeartIsBackWithTheClose() async throws {
        try await hosting { window in
            let feed = makeFeed([model("t", media: false)], in: window)
            let cell = TextPageCardCell(frame: CGRect(x: 16, y: 80, width: 408, height: 200))
            var post = GalleryPost(
                id: PostID("t"), kind: .text, isRepost: false, thumbnailURL: nil, caption: "words",
                publishedAtMS: 0, authorID: ProfileID("a"), authorName: "A", authorHandle: "a",
                reactionCount: 3, commentCount: 2
            )
            cell.configure(with: post, imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher()))
            feed.captionCard(for: PostID("t")).bind(cell.card)
            feed.view.addSubview(cell)
            cell.layoutIfNeeded()
            let hold = try #require(cell.card.onLikeHold)
            hold()
            let overlay = try #require(feed.reactionRail.debugOverlay)
            #expect(overlay.debugPlacement?.direction == .down, "guard: it opens down")
            #expect(cell.card.likeOpacity == 0, "two ♥")
            overlay.expand()
            overlay.debugSettle()
            post.reactionCount = 4
            cell.card.updateCounts(from: post)
            #expect(cell.card.likeOpacity == 0, "a new count brought it back")
            overlay.dismiss()
            overlay.debugSettle()
            #expect(cell.card.likeOpacity == 1 && !feed.reactionRail.isOpen, "the ♥ did not come back")
            #expect((cell.card.likeHoldSource as? AppIconButton)?.content.count == 4)
        }
    }

    // MARK: - The full panel (#3078)

    /// The rail offers the panel — the arrow, the drag — and the panel's
    /// first row is the rail's row (#3086): the same emotes in the same
    /// order, ❤️ first.
    @Test func theRailOffersThePanelWithThePostsReactionsLeadingIt() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 760, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
            let source = Self.source(counts: [pool[2].id: 40, pool[5].id: 9])
            let rail = SnapReactionRail(host: screen, source: source, engine: .shared, recents: Self.recents())
            rail.reducesMotion = { true }
            rail.open(for: PostID("p"), from: .init(view: pressed)) {}
            let overlay = try #require(rail.debugOverlay)
            #expect(overlay.showsExpandButton && !overlay.debugArrow.isHidden, "no arrow, no drag")
            let row = overlay.leadingRow()
            #expect(row == overlay.rail.items, "the panel's first row is not the rail's")
            #expect(row.first?.isLike == true && row.filter(\.isLike).count == 1, "❤️ does not lead the row, once")
            let columns = overlay.rail.layout.slotCount
            let reactions = source.reactions(for: PostID("p"), filling: columns - 1)
            #expect(Array(row.dropFirst()) == reactions, "the post's reactions are not the row's, in order")
            #expect(reactions.first?.emote == pool[2] && reactions.first?.count == 40)
            rail.close(animated: false)
            #expect(await settle { !rail.isOpen })
        }
    }

    /// A tap in the panel reacts ONCE, the page's way, lands in the viewer's
    /// recents, and closes; the pager let go.
    @Test func aTapInThePanelReactsOnceThePagesWay() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 300, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let recents = Self.recents()
            let source = Self.source(counts: [:])
            let rail = SnapReactionRail(
                host: screen, source: source, engine: .shared, recents: recents, togglesReactions: false
            )
            rail.reducesMotion = { true }
            var liked = 0
            rail.open(for: PostID("p"), from: .init(view: pressed)) { liked += 1 }
            let overlay = try #require(rail.debugOverlay)
            overlay.expand()
            #expect(overlay.isExpanded)
            #expect(overlay.debugPanel != nil)
            // The panel's first section is the rail's row.
            let row = overlay.leadingRow()
            let index = try #require(row.indices.dropFirst(2).first { !row[$0].isLike })
            let picked = row[index].emote
            overlay.debugPick(at: IndexPath(item: index, section: 0))
            overlay.debugPick(at: IndexPath(item: index + 1, section: 0))
            #expect(screen.reactions == ["\(picked.insertionText)→p"], "the panel did not react exactly once")
            #expect(liked == 0, "a reaction in the panel liked the post")
            #expect(recents.ids.first == picked.id, "the pick is not among the viewer's recents")
            #expect(await settle { !rail.isOpen }, "the panel did not close after the reaction")
            #expect(await settle { !screen.pagerScrollLock.holders.contains(.reactionRail) }, "the pager stays held")
        }
    }

    /// ❤️ in the panel is the page's like too: the pressed ♥'s own tap,
    /// once, no comment, no recent; then the close.
    @Test func theHeartInThePanelIsThePagesLike() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 300, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let recents = Self.recents()
            let rail = SnapReactionRail(
                host: screen, source: Self.source(counts: [:]), engine: .shared, recents: recents
            )
            rail.reducesMotion = { true }
            var liked = 0
            rail.open(for: PostID("p"), from: .init(view: pressed)) {
                liked += 1
                screen.like = SnapReactionRail.LikeState(count: 15, liked: true)
            }
            let overlay = try #require(rail.debugOverlay)
            overlay.expand()
            let index = try #require(overlay.rail.likeIndex)
            overlay.debugPick(at: IndexPath(item: index, section: 0))
            #expect(liked == 1 && screen.reactions.isEmpty, "❤️ in the panel is not the page's like")
            #expect(recents.ids.first != SnapQuickComment.heartID, "the like was kept as a recent")
            #expect(overlay.rail.items[index].count == 15 && overlay.rail.items[index].isMine)
            #expect(await settle { !rail.isOpen }, "the like did not close the panel")
        }
    }
}
