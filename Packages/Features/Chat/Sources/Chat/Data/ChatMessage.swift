import CoreModels
import Foundation

/// One message in a thread. `isMine` drives left/right bubble alignment.
public struct ChatMessage: Equatable, Sendable, Identifiable {
    public let id: String
    public let senderID: ProfileID
    public let body: String
    public let createdAt: Date
    public let isMine: Bool
    /// The id of the message this one replies to, if any — chat.v1's
    /// `reply_to`. `nil` for a normal (non-threaded) message.
    public let replyToID: String?
    /// The photo or video a MEDIA message carries (#681); `body` is then its
    /// caption, often empty.
    public let media: ChatMedia?
    /// The post a shared-post message carries (#2718), as the server
    /// resolved it for the viewer: its preview, or unavailable. `body` is
    /// then empty; the sender's note is the next message.
    public let sharedPost: SharedPost?

    public init(
        id: String,
        senderID: ProfileID,
        body: String,
        createdAt: Date,
        isMine: Bool,
        replyToID: String? = nil,
        media: ChatMedia? = nil,
        sharedPost: SharedPost? = nil
    ) {
        self.id = id
        self.senderID = senderID
        self.body = body
        self.createdAt = createdAt
        self.isMine = isMine
        self.replyToID = replyToID
        self.media = media
        self.sharedPost = sharedPost
    }
}
