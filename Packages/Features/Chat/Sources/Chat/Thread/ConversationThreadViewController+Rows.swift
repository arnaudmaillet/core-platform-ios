import ThreadKit
import UIKit

// What a message's row says beside its content: who signs it, its delivery
// beside the name, and where it stands in its run (#3029). Pure: from the
// message, never from a cell.
extension ConversationThreadViewController {
    /// Whether the viewer's message shows its delivery beside "You": a text,
    /// and a voice message — its bubble keeps its play button, no loader
    /// over it (the owner, 2026-11-07). A photo or a clip shows it on its
    /// picture (`ThreadMediaView`).
    nonisolated static func showsDeliveryBesideName(_ message: ConversationThreadMessage) -> Bool {
        message.isMine && (message.media == nil || message.media?.kind == .voice)
    }

    /// What delivery a row shows beside "You": a text's, sending or failed;
    /// a voice message's while sending only — its bubble says "Not sent.
    /// Tap to retry" itself.
    nonisolated static func deliveryBesideName(of message: ConversationThreadMessage) -> ConversationThreadDelivery? {
        guard showsDeliveryBesideName(message) else { return nil }
        if message.media?.kind == .voice, message.delivery == .failed { return nil }
        return message.delivery
    }

    /// Whether `sent` is the delivered copy of the pending `pending`: the
    /// same words, and no media or the same voice take.
    static func isSameSend(_ pending: ConversationThreadMessage, _ sent: ConversationThreadMessage) -> Bool {
        guard pending.body == sent.body else { return false }
        switch (pending.media, sent.media) {
        case (nil, nil): return true
        case let (mine?, theirs?):
            return mine.kind == .voice && theirs.kind == .voice
                && abs((mine.duration ?? 0) - (theirs.duration ?? 0)) < 0.5
        default: return false
        }
    }

    /// What a row's sender is called: "You", their name — "Member" for a
    /// group sender not known (#2214), or any sender of a group drawn with
    /// no member list.
    static func authorName(
        of message: ConversationThreadMessage, author: ConversationThreadPerson, isGroup: Bool, peer: ConversationThreadPerson,
        isChannel: Bool = false
    ) -> String {
        // A channel signs every post itself (#2215).
        if isChannel { return author.name.isEmpty ? "Channel" : author.name }
        if message.isMine { return author.name.isEmpty ? "You" : author.name }
        if isGroup { return author.name.isEmpty ? "Member" : author.name }
        // A group drawn the old way: the header's name is every member's,
        // joined, and no per-member name exists — so a neutral label rather
        // than attributing each message to the whole group.
        if peer.id == nil, !peer.name.isEmpty { return "Member" }
        return author.name.isEmpty ? "Message" : author.name
    }

    #if DEBUG
    /// Where a message stands in its run (#3029). Tests.
    func debugRunPosition(of messageID: String) -> ThreadRunPosition? { runPositions[messageID] }

    /// The row on screen for a message, nil while it is off screen. Tests.
    func debugRow(of messageID: String) -> ThreadRowCell? {
        dataSource.indexPath(for: .message(messageID)).flatMap { collectionView.cellForItem(at: $0) as? ThreadRowCell }
    }
    #endif
}
