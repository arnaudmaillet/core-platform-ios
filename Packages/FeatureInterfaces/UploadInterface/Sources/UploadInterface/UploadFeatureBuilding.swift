import CoreModels
import MediaPlayback
import UIKit

/// Entry point contract for the Upload feature (#2375): the screens behind
/// the tab bar's "+" menu — Camera, Upload Media and Text Post — and a
/// channel's "Share as a Post". The shell depends on this interface; the
/// composition root builds Upload's `UploadFeatureBuilder` behind it.
@MainActor
public protocol UploadFeatureBuilding {
    /// "Upload Media": photos and videos from the library, full screen.
    func makeMediaUploadViewController() -> UIViewController

    /// "Camera": a photograph or a video captured here, full screen.
    /// `soundtrack` is a sound chosen before the camera opened ("Use this
    /// sound" on a post), heard while filming and the sound of the post made
    /// (#3113).
    func makeCameraViewController(soundtrack: VideoSoundtrack?) -> UIViewController

    /// "Text Post": a post with no media, written on its own page.
    func makeTextPostViewController() -> UIViewController

    /// "Share as a Post" on a channel (#2216): the Text Post screen with
    /// `embed` attached.
    func makeShowcaseComposer(attaching embed: PostEmbed) -> UIViewController

    /// The card of the posts on their way, for the author's own profile
    /// (#3107).
    func makeOutgoingPostsCard() -> any OutgoingPostsCard

    // MARK: "Continue your post?" (#3106)

    /// The post left unfinished, if there is one: nobody is making it any
    /// more, and its author neither saved it nor threw it away.
    var unfinishedPost: UnfinishedPost? { get }
    /// Calls back when `unfinishedPost` may have changed, for as long as what
    /// is returned is kept.
    func observeUnfinishedPost(_ onChange: @escaping @MainActor () -> Void) -> AnyObject
    /// The flow, where the post stopped. It throws, in words for the author,
    /// when the post cannot be opened.
    func continueUnfinishedPost() async throws -> UIViewController
    /// Puts it with the drafts.
    func keepUnfinishedPost()
    /// Throws it away, with Undo in a toast over `source`.
    func discardUnfinishedPost(from source: UIViewController)
}

/// A post a crash, a kill or a route cut short, as the "+" menu offers it back.
public struct UnfinishedPost: Equatable, Sendable {
    /// "3 items", "1 video".
    public let itemsText: String
    /// What its author had written; empty when nothing.
    public let text: String

    public init(itemsText: String, text: String) {
        self.itemsText = itemsText
        self.text = text
    }
}
