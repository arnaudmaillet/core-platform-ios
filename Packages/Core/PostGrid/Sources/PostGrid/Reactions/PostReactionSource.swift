import CoreModels
import EmoteKit

/// A post's reactions (#3077): what its rail shows, and the viewer's sent. ONE
/// small type in front of the data (the epic, the owner 2026-12-21), so a real
/// source — a post's per-emote counts, the viewer's own, saving them —
/// replaces today's simulation without touching the rail nor the ♥.
///
/// ❤️ is not here: it is the post's like, counted with the likes
/// (`PostReactions`).
@MainActor
public protocol PostReactionSource: AnyObject {
    /// `post`'s reactions, `viewer`'s own among them (#3216): EVERY emote given
    /// at least once, most counted first — no limit, the rail's row scrolls
    /// (#3086) — then, while there are fewer than `minimum`, the free places
    /// filled with emotes no one gave yet, without a count. The rail's row and
    /// the library's first row (#3078) are this one list.
    func reactions(for post: PostID, by viewer: ViewerReactions, filling minimum: Int) -> [ReactionRailItem]
    /// How many reactions the OTHERS gave `post`, all emotes together: the sum
    /// of their counts in `reactions`.
    func othersCount(on post: PostID) -> Int
    /// The viewer's reactions to `post`, all of them, in the place of what they
    /// had given (#3216). Throws when they were not saved.
    func send(_ reactions: ViewerReactions, on post: PostID) async throws

    // While a like costs a point (`-economy`), a tap is a reaction of its own.

    /// `reactions` with what the viewer gave through `didReact` and
    /// `toggleReaction`.
    func reactions(for post: PostID, filling minimum: Int) -> [ReactionRailItem]
    /// The viewer gave `emote` to `post`.
    func didReact(_ emote: Emote, on post: PostID)
    /// One reaction per emote per viewer (#3084, `-reaction-toggle`): the
    /// viewer's tap on `emote` gives it to `post`, or takes it back when they
    /// gave it already. Whether they hold it now.
    @discardableResult
    func toggleReaction(_ emote: Emote, on post: PostID) -> Bool
}

/// The reactions SIMULATED (the owner, 2026-12-21: « Continue à simuler
/// les réactions et les compteurs »): nothing counts per emote yet, and what
/// the viewer gives is kept nowhere but in memory (`PostReactions`).
///
/// - **The counts** are `FakeEmoteCounts`' on the reaction pool
///   (`ReactionPool`), without ❤️ — the post's like, not a reaction here —
///   plus the viewer's own.
/// - **The order**: most counted first; ties keep the pool's order. Every
///   counted one, however many (#3086).
/// - **A post just out has none but the viewer's** (`isNew`).
/// - **Fewer counted than the row's places**: the viewer's recents
///   (`EmoteRecents`), then the pool's own order, with no count — as before
///   #3086 (the owner's answer).
@MainActor
public final class SimulatedPostReactions: PostReactionSource {
    private let catalog: EmoteCatalog
    private let recents: EmoteRecents
    private let baseCount: (Emote, PostID) -> Int
    private let isNew: (PostID) -> Bool
    /// Each post's others' sum, asked for by every card that shows it.
    private var sums: [PostID: Int] = [:]
    /// What the viewer gave tap by tap (`didReact`), per post: an emote's id
    /// and how many times, in the order first given.
    private var given: [PostID: [(id: String, times: Int)]] = [:]

    public init(
        catalog: EmoteCatalog, recents: EmoteRecents,
        baseCount: @escaping (Emote, PostID) -> Int = { FakeEmoteCounts.count(for: $0, on: $1) },
        isNew: @escaping (PostID) -> Bool = { _ in false }
    ) {
        self.isNew = isNew
        self.catalog = catalog
        self.recents = recents
        self.baseCount = baseCount
    }

    /// The pool the rail counts and falls back on, no ❤️.
    private lazy var pool = ReactionPool.emotes(in: catalog).filter { $0.id != ViewerReactions.heartID }

    public func reactions(
        for post: PostID, by viewer: ViewerReactions, filling minimum: Int
    ) -> [ReactionRailItem] {
        items(for: post, mine: viewer.without(ViewerReactions.heartID).byEmote, filling: minimum)
    }

    public func reactions(for post: PostID, filling minimum: Int) -> [ReactionRailItem] {
        items(for: post, mine: given[post] ?? [], filling: minimum)
    }

    public func othersCount(on post: PostID) -> Int {
        if isNew(post) { return 0 }
        if let known = sums[post] { return known }
        let sum = pool.reduce(0) { $0 + baseCount($1, post) }
        sums[post] = sum
        return sum
    }

    /// Simulated: always taken.
    public func send(_ reactions: ViewerReactions, on post: PostID) async throws {}

    private func items(
        for post: PostID, mine: [(id: String, times: Int)], filling minimum: Int
    ) -> [ReactionRailItem] {
        let poolIDs = Set(pool.map(\.id))
        let isEmpty = isNew(post)
        // The pool's counted emotes, then the viewer's others, in the order given.
        let candidates = pool + mine.compactMap { entry in
            poolIDs.contains(entry.id) ? nil : catalog.emote(id: entry.id)
        }
        func times(_ emote: Emote) -> Int { mine.first { $0.id == emote.id }?.times ?? 0 }
        func count(of emote: Emote) -> Int {
            (poolIDs.contains(emote.id) && !isEmpty ? baseCount(emote, post) : 0) + times(emote)
        }
        let counted = ReactionPool.ordered(candidates.filter { count(of: $0) > 0 }, by: count(of:))
        var items = counted.map { ReactionRailItem(emote: $0, count: count(of: $0), times: times($0)) }
        var shown = Set(items.map(\.emote.id))
        let fillers = recents.emotes(in: catalog) + pool
        for emote in fillers where items.count < minimum && emote.id != ViewerReactions.heartID {
            guard shown.insert(emote.id).inserted else { continue }
            items.append(ReactionRailItem(emote: emote, count: nil))
        }
        return items
    }

    public func didReact(_ emote: Emote, on post: PostID) {
        var mine = given[post] ?? []
        if let index = mine.firstIndex(where: { $0.id == emote.id }) {
            mine[index].times += 1
        } else {
            mine.append((emote.id, 1))
        }
        given[post] = mine
    }

    @discardableResult
    public func toggleReaction(_ emote: Emote, on post: PostID) -> Bool {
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
