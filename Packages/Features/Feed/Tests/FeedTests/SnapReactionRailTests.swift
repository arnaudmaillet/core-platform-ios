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
/// it shows the post's most used emotes with their counts, completed by the
/// viewer's recents and the default list; a tap reacts once, the page's way,
/// and the pager is held while it is up. Its ❤️ is the page's ♥ (the owner,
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

    /// The post's most used emotes, most counted first (ties keep the
    /// wheel's order), each with its count; no ❤️ — the page's ♥ is the like.
    @Test func theRailShowsThePostsMostUsedEmotesFirstWithTheirCounts() {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let counts = [
            pool[4].id: 900, pool[1].id: 30, pool[2].id: 30, pool[9].id: 1_200, SnapQuickComment.heartID: 5_000,
        ]
        var allCounted: [String: Int] = [:]
        for (index, emote) in pool.enumerated() { allCounted[emote.id] = 100 - index }
        let rail = Self.source(counts: counts).rail(for: PostID("p"))
        #expect(rail.prefix(4).map(\.emote.id) == [pool[9].id, pool[4].id, pool[1].id, pool[2].id])
        #expect(rail.prefix(4).map(\.count) == [1_200, 900, 30, 30])
        #expect(!rail.contains { $0.emote.id == SnapQuickComment.heartID }, "the ❤️ sits beside the ♥")
        let full = Self.source(counts: allCounted).rail(for: PostID("p"))
        #expect(full.count == ReactionRailLayout.maxEmotes, "more than seven, or fewer")
        #expect(full.map(\.emote.id) == pool.prefix(7).map(\.id))
    }

    /// Fewer than seven used: the viewer's recents, then the default list,
    /// with no count, each emote once.
    @Test func freeSlotsTakeTheRecentsThenTheDefaultsWithNoCount() {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let recent = "noto:1f62e"
        let rail = Self.source(counts: [pool[3].id: 8], recents: Self.recents([recent, pool[3].id]))
            .rail(for: PostID("p"))
        #expect(rail.count == ReactionRailLayout.maxEmotes)
        #expect(rail[0].emote.id == pool[3].id && rail[0].count == 8)
        #expect(rail[1].emote.id == recent && rail[1].count == nil, "the recent did not take the first free slot")
        #expect(Array(rail.dropFirst(2).map(\.emote.id)) == pool.filter { $0.id != pool[3].id }.prefix(5).map(\.id))
        #expect(Set(rail.map(\.emote.id)).count == rail.count, "an emote shows twice")
        #expect(rail.dropFirst().allSatisfy { $0.count == nil })
    }

    /// A reaction counts one more and wears the viewer's tint on the next
    /// opening; one given from the recents joins the counted ones.
    @Test func aReactionCountsOneMoreAndIsTheViewers() throws {
        let pool = SnapShortcutRailView.reactionPool().filter { $0.id != SnapQuickComment.heartID }
        let source = Self.source(counts: [pool[0].id: 4, pool[1].id: 4])
        source.didReact(pool[1], on: PostID("p"))
        let rail = source.rail(for: PostID("p"))
        #expect(rail[0].emote == pool[1] && rail[0].count == 5 && rail[0].isMine)
        #expect(rail[1].emote == pool[0] && !rail[1].isMine)
        let other = try #require(EmoteCatalog.shared.emote(id: "noto:1f62e"))
        source.didReact(other, on: PostID("p"))
        #expect(source.rail(for: PostID("p")).contains { $0.emote == other && $0.count == 1 && $0.isMine })
        #expect(source.rail(for: PostID("q")).allSatisfy { !$0.isMine }, "a reaction reached another post")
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
            let rail = SnapReactionRail(host: screen, source: source, engine: .shared, recents: Self.recents())
            rail.reducesMotion = { true }
            let held = ReactionRailOverlay.Source(view: pressed, lift: pressed.bounds, anchor: pressed.bounds)
            var liked = 0
            rail.open(for: PostID("p"), from: held) { liked += 1 }
            #expect(rail.isOpen)
            #expect(screen.pagerScrollLock.holders.contains(.reactionRail), "the page can swipe under the rail")
            let overlay = try #require(rail.debugOverlay)
            let index = try #require(overlay.rail.items.firstIndex { !$0.isLike })
            let first = overlay.rail.items[index]
            overlay.rail.debugTap(index)
            overlay.rail.debugTap(index)
            #expect(liked == 0, "a reaction liked the post")
            #expect(screen.reactions == ["\(first.emote.insertionText)→p"], "the tap did not react exactly once")
            #expect(source.rail(for: PostID("p")).contains { $0.emote == first.emote && $0.isMine })
            #expect(await settle { !rail.isOpen }, "the rail did not close after the reaction")
            // Let go once the rail's fade has ended.
            #expect(await settle { !screen.pagerScrollLock.holders.contains(.reactionRail) }, "the pager stays held")
        }
    }

    /// One per viewer (#3084, `-reaction-toggle`): a tap gives the emote and
    /// posts NO comment; on the next opening, a tap on it takes it back. Off
    /// the flag, the same tap posts the emote as a comment, as before.
    @Test func oneReactionPerViewerPostsNoCommentAndASecondTapTakesItBack() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            let pressed = UIView(frame: CGRect(x: 250, y: 760, width: 44, height: 44))
            screen.view.addSubview(pressed)
            let held = ReactionRailOverlay.Source(view: pressed, lift: pressed.bounds, anchor: pressed.bounds)
            let source = Self.source(counts: [:])
            let rail = SnapReactionRail(
                host: screen, source: source, engine: .shared, recents: Self.recents(), togglesReactions: true
            )
            rail.reducesMotion = { true }
            rail.open(for: PostID("p"), from: held) {}
            let overlay = try #require(rail.debugOverlay)
            let index = try #require(overlay.rail.items.firstIndex { !$0.isLike })
            let emote = overlay.rail.items[index].emote
            overlay.rail.debugTap(index)
            #expect(screen.reactions.isEmpty, "a reaction was posted as a comment")
            #expect(source.rail(for: PostID("p")).contains { $0.emote == emote && $0.isMine && $0.count == 1 })
            #expect(await settle { !rail.isOpen })

            rail.open(for: PostID("p"), from: held) {}
            let again = try #require(rail.debugOverlay)
            let mine = try #require(again.rail.items.firstIndex { $0.emote == emote })
            #expect(again.rail.items[mine].isMine, "the viewer's emote is not tinted on the next opening")
            again.rail.debugTap(mine)
            #expect(again.rail.items[mine].isMine == false && again.rail.items[mine].count == 0)
            #expect(!source.rail(for: PostID("p")).contains { $0.emote == emote && $0.isMine }, "it was not taken back")
            #expect(screen.reactions.isEmpty)
            #expect(await settle { !rail.isOpen })

            let before = SnapReactionRail(
                host: screen, source: Self.source(counts: [:]), engine: .shared, recents: Self.recents(),
                togglesReactions: false
            )
            before.reducesMotion = { true }
            before.open(for: PostID("p"), from: held) {}
            let old = try #require(before.debugOverlay)
            let first = try #require(old.rail.items.firstIndex { !$0.isLike })
            old.rail.debugTap(first)
            #expect(screen.reactions == ["\(old.rail.items[first].emote.insertionText)→p"], "off the flag, no comment")
            #expect(await settle { !before.isOpen })
        }
    }

    // MARK: - ❤️, the page's like

    /// ❤️ leads the rail's slots as the page's like — the like count and the
    /// viewer's like, the host's — with the post's six most used emotes; no
    /// other ❤️.
    @Test func theRailsHeartIsThePagesLikeBesideSixEmotes() async throws {
        try await hosting { window in
            let screen = Screen()
            window.rootViewController = screen
            screen.like = SnapReactionRail.LikeState(count: 1_240, liked: true)
            let rail = SnapReactionRail(
                host: screen, source: Self.source(counts: [:]), engine: .shared, recents: Self.recents()
            )
            let items = rail.items(for: PostID("p"))
            #expect(items.count == ReactionRailLayout.maxEmotes)
            let like = try #require(items.first)
            #expect(like.isLike && like.emote.id == SnapQuickComment.heartID)
            #expect(like.count == 1_240 && like.isMine, "❤️ is not the page's like")
            #expect(items.dropFirst().allSatisfy { !$0.isLike && $0.emote.id != SnapQuickComment.heartID })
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
            let held = ReactionRailOverlay.Source(view: pressed, lift: pressed.bounds, anchor: pressed.bounds)
            var liked = 0
            rail.open(for: PostID("p"), from: held) {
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
    /// finger (no like on the lift), VoiceOver's "React", and the rail for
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
            #expect(like.accessibilityCustomActions?.map(\.name) == ["React"])
            #expect(group.likeHoldFinger === hold, "the hold's finger is not the one the panel follows")
            var actions: [SnapAuthorLineActions.Action] = []
            let page = group.onAction
            group.onAction = { action in
                actions.append(action)
                page?(action)
            }
            feed.reactionRail.reducesMotion = { true }
            group.onLikeHold?()
            #expect(feed.reactionRail.isOpen)
            #expect(feed.reactionRail.debugOpenings == [PostID("m")])
            // ❤️: the post's like count, and its tap the author line's ♥'s.
            let overlay = try #require(feed.reactionRail.debugOverlay)
            let heart = try #require(overlay.rail.likeIndex)
            #expect(overlay.rail.items[heart].count == 3 && !overlay.rail.items[heart].isMine)
            overlay.rail.debugTap(heart)
            #expect(actions == [.like], "the rail's ❤️ is not the page's ♥")
            feed.reactionRail.close(animated: false)
            #expect(await settle { !feed.reactionRail.isOpen })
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
            try #require(feed.textCaptionCard(for: PostID("t"))).bind(cell.card)
            feed.view.addSubview(cell)
            cell.layoutIfNeeded()
            let hold = try #require(cell.card.onLikeHold, "the card's ♥ has no long press")
            #expect(cell.card.likeHoldFinger is UILongPressGestureRecognizer, "the chip's finger is not handed over")
            var stakes: [Int] = []
            cell.card.onStake = { stakes.append($0) }
            feed.reactionRail.reducesMotion = { true }
            hold()
            #expect(feed.reactionRail.debugOpenings == [PostID("t")])
            // ❤️'s tap is the chip's: one stake of its amount.
            let overlay = try #require(feed.reactionRail.debugOverlay)
            overlay.rail.debugTap(try #require(overlay.rail.likeIndex))
            #expect(stakes == [cell.card.stakeTapAmount], "the rail's ❤️ is not the card's ♥")
            feed.reactionRail.close(animated: false)
            #expect(await settle { !feed.reactionRail.isOpen })
        }
    }

    // MARK: - The full panel (#3078)

    /// The rail offers the panel — the chevron, the pull — and the panel's
    /// first section is the post's reactions, a row of them, the rail's
    /// seven leading in the same order, ❤️ in its place among them.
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
            rail.open(for: PostID("p"), from: ReactionRailOverlay.Source(
                view: pressed, lift: pressed.bounds, anchor: pressed.bounds
            )) {}
            let overlay = try #require(rail.debugOverlay)
            #expect(overlay.showsExpandButton && overlay.rail.debugExpandShown, "no chevron, no pull")
            let row = overlay.leadingRow(limit: 8)
            #expect(Array(row.prefix(7)) == overlay.rail.items, "the rail's emotes do not lead the panel")
            #expect(row.count == 8 && row.filter(\.isLike).count == 1, "❤️ is not in the panel's row, once")
            let reactions = source.reactions(for: PostID("p"), limit: 7)
            #expect(row.filter { !$0.isLike } == reactions, "the post's reactions are not the row's, in order")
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
            let rail = SnapReactionRail(host: screen, source: source, engine: .shared, recents: recents)
            rail.reducesMotion = { true }
            var liked = 0
            rail.open(for: PostID("p"), from: ReactionRailOverlay.Source(
                view: pressed, lift: pressed.bounds, anchor: pressed.bounds
            )) { liked += 1 }
            let overlay = try #require(rail.debugOverlay)
            overlay.expand()
            #expect(overlay.isExpanded)
            #expect(overlay.debugPanel != nil)
            // The panel's first section is the rail's row, then the source's next.
            let row = overlay.leadingRow(limit: 8)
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
            rail.open(for: PostID("p"), from: ReactionRailOverlay.Source(
                view: pressed, lift: pressed.bounds, anchor: pressed.bounds
            )) {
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
