/// How a post's content flies from where it is drawn (#2243; the only rule
/// since #2290) — through ONE hero whatever it is drawn as (#2988), the close
/// following the same flight (the owner, 2026-11-01: a screen closes the way
/// it opened). Reduce Motion alone keeps the native push (`HeroMotionPolicy`).
public enum PostListOpening: Equatable, Sendable {
    /// The content is the page's at both ends: a picture flies between its
    /// two ends, and a list ROW of words flies its live twin into the page's
    /// card (#2985) — the row's component at both ends, laid out alike.
    case flight
    /// The source's own look flies, its words laid out at another width than
    /// the page's — a tile of words, a shelf's text card (#2988): its twin
    /// (`ZoomTwinContent`) fades out through the window's ground before the
    /// page's words fade in. Never two texts at once.
    case twin

    /// What a post is drawn as.
    public enum Item: Equatable, Sendable {
        /// A vertical list's row (`PostGridListRowCell`, dressed `.row`).
        case listRow
        /// A media tile, or a tile of words (a mosaic's, a chunk's).
        case tile
        /// A horizontal shelf's card (Following, the PostShelf rails).
        case shelfCard
    }

    /// The opening for a post drawn as `item`; `hasMedia` is whether it has a
    /// picture to fly.
    ///
    /// A picture flies, and so does a list ROW of words: the page's card is
    /// that row's component on the same column (`TextPageCardCell`), so one
    /// live view lands on it (#2985). A tile of words and a shelf's text card
    /// fly their own twin (#2988).
    public static func opening(for item: Item, hasMedia: Bool) -> PostListOpening {
        hasMedia || item == .listRow ? .flight : .twin
    }
}
