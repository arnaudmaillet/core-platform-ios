import EmoteKit

/// The emotes a post is reacted to with (#47, #3077): the ones its reactions
/// are counted on, and the quick composer's and the page's wheel's.
public enum ReactionPool {
    /// Reaction-shaped emotes only — "react", not "menu". Noto only (#2099),
    /// in ONE order, the same on every post (#2004, the owner 2026-11-01): the
    /// first three are the wheel's resting window. ❤️ is among them, the like's
    /// (`ViewerReactions.heartID`).
    public static let ids = [
        "noto:1f606", "noto:1f633", "noto:1f923",
        "noto:2764_fe0f", "noto:1f525", "noto:1f44f", "noto:1f60a", "noto:26a1",
        "noto:2b50", "noto:1f389", "noto:1f44d", "noto:2728", "noto:1f44b",
        "noto:1f440", "noto:1f451", "noto:1f3c6", "noto:1f388", "noto:1f382",
        "noto:1f602"
    ]

    /// `ids` resolved in `catalog`; an id it does not ship is left out.
    public static func emotes(in catalog: EmoteCatalog = .shared) -> [Emote] {
        ids.compactMap { catalog.emote(id: $0) }
    }

    /// `emotes` by count, the most counted first; ties (the zeros included)
    /// keep the pool's order — a stable sort.
    public static func ordered(_ emotes: [Emote], by count: (Emote) -> Int) -> [Emote] {
        emotes.enumerated()
            .map { (index: $0.offset, emote: $0.element, count: count($0.element)) }
            .sorted { $0.count != $1.count ? $0.count > $1.count : $0.index < $1.index }
            .map(\.emote)
    }
}
