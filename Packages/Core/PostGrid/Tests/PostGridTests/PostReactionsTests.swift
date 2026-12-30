import CoreModels
import CoreStorage
import DesignSystem
import EmoteKit
import EntityStore
import MediaCore
import MediaCoreFixtures
import Testing
import UIKit
@testable import PostGrid

/// Up to three reactions per post (#3216): the one state every ♥ reads, given
/// through the one stake session — a tap, or the rail's draft sent once.
@MainActor
@Suite(.serialized)
struct PostReactionsTests {
    private static let heart = ViewerReactions.heartID
    private static let laugh = "noto:1f606"
    private static let fire = "noto:1f525"
    private let post = PostID("post-1")

    private struct Refused: Error {}

    /// The others' reactions, and what was sent.
    private final class Source: PostReactionSource {
        var others = [PostReactionsTests.laugh: 10, PostReactionsTests.fire: 5]
        var sent: [ViewerReactions] = []
        /// How many of the sends still to come are refused.
        var refusals = 0
        /// Answers held until the test lets them go.
        var holds = false

        func reactions(for post: PostID, by viewer: ViewerReactions, filling minimum: Int) -> [ReactionRailItem] {
            others.sorted { $0.value > $1.value }.compactMap { id, count in
                EmoteCatalog.shared.emote(id: id).map {
                    ReactionRailItem(emote: $0, count: count + viewer.times(id), times: viewer.times(id))
                }
            }
        }
        func othersCount(on post: PostID) -> Int { others.values.reduce(0, +) }
        func send(_ reactions: ViewerReactions, on post: PostID) async throws {
            sent.append(reactions)
            let refused = refusals > 0
            if refused { refusals -= 1 }
            while holds { await Task.yield() }
            if refused { throw Refused() }
        }
        func reactions(for post: PostID, filling minimum: Int) -> [ReactionRailItem] { [] }
        func didReact(_ emote: Emote, on post: PostID) {}
        func toggleReaction(_ emote: Emote, on post: PostID) -> Bool { false }
    }

    @MainActor private struct Fixture {
        let source = Source()
        let scope = StorageScope(owner: .member(account: "acct-1", profile: "prof-1"))
        let likes: ClassicLikeStore
        let outbox: LikeOutbox
        let reactions: PostReactions
        let entities = EntityStore()
        /// Moves the posts' counts with the viewer's likes, as in the app.
        let stakeLikes: WalletStakeLikes

        init(reachesServer: Bool = true) {
            let name = "post-reactions-\(UUID().uuidString)"
            let defaults = UserDefaults(suiteName: name)!
            defaults.removePersistentDomain(forName: name)
            outbox = LikeOutbox(defaults: defaults, key: ClassicLikeStore.outboxKey, scope: scope)
            likes = ClassicLikeStore(
                wallet: WalletStore(defaults: defaults, scope: scope), outbox: outbox,
                reachesServer: reachesServer, scope: scope, defaults: defaults
            )
            reactions = PostReactions(source: source, likes: likes, scope: scope)
            stakeLikes = WalletStakeLikes(wallet: likes, entities: entities, scope: scope)
        }

        func session() -> StakeSession { StakeSession(wallet: likes, reactions: reactions) }

        func cards() -> PostCardStaking {
            PostCardStaking(
                wallet: likes, reactions: reactions, entities: entities, saves: PostBookmarkStore(scope: StorageScope())
            )
        }
    }

    private func hosting(_ body: @MainActor (UIViewController) async throws -> Void) async rethrows {
        let screen = UIViewController()
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        window.rootViewController = screen
        window.isHidden = false
        window.layoutIfNeeded()
        defer {
            window.rootViewController = nil
            window.subviews.forEach { $0.removeFromSuperview() }
            window.isHidden = true
        }
        try await body(screen)
    }

    /// Looks until `condition` holds; whether it did.
    private func settle(until condition: () -> Bool) async -> Bool {
        for _ in 0..<2_000 {
            if condition() { return true }
            await Task.yield()
        }
        return condition()
    }

