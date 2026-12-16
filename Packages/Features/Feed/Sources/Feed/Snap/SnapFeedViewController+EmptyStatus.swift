import DesignSystem
import Foundation

extension SnapFeedViewController {
    /// What an empty feed says (#2721). A feed whose window the server
    /// withholds entirely — a post opened alone, gone before it was read, as
    /// a conversation's shared post deleted since the conversation loaded —
    /// says the post is not available, as its page would have (#1409),
    /// rather than inviting the viewer to follow people. Pure.
    static func emptyStatus(windowWasWithheld: Bool) -> (symbol: String, title: String, subtitle: String?) {
        guard !windowWasWithheld else { return (AppSymbol.emptyFrame.name(role: .mark), PostDetailViewModel.unavailableMessage, nil) }
        return (AppSymbol.peopleGroup.name(role: .mark), "Nothing here yet", "Follow people to fill your timeline.")
    }
}
