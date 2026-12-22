import Foundation
import ThreadKit

/// Consecutive messages from one person form a RUN (#3029): the face and the
/// `Name · hour` line once, on its first message; the others tight under it.
///
/// ⚠️ FROM THE MESSAGE LIST, NEVER FROM CELLS: a run is the same after a
/// reload, a scroll, older history landing above or a deletion, and in tests.
enum ConversationRuns {
    /// A run's messages are each within this of the one before, so its hour
    /// stays honest. Five minutes exactly still continues it.
    static let maximumGap: TimeInterval = 5 * 60

    /// Where each message of `messages` (oldest first) stands in its run, by
    /// id. A system line stands in none, and breaks the runs around it.
    /// `isChannel`: a channel signs every post itself (#2215), so its posts
    /// are one author's.
    static func positions(
        of messages: [ConversationThreadMessage], isChannel: Bool = false, calendar: Calendar = .current
    ) -> [String: ThreadRunPosition] {
        var positions: [String: ThreadRunPosition] = [:]
        for (index, message) in messages.enumerated() where !message.isSystem {
            let previous = index > 0 ? messages[index - 1] : nil
            let next = index + 1 < messages.count ? messages[index + 1] : nil
            let opens = previous.map { !continues(message, after: $0, isChannel: isChannel, calendar: calendar) } ?? true
            let followed = next.map { continues($0, after: message, isChannel: isChannel, calendar: calendar) } ?? false
            positions[message.id] = ThreadRunPosition(opensRun: opens, followedInRun: followed)
        }
        return positions
    }

    /// Whether `message` joins the run of `previous`, the message right above
    /// it. A new run starts on:
    /// 1. another author — the viewer's own messages too;
    /// 2. more than `maximumGap` since the previous message;
    /// 3. a day pill between the two;
    /// 4. a reply (#753): its quote stands on the name line;
    /// 5. anything that is not a message between the two (a system line);
    /// 6. a message of the viewer's that did not send: its mark stands on the
    ///    name line, in the hour's place.
    ///
    /// A photo or a clip (#681), a voice (#2104) and a shared post (#2720) join
    /// a run like a text.
    static func continues(
        _ message: ConversationThreadMessage, after previous: ConversationThreadMessage,
        isChannel: Bool = false, calendar: Calendar = .current
    ) -> Bool {
        guard !message.isSystem, !previous.isSystem, message.quote == nil else { return false }
        guard isChannel || sameAuthor(message, previous) else { return false }
        guard ConversationThreadViewController.deliveryBesideName(of: message) != .failed else { return false }
        guard abs(message.sentAt.timeIntervalSince(previous.sentAt)) <= maximumGap else { return false }
        return calendar.isDate(message.sentAt, inSameDayAs: previous.sentAt)
    }

    private static func sameAuthor(_ one: ConversationThreadMessage, _ other: ConversationThreadMessage) -> Bool {
        one.isMine == other.isMine && (one.isMine || one.senderID == other.senderID)
    }
}
