import CoreModels

/// What a post's ☆ and ↗ count (#3253): the one answer a list's card, a text
/// post's page, the comments sheet and a full-screen post read, so the same
/// post shows the same numbers everywhere.
///
/// ⚠️ A STAND-IN until the server sends them (backend#1005, #3133): a number
/// stable per post (`FakeEmoteCounts`).
///
/// `othersLikes`: the post's likes but the viewer's own
/// (`StakeSession.othersLikes`). A stand-in told the whole count would appear,
/// by the thousand, under the viewer's first like of a post nobody liked.
public enum PostOutwardCounts {
    /// How many saved it, the viewer among them as soon as they do.
    public static func saves(of post: PostID, othersLikes: Int64?, isSaved: Bool) -> Int {
        standIn("save", on: post, othersLikes: othersLikes) + (isSaved ? 1 : 0)
    }

    /// How many shared it: the server's count when it sends one.
    public static func shares(of post: PostID, othersLikes: Int64?, real: Int64? = nil) -> Int {
        real.map { Int(clamping: $0) } ?? standIn("share", on: post, othersLikes: othersLikes)
    }

    /// Nobody else has liked it yet: a post just out (#3108), whose numbers
    /// start at 0, never a stand-in's thousands.
    private static func standIn(_ key: String, on post: PostID, othersLikes: Int64?) -> Int {
        othersLikes == 0 ? 0 : FakeEmoteCounts.count(key: key, on: post)
    }
}
