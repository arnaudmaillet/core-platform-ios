import UIKit

/// Entry point contract for the Notifications (Activity) feature. The app shell
/// depends on this interface package — never on the implementation — so editing
/// Notifications internals recompiles nothing but Notifications itself.
@MainActor
public protocol NotificationsFeatureBuilding {
    /// The notifications list, for the shell to push: a new one each time, its
    /// life is one visit. Tapping a row routes to its subject (a post or a
    /// profile) via the injected `Router`. It carries its own title and its
    /// toolbar. It marks a row read once the row has been on screen with the
    /// list APPEARED, and then posts `.notificationsReadDidChange`.
    func makeNotificationsViewController() -> UIViewController

    /// The latest notification and the unread count, for what stands outside
    /// the list (#3259).
    var digester: any NotificationsDigesting { get }

    /// One profile of the viewer's account's unread count (#2034), for the
    /// Profile tab's dot and the switcher's rows — `GetUnreadCount` takes
    /// any profile the account owns. Nil when it can't be read: a count not
    /// known is drawn as none, never as zero.
    func unreadCount(forProfile profileID: String) async -> Int?
}

extension Notification.Name {
    /// Rows were marked read on the server (#1572): the unread count fell,
    /// so a badge reads it again. Posted on the main queue.
    public static let notificationsReadDidChange = Notification.Name("NotificationsReadDidChange")
}
