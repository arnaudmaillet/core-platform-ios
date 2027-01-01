import UIKit

/// A row the shell puts first in Chats, above the pinned conversations, that
/// stands for something other than a conversation (#3259: the notifications).
///
/// Chat draws it as a conversation's row and knows nothing of what it stands
/// for: no conversation, so no pin, no mute and no long press.
public struct InboxLeadingEntry: Equatable {
    /// The glyph in the disc, where a conversation has a face.
    public var glyph: UIImage?
    public var title: String
    /// The latest thing that happened, in one line.
    public var line: String
    /// When it happened; nil with nothing yet.
    public var date: Date?
    /// Something new is waiting: the row wears the unread look and a dot, and
    /// counts for one on Chats, as an unread conversation does.
    public var isUnread: Bool

    public init(glyph: UIImage?, title: String, line: String, date: Date?, isUnread: Bool) {
        self.glyph = glyph
        self.title = title
        self.line = line
        self.date = date
        self.isUnread = isUnread
    }
}

/// The inbox, as the shell gives it its leading entry.
@MainActor
public protocol InboxLeadingEntryHosting: UIViewController {
    /// The row leading Chats; nil, and Chats is its conversations alone. Set
    /// it before the screen shows: it stays there whatever the list holds,
    /// while it loads, when it is empty and when it failed.
    var leadingEntry: InboxLeadingEntry? { get set }
    /// The row was tapped.
    var onLeadingEntrySelected: (() -> Void)? { get set }
    /// Chats was pulled: what the entry says may be out of date too.
    var onLeadingEntryRefresh: (() -> Void)? { get set }
}
