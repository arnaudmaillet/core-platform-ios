import ChatInterface
import CoreNavigation
import DesignSystem
import NotificationsInterface
import UIKit

/// Owns the Messages tab: the paged inbox (All / Requests / Suggestions),
/// promoted from a sub-screen of the feed to a primary root tab. Threads open
/// by pushing onto this tab's stack (or the current one, via routes).
@MainActor
final class MessagesTabCoordinator: TabCoordinator, GlyphTab {
    let glyph = TabGlyph.messages
    /// What the inbox's segments count, added together: the glyph's count
    /// (#3258). New notifications are one of them, in Chats (#3259).
    private(set) var unreadCount = 0
    var onUnreadChange: (() -> Void)?
    private var digest = NotificationsDigest.empty

    private func setUnread(_ count: Int) {
        guard count != unreadCount else { return }
        unreadCount = count
        onUnreadChange?()
    }
    var childCoordinators: [Coordinator] = []
    /// Large titles, for the notifications' alone: every other screen of this
    /// stack states `.never`.
    let navigationController: UINavigationController = {
        let stack = ArbitratedNavigationController()
        stack.navigationBar.prefersLargeTitles = true
        return stack
    }()

    private let container: AppContainer
    // NO BALANCE HERE (#2336, the owner 2026-11-12): the likes balance shows
    // where likes are spent or earned, and the inbox has no heart, no spend
    // and no claim. This coordinator builds no `WalletBadgeInstaller`; the
    // badge's shared identifier lets UIKit take it out of the bar cleanly on
    // a switch from a tab that wears it.

    private(set) lazy var tab = UITab(
        title: "Messages",
        image: TabGlyph.messages.image(selected: false),
        identifier: AppTab.messages.rawValue
    ) { [navigationController] _ in navigationController }

    private let onSignIn: () -> Void

    init(container: AppContainer, onSignIn: @escaping () -> Void) {
        self.container = container
        self.onSignIn = onSignIn
    }

    /// `TabCoordinator` conformance; the shell calls `show(member:)` instead.
    func start() {
        show(member: true)
    }

    /// Installs the root for this viewer, replacing the whole stack: the inbox
    /// for a member, the sign-in invitation for a guest (there is no inbox
    /// without an account, and nothing is loaded for one).
    func show(member: Bool) {
        guard member else {
            digest = .empty
            setUnread(0)
            navigationController.viewControllers = [GuestSignInViewController(
                symbolName: AppSymbol.message.name(role: .mark),
                title: "Messages",
                message: "Sign up to message friends and see who wrote to you.",
                onSignIn: onSignIn
            )]
            return
        }
        // The inbox reports every tab's badge summed; the bar item wears it.
        // Nothing here counts anything — see
        // `MessagesInboxViewController.onTotalNewCountChange` for why the sum
        // is published from where its parts already are.
        let inbox = container.chatFeature.makeInboxViewController { [weak self] total in
            self?.setUnread(total)
        }
        digest = container.notificationsFeature.digester.digest
        if let host = inbox as? any InboxLeadingEntryHosting {
            host.leadingEntry = notificationsEntry
            host.onLeadingEntrySelected = { [weak self] in self?.openNotifications() }
            host.onLeadingEntryRefresh = { [weak self] in self?.container.notificationsFeature.digester.reload() }
        }
        navigationController.viewControllers = [inbox]
        // The header reads `[Chats | Requests | Suggestions] …`, the inbox's
        // own, at the leading edge: no bell before it (#3259), no balance
        // (#2336).
        // Loaded now, not on first appearance. The inbox's own reload happens
        // in `viewWillAppear`, which never fires on a launch that lands on
        // another tab — so without this the badge that exists to say "there is
        // something in Messages" is blank until Messages has been opened, which
        // is the one moment it has nothing left to tell anyone.
        container.chatFeature.primeInbox()
        // ⚠️ AND THE SCREEN THAT COUNTS IT (#748). The badge is the inbox
        // pages' sum, published from the inbox's `viewDidLoad` on: a tab never
        // opened never loaded its view, so the primed data sat uncounted and
        // the bar item stayed blank until Messages was selected. Loaded a beat
        // later, off the launch's first frame.
        DispatchQueue.main.async { [weak inbox] in inbox?.loadViewIfNeeded() }
    }

    // MARK: - Notifications (#3259)

    /// The notifications as Chats' first row says them.
    func show(_ digest: NotificationsDigest) {
        self.digest = digest
        (navigationController.viewControllers.first as? any InboxLeadingEntryHosting)?.leadingEntry = notificationsEntry
    }

    private var notificationsEntry: InboxLeadingEntry {
        InboxLeadingEntry(
            glyph: AppSymbol.bell.image(role: .mark), title: "Notifications",
            line: digest.line, date: digest.date, isUnread: digest.isNew
        )
    }

    /// Pushes the notifications over the inbox, as a conversation is.
    func openNotifications() {
        guard navigationController.transitionCoordinator == nil, navigationController.viewControllers.count == 1,
              navigationController.viewControllers.first is any InboxLeadingEntryHosting else { return }
        navigationController.pushViewController(
            container.notificationsFeature.makeNotificationsViewController(), animated: true
        )
    }
}
