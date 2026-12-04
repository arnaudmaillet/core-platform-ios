/// What the post a feed opens on will show: the page its screen is about to
/// become, told by a caller that knows before the post is loaded (#2723).
///
/// A map marker knows from its face, a list row from the post it draws, and a
/// notification from its still (none means a text post). The feed reads it
/// only while it has no pages, to choose the floor it slides in on.
public enum SnapFeedOpeningPage: Equatable, Sendable {
    /// A text post: the words, its card and its thread, on the system ground.
    case text
    /// A photograph or a clip, full screen on black.
    case media
}
