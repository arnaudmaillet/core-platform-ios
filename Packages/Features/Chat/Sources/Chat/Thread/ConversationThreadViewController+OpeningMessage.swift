import UIKit

// A message's push opens its conversation at the bubble (#2722).
extension ConversationThreadViewController {
    /// The first content: at the tail, as ever. A message a push named is
    /// brought into view once the screen has come in (`openPendingMessage`).
    func openAtTail() {
        pinToTail()
        if hasAppeared { openPendingMessage() }
    }

    /// Scrolls to the message a push named, and flashes it — once the screen
    /// has appeared and the tail is no longer held, so neither the push's
    /// animation nor the opening's tail pin takes the offset back. Waits for
    /// the content; a message outside the loaded history leaves the tail.
    func openPendingMessage() {
        guard hasRenderedContent, let messageID = driver.takeOpeningMessageID() else { return }
        DispatchQueue.main.async { [weak self] in self?.scrollToMessage(messageID) }
    }
}
