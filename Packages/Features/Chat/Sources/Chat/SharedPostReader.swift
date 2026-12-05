import CoreModels
import MediaPlayback
import PostGrid
import UIKit

/// The app's full-screen reader for a post shared in a conversation (#2721),
/// injected: Feed owns the reader and the flight, Chat says where the bubble
/// is, and neither imports the other (the composition root wires it, as it
/// does Profile's `openFeedHero`).
///
/// The reader shows that post ALONE: no feed before or after it.
public struct SharedPostReader {
    /// The post as the app already holds it. Held, a media post flies from
    /// its bubble; not held yet, it slides in onto the reader's loading page
    /// (never a dead tap: nothing is awaited at the tap, #1862).
    public var heldPost: @MainActor (PostID) -> GalleryPost?
    /// Warms `ids` into what the app holds, so a tap finds them held. Called
    /// as each bubble is drawn; the app warms an id once.
    public var prewarm: @MainActor ([PostID]) -> Void
    /// The reader for that post alone, growing out of `origin`.
    public var openHero: @MainActor (PostID, UIViewController, SnapFeedHeroOrigin) -> Void
    /// The reader for that post alone, pushed sideways: a text post's page,
    /// or a media post not held yet. `isText` gives the slide its floor
    /// (#2723).
    public var push: @MainActor (_ postID: PostID, _ presenter: UIViewController, _ isText: Bool) -> Void
    /// The app's one video pool (#2742): a held video's bubble plays through
    /// it, muted, while it is the one nearest the middle, and the zoom
    /// carries that player. Nil: posters only, as before.
    public var videoPlayback: VideoPlaybackController?
    /// Whether a bubble may play on its own now: the viewer's Autoplay, the
    /// network, Low Power Mode — every grid's rule (#580, which Feed points
    /// at its playback policy).
    public var autoplays: @MainActor () -> Bool

    public init(
        heldPost: @escaping @MainActor (PostID) -> GalleryPost?,
        prewarm: @escaping @MainActor ([PostID]) -> Void,
        openHero: @escaping @MainActor (PostID, UIViewController, SnapFeedHeroOrigin) -> Void,
        push: @escaping @MainActor (_ postID: PostID, _ presenter: UIViewController, _ isText: Bool) -> Void,
        videoPlayback: VideoPlaybackController? = nil,
        autoplays: @escaping @MainActor () -> Bool = { GridVideoPlaybackCoordinator.allowsAutoplay() }
    ) {
        self.heldPost = heldPost
        self.prewarm = prewarm
        self.openHero = openHero
        self.push = push
        self.videoPlayback = videoPlayback
        self.autoplays = autoplays
    }
}
