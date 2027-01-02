import CoreModels
import UIKit

/// The "On the map" choice of one post being made (#3102): a row that says
/// where others will see it, and the sheet it opens, with the real map in it.
/// The map owns both; the publish screen and the text composer show them, so
/// every kind of post is placed the same way.
@MainActor
public protocol PostPlaceChoosing: AnyObject {
    /// The choice as the row says it now.
    var choice: PostPlaceChoice { get }
    /// Told whenever `choice` changes: a draft keeps it.
    var onChange: ((PostPlaceChoice) -> Void)? { get set }
    /// The row, once per chooser. A tap opens the sheet over `host`.
    func makeRow(over host: UIViewController) -> UIView
    /// The same choice on one short line, for the line over a keyboard: the
    /// place alone, cut with "…" when it is long. In place of the row, never
    /// beside it.
    func makeCompactRow(over host: UIViewController) -> UIView
    /// Puts back what a draft kept; nil starts afresh, at the author's own
    /// default.
    func restore(_ choice: PostPlaceChoice?)
    /// The post's pictures changed: a place they gave follows them.
    func postDidChange()
    /// What the post is published with. From then on the place no longer
    /// follows the pictures or the device: a retry is the same post.
    func choiceToPublish() -> PostPlaceChoice
}

/// What the chooser asks of the post being made.
@MainActor
public struct PostPlaceSubject {
    /// The post's picture, for its face on the preview; nil for words or a
    /// voice, whose face is the words' glyph.
    public var picture: @MainActor () async -> UIImage?
    /// Where its pictures say they were taken, in the post's order.
    public var mediaPlace: @MainActor () -> PostPlace?

    public init(
        picture: @escaping @MainActor () async -> UIImage?, mediaPlace: @escaping @MainActor () -> PostPlace?
    ) {
        self.picture = picture
        self.mediaPlace = mediaPlace
    }

    /// Words, or a voice.
    public static let words = PostPlaceSubject(picture: { nil }, mediaPlace: { nil })
}

/// Makes the choosers, one per post.
@MainActor
public protocol PostPlaceChooserBuilding {
    /// `choice`: what the post's draft kept; nil starts at the author's own
    /// default.
    func makeChooser(for subject: PostPlaceSubject, startingAt choice: PostPlaceChoice?) -> any PostPlaceChoosing
    /// Where the device was last known to be, for a capture made now. Asks
    /// for nothing.
    var devicePlace: PostPlace? { get }
}
