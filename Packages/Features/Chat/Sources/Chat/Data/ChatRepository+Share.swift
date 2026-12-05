import CoreModels
import CoreNetworking
import Foundation

/// Who a post is shared with (#2718).
public enum ChatShareRecipient: Hashable, Sendable {
    /// A person: their DM, opened first when there is none, as a first text
    /// message opens it.
    case profile(ProfileID)
    /// A conversation the viewer is in: a group, or a DM already open.
    case conversation(ConversationID)
}

/// One recipient's share (#2718): the conversation it landed in, or why it
/// didn't.
public struct ChatShareDelivery: Sendable {
    public let recipient: ChatShareRecipient
    public let result: Result<ConversationID, ChatError>

    public init(recipient: ChatShareRecipient, result: Result<ConversationID, ChatError>) {
        self.recipient = recipient
        self.result = result
    }
}

extension ChatProviding {
    /// Providers that share no posts (previews, fakes).
    public func share(_ post: SharedPost, note: String?, with recipients: [ChatShareRecipient]) async throws
        -> [ChatShareDelivery] {
        throw ChatError.refused(message: "posts can't be shared here")
    }
}

extension ChatRepository {
    /// Recipient after recipient, never at once: each conversation gets the
    /// post and then the note, so the note always reads right under it.
    public func share(_ post: SharedPost, note: String?, with recipients: [ChatShareRecipient]) async throws
        -> [ChatShareDelivery] {
        let viewer = try await resolveViewerProfileID(forWrite: "sharePost")
        let note = note?.trimmingCharacters(in: .whitespacesAndNewlines)
        var deliveries: [ChatShareDelivery] = []
        for recipient in recipients {
            do {
                let conversationID = try await conversation(for: recipient)
                _ = try await sendMessage(
                    body: "", media: nil, sharedPost: post, as: viewer, to: conversationID, replyingTo: nil,
                    idempotencyKey: IdempotencyKey.mint()
                )
                if let note, !note.isEmpty {
                    _ = try await sendMessage(
                        body: note, media: nil, as: viewer, to: conversationID, replyingTo: nil,
                        idempotencyKey: IdempotencyKey.mint()
                    )
                }
                deliveries.append(ChatShareDelivery(recipient: recipient, result: .success(conversationID)))
            } catch {
                let failure = error as? ChatError ?? .transport(message: error.localizedDescription)
                deliveries.append(ChatShareDelivery(recipient: recipient, result: .failure(failure)))
            }
        }
        return deliveries
    }

    private func conversation(for recipient: ChatShareRecipient) async throws -> ConversationID {
        switch recipient {
        case .conversation(let id): id
        case .profile(let profileID): try await openDirectConversation(with: profileID).id
        }
    }
}
