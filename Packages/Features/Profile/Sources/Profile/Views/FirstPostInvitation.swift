import CoreNavigation
import PostGrid
import UIKit

/// The viewer's own profile with no post on it invites them to make the
/// first (#3115): what its empty Posts page and its empty media gallery show
/// in place of "No Posts Yet".
///
/// The way in is the map's "+" (`CreateEntry`): Posts' button opens its menu,
/// the media gallery's goes to the picker. With a post left unfinished
/// (#3106) both take it up again instead.
@MainActor
final class FirstPostInvitation {
    static let title = "Share your first post"
    static let subtitle = "It will appear on your profile and on the map."
    static let createTitle = "Create"
    static let continueTitle = "Continue your draft"

    /// The words may have changed: a post was left unfinished, or taken up.
    var onChange: (() -> Void)?

    private let entry: @MainActor @Sendable () -> (any CreateEntry)?
    private var observation: AnyObject?

    /// - Parameter entry: asked for at each use, since the shell that holds
    ///   the "+" may stand up after the profile does.
    init(entry: @escaping @MainActor @Sendable () -> (any CreateEntry)?) {
        self.entry = entry
    }

    /// What `tab` shows with nothing in it, nil for a tab that keeps its own
    /// words.
    func status(for tab: ProfileTab) -> PostGridPageStatus? {
        guard tab == .format(.activity) || tab == .format(.media) else { return nil }
        follow()
        let action: PostGridStatusAction
        let hasDraft = entry()?.continueUnfinished != nil
        if hasDraft {
            action = .press { [entry] in entry()?.continueUnfinished?() }
        } else if tab == .format(.media) {
            action = .press { [entry] in entry()?.open(.upload) }
        } else {
            action = .menu { [entry] in entry()?.createRows ?? [] }
        }
        return PostGridPageStatus(
            symbolName: tab.emptyState.symbol, title: Self.title, subtitle: Self.subtitle,
            actionTitle: hasDraft ? Self.continueTitle : Self.createTitle, action: action
        )
    }

    private func follow() {
        guard observation == nil else { return }
        observation = entry()?.observeUnfinished { [weak self] in self?.onChange?() }
    }
}
