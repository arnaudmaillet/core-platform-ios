/// What a post may hold: post.v1's own limits, which it checks when a post is
/// created and again when it is edited (#3134).
///
/// ⚠️ **ONE PLACE FOR THE APP, AND THE MOCK KEEPS ITS OWN COPY.** The mock's
/// numbers are read in the server's source (`MockPostRules`); a test compares
/// the two, so neither can move alone.
///
/// ⚠️ **NO LIMIT ON A CLIP'S LENGTH.** The server takes long clips among other
/// photos and videos instead (the owner, 2026-12-23,
/// arnaudmaillet/core-platform-backend#1017).
public enum PostLimits {
    /// Photos and videos in one post (the owner, 2026-12-23).
    public static let items = 10
    /// A caption's length, in Unicode scalars: an emoji can be several. A
    /// mention counts with its link (`MentionText`).
    public static let captionScalars = 2_200
    /// The people one caption can mention.
    public static let mentions = 20
}
