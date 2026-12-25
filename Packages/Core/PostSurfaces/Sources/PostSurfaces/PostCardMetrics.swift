/// The card's metric line, as the grid spells it: absent counts are `nil`, not
/// zero.
///
/// `PostMetricLabel` hides itself for a `nil` and renders a `0` — "absence,
/// not an asserted zero" — so carrying optionals all the way through is what
/// keeps a seeded page from claiming a post has no likes when nobody has said
/// how many it has.
///
/// The grid's own line, and what an opener hands to a page so its card counts
/// from the first frame (`PostDetailViewController.seedCaption`).
public struct PostCardMetrics: Equatable, Sendable {
    public let reactions: Int64?
    public let comments: Int64?

    public var isEmpty: Bool { reactions == nil && comments == nil }

    public init(reactions: Int64?, comments: Int64?) {
        self.reactions = reactions
        self.comments = comments
    }
}
