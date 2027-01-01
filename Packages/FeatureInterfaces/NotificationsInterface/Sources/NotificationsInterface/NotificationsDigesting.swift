import Foundation

/// The viewer's notifications in one line (#3259): what the inbox's first row
/// says of them, and the count behind the app's icon.
public struct NotificationsDigest: Equatable, Sendable {
    /// The latest notification, word for word the first row of the screen.
    public var line: String
    /// When it happened; nil with no notification.
    public var date: Date?
    public var unreadCount: Int
    /// The latest one came since the viewer last opened the screen, and is not
    /// read: the row's dot, and the one it adds to Chats. Opening the screen
    /// puts it out, whatever is left unread there.
    public var isNew: Bool

    public init(line: String, date: Date?, unreadCount: Int, isNew: Bool = false) {
        self.line = line
        self.date = date
        self.unreadCount = unreadCount
        self.isNew = isNew
    }

    /// No notification, or none read yet.
    public static let empty = NotificationsDigest(
        line: "Likes, comments and mentions appear here", date: nil, unreadCount: 0
    )
}

/// Keeps the viewer's digest for as long as the app runs.
///
/// Nothing it fails to read shows: the last thing known stays. It follows the
/// notifications screen while there is one (a row cleared there leaves the
/// line), and starts over by itself when the viewer changes.
@MainActor
public protocol NotificationsDigesting: AnyObject {
    var digest: NotificationsDigest { get }
    /// Called after every answer from the server, changed or not, and when the
    /// screen's first row changes.
    var onUpdate: ((NotificationsDigest) -> Void)? { get set }
    /// Reads the count, and the latest notification when the count says there
    /// is a new one.
    func refresh()
    /// Reads both again: the app is back in front, or the viewer asked.
    func reload()
}
