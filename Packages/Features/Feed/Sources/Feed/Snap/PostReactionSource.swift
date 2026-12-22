import CoreModels
import EmoteKit

/// The reaction rail's data (#3077): what a post's rail shows, and a
/// reaction given. ONE small type in front of the source (the epic, the
/// owner 2026-12-21), so a real source — a post's per-emote counts, the
/// viewer's own reactions, adding one — replaces today's simulation without
/// touching the rail.
@MainActor
protocol PostReactionSource: AnyObject {
    /// `post`'s reactions: its most used emotes, most counted first, then
    /// the free places filled; `limit` at most. The rail shows the first
    /// seven, the full panel's first section a row (#3078): the same order,
    /// so the rail's emotes lead the panel's.
    func reactions(for post: PostID, limit: Int) -> [ReactionRailItem]
    /// The viewer gave `emote` to `post`.
    func didReact(_ emote: Emote, on post: PostID)
    /// One reaction per emote per viewer (#3084, `-reaction-toggle`): the
    /// viewer's tap on `emote` gives it to `post`, or takes it back when they
    /// gave it already. Whether they hold it now.
    @discardableResult
    func toggleReaction(_ emote: Emote, on post: PostID) -> Bool
}

extension PostReactionSource {
    /// The rail for `post`: at most `ReactionRailLayout.maxEmotes`.
    func rail(for post: PostID) -> [ReactionRailItem] {
        reactions(for: post, limit: ReactionRailLayout.maxEmotes)
    }
}

/// The rail's data SIMULATED (the owner, 2026-12-21: « Continue à simuler
/// les réactions et les compteurs »): a reaction is still the emote posted as
/// a comment (`FeedViewModel.react`), and nothing counts per emote yet.
///
/// - **The counts** are `FakeEmoteCounts`' on the reaction pool
///   (`SnapShortcutRailView.reactionPool`), the quick composer's emotes,
///   without ❤️ — the rail's ❤️ is the page's like, not a reaction
///   (`SnapReactionRail`, the owner 2026-12-21) — plus what the viewer
///   gave this session.
/// - **The order**: most counted first; ties keep the pool's order
///   (`SnapQuickComment.ordered`).
/// - **Fewer than seven counted**: the viewer's recents (`EmoteRecents`),
///   then the pool's own order, with no count.
/// - **The viewer's own** wear the reacted tint, for the page's life: one
///   more on the count each time — or, one per viewer (#3084,
///   `toggleReaction`), one more while they hold it, none once taken back.
@MainActor
final class SimulatedPostReactions: PostReactionSource {
    private let catalog: EmoteCatalog
    private let recents: EmoteRecents
    private let baseCount: (Emote, PostID) -> Int
    /// What the viewer gave, per post: an emote's id and how many times, in
    /// the order first given.
    private var given: [PostID: [(id: String, times: Int)]] = [:]

    init(
        catalog: EmoteCatalog, recents: EmoteRecents,
        baseCount: @escaping (Emote, PostID) -> Int = { FakeEmoteCounts.count(for: $0, on: $1) }
    ) {
        self.catalog = catalog
        self.recents = recents
        self.baseCount = baseCount
    }

    /// The pool the rail counts and falls back on: the wheel's order, no ❤️.
    var pool: [Emote] {
        SnapShortcutRailView.reactionPool(in: catalog).filter { $0.id != SnapQuickComment.heartID }
    }

    func reactions(for post: PostID, limit: Int) -> [ReactionRailItem] {
        let pool = self.pool
        let mine = given[post] ?? []
        let poolIDs = Set(pool.map(\.id))
        // The pool's counted emotes, then the viewer's others, in the order given.
        let candidates = pool + mine.compactMap { entry in
            poolIDs.contains(entry.id) ? nil : catalog.emote(id: entry.id)
        }
        func count(of emote: Emote) -> Int {
            let base = poolIDs.contains(emote.id) ? baseCount(emote, post) : 0
            return base + (mine.first { $0.id == emote.id }?.times ?? 0)
        }
        let counted = SnapQuickComment.ordered(candidates.filter { count(of: $0) > 0 }, by: count(of:))
        var items = counted.prefix(limit).map { emote in
            ReactionRailItem(emote: emote, count: count(of: emote), isMine: mine.contains { $0.id == emote.id })
        }
        var shown = Set(items.map(\.emote.id))
        let fillers = recents.emotes(in: catalog) + pool
        for emote in fillers where items.count < limit && emote.id != SnapQuickComment.heartID {
            guard shown.insert(emote.id).inserted else { continue }
            items.append(ReactionRailItem(emote: emote, count: nil))
        }
        return items
    }

    func didReact(_ emote: Emote, on post: PostID) {
        var mine = given[post] ?? []
        if let index = mine.firstIndex(where: { $0.id == emote.id }) {
            mine[index].times += 1
        } else {
            mine.append((emote.id, 1))
        }
        given[post] = mine
    }

    @discardableResult
    func toggleReaction(_ emote: Emote, on post: PostID) -> Bool {
        var mine = given[post] ?? []
        let holds = mine.contains { $0.id == emote.id }
        if holds {
            mine.removeAll { $0.id == emote.id }
        } else {
            mine.append((emote.id, 1))
        }
        given[post] = mine.isEmpty ? nil : mine
        return !holds
    }
}
