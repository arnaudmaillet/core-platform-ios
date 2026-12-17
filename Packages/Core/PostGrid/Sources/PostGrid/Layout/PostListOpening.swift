/// How a post opens from where it is drawn (#2243; the only rule since #2290)
/// — the rule a close then follows (the owner, 2026-11-01: a screen closes
/// the way it opened).
public enum PostListOpening: Equatable, Sendable {
    /// The hero: a picture flies between its two ends, and a list ROW of
    /// words flies its live twin into the page's card (#2985) — the row's
    /// component at both ends.
    case flight
    /// The text window: a tile or a shelf's card grows into the page, and
    /// shrinks back.
    case window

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
    /// keep the window until #2988.
    public static func opening(for item: Item, hasMedia: Bool) -> PostListOpening {
        hasMedia || item == .listRow ? .flight : .window
    }
}
