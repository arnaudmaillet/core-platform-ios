import CoreModels
import Foundation

/// One post as every screen sees it: its content and its counters. What the
/// VIEWER did to it (saved it, staked on it) is not here. Both are wiped on a
/// viewer change: whether a viewer may see the post at all is theirs
/// (`EntityStore`, #2152).
public struct PostEntity: Sendable, Equatable {
    public let id: PostID
    /// Nil while only the counters are known: a grid's tile or a realtime
    /// tick can name a post no screen has hydrated yet.
    public var post: Post?
    /// The post's like count: the server's, plus the points staked on it from
    /// this device since (`EntityStore.addLikes`).
    public var likeCount: Int64?
    /// The post's comment count (#3253): the server's, plus the viewer's own
    /// since (`EntityStore.addComments`).
    public var commentCount: Int64?
    /// How many shared it (#3253), the same way.
    public var shareCount: Int64?
    /// The caption its author gave it here, this session (#3109); nil for a
    /// post nobody edited. What a screen drawing its OWN copy of the post
    /// reads to know that copy is out of date.
    public internal(set) var captionEdit: CaptionEdit?
    /// What moderation imposes on it, for one of the viewer's own posts only
    /// (#3112, `OwnPostStandings`): nil on anyone else's, whatever its state.
    public internal(set) var standing: PostStanding?

    public init(id: PostID, post: Post? = nil, likeCount: Int64? = nil, commentCount: Int64? = nil) {
        self.id = id
        self.post = post
        self.likeCount = likeCount
        self.commentCount = commentCount
    }

}

/// A caption changed from this device (#3109).
public struct CaptionEdit: Sendable, Equatable {
    public let text: String
    /// Whether it outranks what a page brings.
    ///
    /// - True: the author's new words. A page fetched before the edit
    ///   landed, a list restored from the device, a repository's own copy all
    ///   still carry the old ones, and none of them may put them back.
    /// - False: the server refused, and `text` is what the post said before.
    ///   Screens put it back once; the next page they read is the truth.
    public let holds: Bool

    public init(text: String, holds: Bool) {
        self.text = text
        self.holds = holds
    }
}

/// One person as every screen sees it. Where the VIEWER stands with them is
/// not here (`EntityStore.relation(to:)`).
public struct ProfileEntity: Sendable, Equatable {
    public let id: ProfileID
    public var summary: AuthorSummary?

    public init(id: ProfileID, summary: AuthorSummary? = nil) {
        self.id = id
        self.summary = summary
    }
}

/// The counters a list read for one post.
public struct PostCounts: Sendable, Equatable {
    public var likes: Int64?
    public var comments: Int64?
    public var shares: Int64?

    public init(likes: Int64? = nil, comments: Int64? = nil, shares: Int64? = nil) {
        self.likes = likes
        self.comments = comments
        self.shares = shares
    }
}

/// How much a write's counters are worth against what the store holds.
public enum CountFreshness: Sendable {
    /// Read from the server just now: replaces what the store holds.
    case fresh
    /// From a copy that may be older than the store's (a page restored from
    /// the device, a projection a screen built earlier): fills a counter the
    /// store does not know, never replaces one it does.
    case ifUnknown
}

/// Which entities a write changed, for an observer of a whole kind.
public enum EntityChange<ID: Hashable & Sendable>: Sendable, Equatable {
    case some(Set<ID>)
    /// Every entity of the kind may have changed: a viewer change wiped the
    /// viewer's facts.
    case everything

    public func contains(_ id: ID) -> Bool {
        switch self {
        case .some(let ids): ids.contains(id)
        case .everything: true
        }
    }
}

/// Keeps an `EntityStore` observer registered for as long as it lives:
/// release it, or `cancel()`, and the handler is gone — and the entity it
/// pinned goes back to its tier.
public final class EntityObservation: Sendable {
    private let onCancel: @Sendable () -> Void
    private let cancelled = Flag()

    /// `onCancel` runs once, on `cancel()` or release. Public for the fakes
    /// a consumer's tests put behind `PostEntityReading` or
    /// `ProfileEntityReading` (#2377).
    public init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        guard cancelled.set() else { return }
        onCancel()
    }

    deinit { cancel() }
}
