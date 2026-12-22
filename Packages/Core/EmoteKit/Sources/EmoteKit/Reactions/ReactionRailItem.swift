import Foundation

/// One slot of the reaction rail (#3077): an emote, how many times the post
/// was given it, and whether the viewer gave it.
///
/// The rail draws what it is handed: which emotes, their order and their
/// counts are the host's (`PostReactionSource` in Feed), so a real source of
/// per-emote reactions replaces today's simulated one without touching it.
///
/// **The like** (`isLike`, the owner, 2026-12-21: « le cœur doit être
/// partout, c'est une emote dans la liste des emotes et à la fois l'icône de
/// like sur la page »): ❤️ in the rail IS the page's ♥ — its count the post's
/// like count, its tint the viewer's like, its tap the page's like (the
/// host's), VoiceOver's "Like". It stands in the slot over the pressed ♥,
/// at the tail (`ReactionRailPlacement.place(_:pinningASlotOver:in:safeTop:)`).
public struct ReactionRailItem: Hashable, Sendable {
    public let emote: Emote
    /// The count shown under the emote, compact ("1.2K"); nil shows none — a
    /// recent or default emote filling a free slot.
    public var count: Int?
    /// The viewer gave this emote to the post: the reacted tint behind it.
    /// The like's: the viewer likes the post.
    public var isMine: Bool
    /// The page's like rather than a reaction.
    public let isLike: Bool

    public init(emote: Emote, count: Int?, isMine: Bool = false, isLike: Bool = false) {
        self.emote = emote
        self.count = count
        self.isMine = isMine
        self.isLike = isLike
    }

    /// The count after one more reaction: one more, the viewer's. The like's
    /// too, at once, as the page's ♥ answers its tap — a like adds one, there
    /// is no unlike — until the host says what its like made of it.
    public func reacted() -> ReactionRailItem {
        ReactionRailItem(emote: emote, count: (count ?? 0) + 1, isMine: true, isLike: isLike)
    }

    /// The like as the page's stands: its count and the viewer's like.
    public func liked(count: Int?, isMine: Bool) -> ReactionRailItem {
        ReactionRailItem(emote: emote, count: count, isMine: isMine, isLike: isLike)
    }
}
