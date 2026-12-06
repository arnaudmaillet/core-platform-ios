import Foundation

extension FeedViewModel {
    /// Both comment surfaces' content for one post, built together from a
    /// single comments fetch: the conveyor's micro-reactions and the subtitle
    /// zone's semantic cues. One comment rides exactly one surface (the
    /// builders partition by precedence).
    public nonisolated struct CommentStreams: Equatable, Sendable {
        public let reactions: [TickerCommentModel]
        public let subtitles: [SubtitleCue]
        /// Total top-level comments on the post — every loaded entry, before
        /// either surface's filters. Feeds the subtitle zone's count bubble.
        public let commentCount: Int
        /// True once a comments fetch actually completed for the post. This
        /// is the seam that separates "nothing known yet" (the pre-load
        /// default, where every surface stays blank) from "known to have
        /// zero comments" (where the chrome renders the comments empty
        /// state) — the two are otherwise indistinguishable, and the empty
        /// state must never flash while a load is still in flight. `.empty`
        /// is the only unloaded value by construction.
        public let isLoaded: Bool
        /// The stream when it is the page's ONE surface (#2759): every
        /// comment, reactions included — with few comments, the stream is
        /// what makes them all readable. Nil at init, the subtitles stand in.
        public let everyCue: [SubtitleCue]
        /// The viewer's own comment just posted (their emote, #2759): the
        /// surface on show plays it next.
        public let upNextID: String?

        public static let empty = CommentStreams(reactions: [], subtitles: [], commentCount: 0, isLoaded: false)

        public init(
            reactions: [TickerCommentModel], subtitles: [SubtitleCue], commentCount: Int, isLoaded: Bool = true,
            everyCue: [SubtitleCue]? = nil, upNextID: String? = nil
        ) {
            self.reactions = reactions
            self.subtitles = subtitles
            self.commentCount = commentCount
            self.isLoaded = isLoaded
            self.everyCue = everyCue ?? subtitles
            self.upNextID = upNextID
        }
    }
}
