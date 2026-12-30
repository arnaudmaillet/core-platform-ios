import Foundation

/// One slot of the reaction rail (#3077): an emote, how many times the post
/// was given it, and whether the viewer gave it.
///
/// The rail draws what it is handed: which emotes, their order and their
/// counts are the host's (`PostReactionSource` in PostGrid), so a real source of
/// per-emote reactions replaces today's simulated one without touching it.
///
/// **The like** (`isLike`, the owner, 2026-12-21: « le cœur doit être
/// partout, c'est une emote dans la liste des emotes et à la fois l'icône de
/// like sur la page »): ❤️ in the rail IS the page's ♥ — its count the post's
/// like count, its tint the viewer's like, its tap the page's like (the
/// host's), VoiceOver's "Like". It leads the rail's row (#3086), and the
/// panel's first row, which is the same row.
public struct ReactionRailItem: Hashable, Sendable {
    public let emote: Emote
    /// The count shown under the emote, compact ("1.2K"); nil shows none — a
    /// recent or default emote filling a free slot.
    public var count: Int?
    /// How many times the viewer gave this emote to the post (#3216): the
    /// reacted tint behind it from one, the badge from two. The like's: the
    /// viewer likes the post.
    public var times: Int
    /// The viewer gave it.
    public var isMine: Bool { times > 0 }
    /// The page's like rather than a reaction.
    public let isLike: Bool

    public init(emote: Emote, count: Int?, isMine: Bool = false, isLike: Bool = false) {
        self.init(emote: emote, count: count, times: isMine ? 1 : 0, isLike: isLike)
    }

    /// `count` holds the viewer's own `times`.
    public init(emote: Emote, count: Int?, times: Int, isLike: Bool = false) {
        self.emote = emote
        self.count = count
        self.times = times
        self.isLike = isLike
    }

    /// The viewer having given it `times` (#3216): the others' reactions stay,
    /// theirs change. A free slot counts from their first, and is free again
    /// with none.
    public func given(_ times: Int) -> ReactionRailItem {
        let total = (count ?? 0) - self.times + times
        let shown: Int? = total > 0 || (isLike && count != nil) ? max(0, total) : nil
        return ReactionRailItem(emote: emote, count: shown, times: times, isLike: isLike)
    }

    /// The count after one more reaction: one more, the viewer's. The like's
    /// too, at once, as the page's ♥ answers its tap — a like adds one, there
    /// is no unlike — until the host says what its like made of it.
    public func reacted() -> ReactionRailItem {
        ReactionRailItem(emote: emote, count: (count ?? 0) + 1, isMine: true, isLike: isLike)
    }

    /// The count after the viewer's tap when a reaction is one per viewer
    /// (#3084, `-reaction-toggle`): given, one more and the tint; the
    /// viewer's already, taken back — one fewer, the tint gone. The like's
    /// too, at once, until the host says what its like made of it.
    public func toggled() -> ReactionRailItem {
        guard isMine else { return reacted() }
        let left = max(0, (count ?? 0) - 1)
        return ReactionRailItem(emote: emote, count: count == nil ? nil : left, isMine: false, isLike: isLike)
    }

    /// The like as the page's stands: its count, and how many times the viewer
    /// gave it (once, where a like is one per viewer).
    public func liked(count: Int?, times: Int) -> ReactionRailItem {
        ReactionRailItem(emote: emote, count: count, times: times, isLike: isLike)
    }
}
