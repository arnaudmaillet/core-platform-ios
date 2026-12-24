import CoreModels
import UIKit

/// A post on its way out, or one that did not go (#3107): what the shell and
/// the author's profile show of it.
public struct OutgoingPost: Equatable, Sendable, Identifiable {
    public enum Phase: Equatable, Sendable {
        /// The share done, 0 to 1. Zero while it waits its turn.
        case posting(Double)
        /// There is no network: it goes on by itself when there is.
        case waiting(Double)
        /// Why it did not go, in words for its author. It waits in the drafts.
        case failed(String)
    }

    public enum Kind: Equatable, Sendable { case media, text, voice }

    /// The draft's own identifier.
    public let id: String
    public let kind: Kind
    /// "3 items", "1 video".
    public let itemsText: String
    /// Its caption; empty when it has none.
    public let text: String
    /// A small JPEG of its cover, on this device; may not be drawn yet.
    public let coverURL: URL
    public let phase: Phase
    /// Whether taking it back still means it was not sent.
    public let canCancel: Bool
    /// Whether the same post, sent again, can go: not one that holds more than
    /// a post can, or a video too long to upload.
    public let canRetry: Bool

    public init(
        id: String, kind: Kind = .media, itemsText: String, text: String, coverURL: URL, phase: Phase,
        canCancel: Bool, canRetry: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.itemsText = itemsText
        self.text = text
        self.coverURL = coverURL
        self.phase = phase
        self.canCancel = canCancel
        self.canRetry = canRetry
    }
}

/// A post that has just gone out: what is said of it, and where it is opened
/// from (#3108).
public struct PublishedPost: Equatable, Sendable {
    public let id: PostID
    /// Its cover, already in the image pipeline; nil for words and a voice.
    public let coverURL: URL?
    /// Where it stands on the map, at its level; nil off the map.
    public let mapPoint: PostPlacePoint?
    /// Its author's first post ever, as far as is known when it lands.
    public let isFirst: Bool
    /// The post is up, but the copy its author asked for could not be kept in
    /// Photos.
    public let copyFailed: Bool

    public init(id: PostID, coverURL: URL?, mapPoint: PostPlacePoint?, isFirst: Bool, copyFailed: Bool) {
        self.id = id
        self.coverURL = coverURL
        self.mapPoint = mapPoint
        self.isFirst = isFirst
        self.copyFailed = copyFailed
    }
}

/// What there is to say about a post's publish.
public enum OutgoingPostOutcome: Equatable, Sendable {
    /// It was posted with no network, and waits for one.
    case waiting(id: String)
    /// It is out. Said once the viewer is back when it went out with the app
    /// away: the latest alone, or the first post ever if it is one of them.
    case published(PublishedPost)
    /// It is in the drafts, with the reason, and `retry(_:)` sends it again
    /// where that can help (`OutgoingPost.canRetry`).
    case failed(id: String)
    /// Taken back by its author: it is in the drafts.
    case cancelled(id: String)
}

/// The posts being published behind the app (#3107), and what can be asked of
/// them. Only the active profile's: another's is neither shown nor spoken of.
@MainActor
public protocol OutgoingPostsHandling: AnyObject {
    /// The ones on their way first, then the ones that failed.
    var posts: [OutgoingPost] { get }
    /// Calls back when `posts` changed, for as long as what is returned is kept.
    func observePosts(_ onChange: @escaping @MainActor () -> Void) -> AnyObject
    func observeOutcomes(_ onOutcome: @escaping @MainActor (OutgoingPostOutcome) -> Void) -> AnyObject
    /// Sends a failed post again, under the keys it first went out with: one
    /// that did land is answered, never made twice.
    func retry(_ id: String)
    /// Takes a post back before it is out: it goes to the drafts.
    func cancel(_ id: String)
}

/// The card at the top of the author's own posts (#3107): one row for each
/// outgoing post. Drawn by Upload, placed by the profile.
@MainActor
public protocol OutgoingPostsCard: UIView {
    /// What it needs at `width`; zero with nothing to show.
    func height(forWidth width: CGFloat) -> CGFloat
    /// Called when that height changed.
    var onHeightChange: (() -> Void)? { get set }
}
