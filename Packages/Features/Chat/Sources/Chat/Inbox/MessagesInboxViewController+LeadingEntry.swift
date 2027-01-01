import ChatInterface
import UIKit

/// The shell's row above the conversations (#3259): the inbox hands it to
/// Chats, the page that draws it.
extension MessagesInboxViewController: InboxLeadingEntryHosting {
    private var chats: ConversationListViewController? {
        surfaces.lazy.compactMap { $0 as? ConversationListViewController }.first
    }

    var leadingEntry: InboxLeadingEntry? {
        get { chats?.leadingEntry }
        set { chats?.leadingEntry = newValue }
    }

    var onLeadingEntrySelected: (() -> Void)? {
        get { chats?.onLeadingEntrySelected }
        set { chats?.onLeadingEntrySelected = newValue }
    }

    var onLeadingEntryRefresh: (() -> Void)? {
        get { chats?.onLeadingEntryRefresh }
        set { chats?.onLeadingEntryRefresh = newValue }
    }
}