    private func row(likes: Int64, comments: Int64? = nil) -> PostGridListRowCell {
        let cell = PostGridListRowCell(frame: CGRect(x: 0, y: 0, width: 390, height: 300))
        cell.configure(
            with: GalleryPost(
                id: post, kind: .text, isRepost: false, thumbnailURL: nil, caption: "Words", publishedAtMS: 0,
                reactionCount: likes, commentCount: comments
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        cell.layoutIfNeeded()
        return cell
    }

    // MARK: - The tap

    /// ❤️, then everything taken back with the lighter haptic, then the same
    /// put back: the like in the likes, once.
    @Test func theTapGivesHeartTakesAllBackThenPutsTheSameBack() async {
        let fixture = Fixture()
        await hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = fixture.session()
            stakes.bind(control, to: post)
            @MainActor func tap() -> [Haptic] {
                HapticRecorder.recording { stakes.stake(.likes(1), on: post, from: control) }
            }
            #expect(tap() == [.commit])
            #expect(fixture.reactions.given(on: post) == .heart && fixture.likes.isLiked(post.rawValue))
            let three = ViewerReactions([Self.heart, Self.laugh, Self.laugh])
            stakes.draftReactions(three, on: post)
            stakes.sendReactions(on: post, from: control)
            #expect(tap() == [.takeBack])
            #expect(fixture.reactions.given(on: post) == .none && !fixture.likes.isLiked(post.rawValue))
            #expect(tap() == [.commit])
            #expect(fixture.reactions.given(on: post) == three && fixture.likes.isLiked(post.rawValue))
            #expect(fixture.outbox.batches.map(\.likes) == [1], "❤️ is one like")
            #expect(await settle { fixture.source.sent.count == 4 })
            #expect(fixture.source.sent == [.heart, three, .none, three])
        }
    }

    /// The rail's own change forgets what a tap took back.
    @Test func theRailsChangeForgetsWhatWasTakenBack() {
        let fixture = Fixture()
        let stakes = fixture.session(), source = UIView()
        stakes.draftReactions(ViewerReactions([Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: source)
        stakes.stake(.likes(1), on: post, from: source)
        #expect(fixture.reactions.given(on: post).isEmpty)
        stakes.draftReactions(ViewerReactions([Self.fire]), on: post)
        stakes.draftReactions(.none, on: post)
        stakes.sendReactions(on: post, from: source)
        stakes.stake(.likes(1), on: post, from: source)
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.laugh]), "nothing was given meanwhile")
        stakes.draftReactions(ViewerReactions([Self.fire]), on: post)
        stakes.sendReactions(on: post, from: source)
        stakes.stake(.likes(1), on: post, from: source)
        stakes.stake(.likes(1), on: post, from: source)
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.fire]))
    }

    // MARK: - The draft

    /// Every surface shows it at once; it is sent once, and only when changed.
    @Test func aDraftShowsEverywhereAndIsSentOnce() async {
        let fixture = Fixture()
        let page = fixture.session(), other = fixture.session()
        let mine = RecordingControl(), theirs = RecordingControl()
        page.bind(mine, to: post)
        other.bind(theirs, to: post)
        page.draftReactions(ViewerReactions([Self.laugh]), on: post)
        page.draftReactions(ViewerReactions([Self.laugh, Self.heart]), on: post)
        #expect(mine.reactions == ViewerReactions([Self.laugh, Self.heart]) && theirs.reactions == mine.reactions)
        #expect(mine.besideLikes == 17 && !fixture.likes.isLiked(post.rawValue))
        page.sendReactions(on: post, from: mine)
        page.sendReactions(on: post, from: mine)
        #expect(fixture.likes.isLiked(post.rawValue) && mine.besideLikes == 16, "the like counts ❤️ now")
        #expect(await settle { !fixture.source.sent.isEmpty })
        #expect(fixture.source.sent == [ViewerReactions([Self.laugh, Self.heart])])

        page.draftReactions(.none, on: post)
        page.draftReactions(ViewerReactions([Self.laugh, Self.heart]), on: post)
        page.sendReactions(on: post, from: mine)
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.source.sent.count == 1, "nothing changed, and it was sent")
    }

    /// Refused by the source: the button and the total as they were, said once;
    /// a refusal that comes after a later send changes nothing.
    @Test func aRefusalGivesBackWhatStoodBefore() async {
        let fixture = Fixture()
        let stakes = fixture.session(), source = UIView()
        var refused = 0
        fixture.reactions.onRefused = { _ in refused += 1 }
        stakes.draftReactions(ViewerReactions([Self.laugh, Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: source)
        #expect(await settle { fixture.source.sent.count == 1 })
        let total = stakes.displayedCount(on: post, likes: 100)

        fixture.source.refusals = 1
        stakes.draftReactions(ViewerReactions([Self.fire]), on: post)
        stakes.sendReactions(on: post, from: source)
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.fire]), "not shown at once")
        #expect(await settle { refused == 1 })
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.laugh, Self.laugh]))
        #expect(stakes.displayedCount(on: post, likes: 100) == total)

        fixture.source.refusals = 1
        fixture.source.holds = true
        stakes.draftReactions(ViewerReactions([Self.fire]), on: post)
        stakes.sendReactions(on: post, from: source)
        #expect(await settle { fixture.source.sent.count == 3 })
        stakes.draftReactions(ViewerReactions([Self.heart, Self.fire]), on: post)
        stakes.sendReactions(on: post, from: source)
        fixture.source.holds = false
        #expect(await settle { fixture.source.sent.count == 4 })
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.heart, Self.fire]) && refused == 1)
    }

    /// The likes' own late refusal gives back the whole list, not ❤️ alone.
    @Test func aLikeRefusedLaterGivesBackTheWholeList() {
        let fixture = Fixture()
        let stakes = fixture.session(), source = UIView()
        stakes.draftReactions(ViewerReactions([Self.heart, Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: source)
        stakes.end()
        for batch in fixture.outbox.batches { fixture.outbox.complete(batch.idempotencyKey) }
        fixture.likes.settleCommittedStake(targetID: post.rawValue, asked: 1, spent: 0)
        #expect(fixture.reactions.given(on: post) == .none)
        #expect(stakes.besideLikes(on: post) == 15)
    }

    /// A like refused after emotes were added to it takes back ❤️ alone: they were
    /// another send's, and the source has them.
    @Test func aLikeRefusedLaterKeepsTheEmotesGivenSince() async {
        let fixture = Fixture()
        let stakes = fixture.session(), source = UIView()
        stakes.draftReactions(ViewerReactions([Self.heart]), on: post)
        stakes.sendReactions(on: post, from: source)
        stakes.draftReactions(ViewerReactions([Self.heart, Self.laugh, Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: source)
        #expect(await settle { fixture.source.sent.count == 2 })
        stakes.end()
        for batch in fixture.outbox.batches { fixture.outbox.complete(batch.idempotencyKey) }
        fixture.likes.settleCommittedStake(targetID: post.rawValue, asked: 1, spent: 0)
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.laugh, Self.laugh]))
        #expect(stakes.besideLikes(on: post) == 17)
    }

    /// A like given out of sight adds ❤️ to the emotes already there.
    @Test func aLikeGivenElsewhereKeepsTheEmotes() {
        let fixture = Fixture()
        let stakes = fixture.session()
        stakes.draftReactions(ViewerReactions([Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: UIView())
        _ = fixture.likes.stake(.likes(1), on: post.rawValue)
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.laugh, Self.heart]))
    }

    /// What one account took back is not put back by the next one's tap, on a page
    /// that outlives the change.
    @Test func anotherAccountsTapPutsBackNothing() async {
        let fixture = Fixture()
        await hosting { screen in
            let stakes = fixture.session()
            stakes.draftReactions(ViewerReactions([Self.laugh, Self.fire]), on: post)
            stakes.sendReactions(on: post, from: screen)
            stakes.tapReactions(on: post, from: screen) { true }
            #expect(fixture.reactions.given(on: post).isEmpty)
            fixture.scope.owner = .member(account: "acct-3", profile: "prof-3")
            stakes.tapReactions(on: post, from: screen) { true }
            #expect(fixture.reactions.given(on: post) == .heart)
        }
    }

    /// Where no like can be saved, a list with ❤️ in it is refused whole, and
    /// said; one without it is not the likes' to refuse.
    @Test func whereNoLikeCanBeSavedTheListIsRefusedWhole() async {
        let fixture = Fixture(reachesServer: false)
        await hosting { screen in
            let control = RecordingControl()
            screen.view.addSubview(control)
            let stakes = fixture.session()
            stakes.bind(control, to: post)
            stakes.draftReactions(ViewerReactions([Self.laugh, Self.heart]), on: post)
            control.calls.removeAll()
            stakes.sendReactions(on: post, from: control)
            #expect(control.calls.contains(.refusal) && control.reactions == ViewerReactions.none)
            #expect(fixture.reactions.given(on: post).isEmpty && fixture.source.sent.isEmpty)
            #expect(screen.view.subviews.contains { $0 is ToastView })
        }
    }

    /// A guest's emote, given as they sign in: their profile is named a moment after
    /// their account, and the emote is still there.
    @Test func whatIsGivenAsAnAccountArrivesOutlivesItsProfile() async {
        let fixture = Fixture()
        let stakes = fixture.session()
        fixture.scope.owner = .guest
        fixture.scope.owner = .member(account: "acct-4", profile: nil)
        stakes.draftReactions(ViewerReactions([Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: UIView())
        fixture.scope.owner = .member(account: "acct-4", profile: "prof-4")
        for _ in 0..<50 { await Task.yield() }
        #expect(fixture.reactions.given(on: post) == ViewerReactions([Self.laugh]))
    }

    /// Another account: nothing of the last one's.
    @Test func anotherAccountStartsFromNothing() async {
        let fixture = Fixture()
        let stakes = fixture.session()
        stakes.draftReactions(ViewerReactions([Self.laugh]), on: post)
        stakes.sendReactions(on: post, from: UIView())
        fixture.scope.owner = .member(account: "acct-2", profile: "prof-2")
        #expect(await settle { fixture.reactions.given(on: post).isEmpty })
    }

    // MARK: - The total

    /// The total is the rail's own sum, whatever the viewer gave, drafted or
    /// sent; no like count, no number.
    @Test func theTotalIsTheSumOfTheRailsCounts() {
        let fixture = Fixture()
        let stakes = fixture.session()
        fixture.entities.mergeCounts([post: PostCounts(likes: 100)], tier: .recent, freshness: .ifUnknown)
        func likes() -> Int64 { fixture.entities.post(post)?.likeCount ?? -1 }
        func sum() -> Int64 {
            fixture.reactions.row(for: post, likes: likes(), columns: 8, catalog: .shared)
                .reduce(0) { $0 + Int64($1.count ?? 0) }
        }
        #expect(stakes.displayedCount(on: post, likes: likes()) == 115 && sum() == 115)
        for given in [[Self.heart], [Self.heart, Self.heart, Self.laugh], [Self.fire, Self.fire, Self.fire], []] {
            stakes.draftReactions(ViewerReactions(given), on: post)
            #expect(stakes.displayedCount(on: post, likes: likes()) == 115 + Int64(given.count))
            #expect(sum() == 115 + Int64(given.count), "drafted \(given)")
            stakes.sendReactions(on: post, from: UIView())
            #expect(stakes.displayedCount(on: post, likes: likes()) == 115 + Int64(given.count))
            #expect(sum() == 115 + Int64(given.count), "sent \(given)")
        }
        #expect(stakes.displayedCount(on: post, likes: nil) == nil)
    }

    /// The simulated source: a new post has none but the viewer's.
    @Test func aPostJustOutHasNoOthers() throws {
        let laugh = try #require(EmoteCatalog.shared.emote(id: Self.laugh))
        let defaults = try #require(UserDefaults(suiteName: "post-reactions-\(UUID().uuidString)"))
        let source = SimulatedPostReactions(
            catalog: .shared, recents: EmoteRecents(defaults: defaults), baseCount: { _, _ in 7 },
            isNew: { $0 == PostID("new") }
        )
        #expect(source.othersCount(on: post) == 7 * (ReactionPool.ids.count - 1), "every emote but ❤️")
        #expect(source.othersCount(on: PostID("new")) == 0)
        let row = source.reactions(for: PostID("new"), by: ViewerReactions([Self.laugh, Self.laugh]), filling: 4)
        #expect(row.first == ReactionRailItem(emote: laugh, count: 2, times: 2))
        #expect(row.dropFirst().allSatisfy { $0.count == nil } && row.count == 4)
    }

    // MARK: - The cards

    /// Two surfaces' cards: the same total and the same button, live; emotes in
    /// the ♥'s place, ❤️ alone the chip's own.
    @Test func everyCardDrawsTheSameButtonAndTotal() throws {
        let fixture = Fixture()
        let feed = fixture.cards(), profile = fixture.cards()
        let row = row(likes: 100), other = self.row(likes: 100)
        feed.bind(row, to: post)
        profile.bind(other, to: post)
        let tile = PostGridTileCell(frame: CGRect(x: 0, y: 0, width: 130, height: 130))
        tile.configure(
            with: GalleryPost(
                id: post, kind: .photo, isRepost: false, thumbnailURL: nil, caption: "", publishedAtMS: 0,
                reactionCount: 100
            ),
            imagePipeline: ImagePipeline(fetcher: PlaceholderImageFetcher())
        )
        profile.bindReadout(tile, to: post)
        #expect(row.debugReactionCount == 115 && other.debugReactionCount == 115 && tile.debugCounterText == "115")
        #expect(row.debugReactionsView == nil && !tile.debugIsStaked)

        let given = ViewerReactions([Self.laugh, Self.heart, Self.laugh])
        let stakes = fixture.session()
        stakes.draftReactions(given, on: post)
        for card in [row, other] {
            #expect(card.debugReactionCount == 118 && card.debugReactionsView?.reactions == given)
        }
        #expect(tile.debugCounterText == "118" && tile.debugIsStaked)
        stakes.sendReactions(on: post, from: row)
        #expect(row.debugReactionCount == 118 && other.debugReactionCount == 118 && tile.debugCounterText == "118")
        let copy = GalleryPost(
            id: post, kind: .text, isRepost: false, thumbnailURL: nil, caption: "", publishedAtMS: 0, reactionCount: 100
        )
        #expect(feed.drawnCopy(of: copy).reactionCount == 118 && feed.liveCopy(of: copy).reactionCount == 101)

        row.like()
        #expect(row.debugReactionCount == 115 && row.debugReactionsView == nil && other.debugReactionsView == nil)
        stakes.draftReactions(.heart, on: post)
        #expect(row.debugReactionsView == nil && row.debugReactionCount == 116, "❤️ once is the chip's own ♥")
    }

    /// Down to 320 pt, two and three emotes touch neither the count nor the
    /// comments' before them, however long; their double stands as they do.
    @Test(arguments: [320, 375, 440] as [CGFloat], [2, 3])
    func theGroupStandsClearOnACard(_ width: CGFloat, _ count: Int) throws {
        let fixture = Fixture(), cards = fixture.cards()
        let row = row(likes: 160_000, comments: 480_000)
        row.frame.size.width = width
        cards.bind(row, to: post)
        fixture.reactions.draft(ViewerReactions(Array([Self.laugh, Self.fire, Self.heart].prefix(count))), on: post)
        row.layoutIfNeeded()
        let button = try #require(row.likeHoldSource as? AppIconButton)
        button.layoutIfNeeded()
        let view = try #require(row.debugReactionsView), digits = try #require(button.titleLabel)
        #expect(view.bounds.width <= 44 && view.bounds.width >= 30)
        #expect(view.frame.maxX <= digits.convert(digits.bounds, to: button).minX - 0.9, "on the count")
        let comments = try #require(row.commentsAction.titleLabel)
        #expect(view.convert(view.bounds, to: row).minX >= comments.convert(comments.bounds, to: row).maxX + 4)
        #expect(row.bounds.contains(view.convert(view.bounds, to: row)))
        withExtendedLifetime(cards) {}
    }

    /// VoiceOver: "React", the total, what the viewer gave.
    @Test func theCardSaysWhatWasGiven() throws {
        let fixture = Fixture()
        fixture.source.others = [Self.laugh: 73_900]
        let row = row(likes: 100), cards = fixture.cards()
        cards.bind(row, to: post)
        let button = row.likeHoldSource
        #expect(button.accessibilityLabel == "React" && button.accessibilityValue == "74 thousand reactions")
        fixture.reactions.draft(ViewerReactions([Self.heart, Self.laugh, Self.laugh]), on: post)
        #expect(button.accessibilityValue == "74 thousand reactions, You reacted with ❤️ and 😆 twice")
        withExtendedLifetime(cards) {}
    }

    /// No reactions handed: a like is a like, its count the likes alone.
    @Test func withoutReactionsALikeIsALike() {
        let fixture = Fixture()
        let stakes = StakeSession(wallet: fixture.likes)
        #expect(stakes.displayedCount(on: post, likes: 100) == 100)
        let row = row(likes: 100)
        PostCardStaking(wallet: fixture.likes, saves: PostBookmarkStore(scope: StorageScope())).bind(row, to: post)
        #expect(row.debugReactionCount == 100 && row.likeHoldSource.accessibilityLabel == "Like")
    }
}
