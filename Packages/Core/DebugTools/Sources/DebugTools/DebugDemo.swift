import CoreNavigation
import DebugDashboard
import DesignSystem
import UIKit
import UserNotifications

#if DEBUG

/// Everything the debug button fires (#3223), in one place: the button's menu,
/// the dashboard's Local Push page and `-toast-demo` all read it, so no demo
/// is written twice.
public enum DebugDemo: String, CaseIterable, Sendable {
    // Toasts.
    case success, info, warning, failure, undo, loading, offline, long
    // Notifications.
    case reaction, comment, reply, mention, follow, followRequest, followAccepted, sharedPost
    // Hard cases.
    case burst, slowToggle, together, pushAndPop

    public enum Section: String, CaseIterable, Sendable {
        case toasts = "Toasts"
        case notifications = "Notifications"
        case hardCases = "Hard Cases"
    }

    /// One thing fired, some time after the demo starts, from the app's top
    /// screen at that moment.
    public struct Shot {
        public let after: TimeInterval
        public let fire: @MainActor (UIViewController) -> Void

        /// The same shot, `delay` later.
        func later(by delay: TimeInterval) -> Shot { Shot(after: after + delay, fire: fire) }
    }

    public var section: Section {
        switch self {
        case .success, .info, .warning, .failure, .undo, .loading, .offline, .long: .toasts
        case .reaction, .comment, .reply, .mention, .follow, .followRequest, .followAccepted, .sharedPost:
            .notifications
        case .burst, .slowToggle, .together, .pushAndPop: .hardCases
        }
    }

    public var title: String {
        switch self {
        case .success: "Success"
        case .info: "Info"
        case .warning: "Warning"
        case .failure: "Failure with Retry"
        case .undo: "Undo with Its Countdown"
        case .loading: "Loading, Then Its Result"
        case .offline: "Offline, Then Back Online"
        case .long: "A Message Too Long"
        case .reaction: "Reaction"
        case .comment: "Comment"
        case .reply: "Reply"
        case .mention: "Mention"
        case .follow: "New Follower"
        case .followRequest: "Follow Request"
        case .followAccepted: "Request Accepted"
        case .sharedPost: "Shared Post"
        case .burst: "A Burst of Toasts"
        case .slowToggle: "A Slow On / Off Toggle"
        case .together: "A Toast and a Notification"
        case .pushAndPop: "Toasts During a Push and a Pop"
        }
    }

    /// The toasts it fires.
    public var shots: [Shot] {
        switch self {
        case .success: [Shot(after: 0) { Feedback.success("Saved to your profile", from: $0) }]
        case .info: [Shot(after: 0) { Feedback.info("Hidden from this feed", from: $0) }]
        case .warning: [Shot(after: 0) { Feedback.warning("Posted without its sound", from: $0) }]
        case .failure: [Shot(after: 0) { top in
            Feedback.failure("Couldn't send", from: top, action: ToastView.Action("Retry") {
                Feedback.success("Sent", from: top)
            })
        }]
        case .undo: [Shot(after: 0) { top in
            Feedback.undoable(
                "Unfollowed @ava.moreau", from: top,
                commit: { print("[toast-demo] committed") },
                undo: { print("[toast-demo] undone") }
            )
        }]
        case .loading: Self.loading(taking: 4)
        case .offline: Self.offline(lasting: 5)
        case .long: [Shot(after: 0) { top in
            Feedback.failure(
                "Couldn't ask to follow @ava.moreau: the server did not answer in time",
                from: top, action: ToastView.Action("Retry") { print("[toast-demo] retried") }
            )
        }]
        case .burst: (0..<10).map { Self.toggle(on: !$0.isMultiple(of: 2), after: Double($0) * 0.12) }
        case .slowToggle: Self.slowToggle(times: 4)
        case .together: Self.success.shots
        case .pushAndPop: [Shot(after: 0) { Self.pushAndPop(from: $0) }]
        case .reaction, .comment, .reply, .mention, .follow, .followRequest, .followAccepted, .sharedPost: []
        }
    }

    /// The notification it sends.
    public var notification: DebugNotification? {
        switch self {
        case .reaction, .together: .activity("reaction", "Kenji Tanaka", subject: "post", "post-0000")
        case .comment: .activity("comment", "Lena Klein", subject: "post", "post-0003")
        case .reply: .activity("reply", "Ava Moreau", subject: "post", "post-0003")
        case .mention: .activity("mention", "Kenji Tanaka", subject: "post", "post-0006")
        case .follow: .activity("follow", "Kenji Tanaka", subject: "profile", "prof-1")
        case .followRequest: .activity("follow_request", "Lena Klein", subject: "profile", "prof-2")
        case .followAccepted: .activity("follow_accepted", "Ava Moreau", subject: "profile", "prof-0")
        // As the server words a message's push (#2722): the sender over
        // "Sent you a post"; a tap opens the conversation at the bubble.
        case .sharedPost: DebugNotification(
            kind: "message", title: "Lena", key: "NTF_PUSH_SHARED_POST", arguments: [],
            subjectKind: "message", subjectID: "conv-2-share-0-photo", conversationID: "conv-2"
        )
        default: nil
        }
    }

    // MARK: - The shots two demos share

    /// "Posting…" that becomes "Posted" in place.
    static func loading(taking seconds: TimeInterval) -> [Shot] {
        [
            Shot(after: 0) { Feedback.loading("Posting…", id: "demo-post", from: $0) },
            Shot(after: seconds) { Feedback.success("Posted", from: $0, id: "demo-post") },
        ]
    }

    /// "Offline", a condition on its own line, until "Back online".
    static func offline(lasting seconds: TimeInterval) -> [Shot] {
        [
            Shot(after: 0) { Feedback.condition("Offline", symbol: "wifi.slash", id: "demo-connectivity", from: $0) },
            Shot(after: seconds) { Feedback.info("Back online", symbol: "wifi", from: $0, id: "demo-connectivity") },
        ]
    }

    /// The bell: on, or muted with Undo. The two differ in width.
    static func toggle(on isOn: Bool, after delay: TimeInterval) -> Shot {
        Shot(after: delay) { top in
            if isOn {
                Feedback.success("Notifications on", symbol: AppSymbol.bellFill.rawValue, from: top)
            } else {
                Feedback.undoable(
                    "Notifications muted", symbol: AppSymbol.bellSlashFill.rawValue, from: top, commit: {}, undo: {}
                )
            }
        }
    }

    /// Each change grows or shrinks the capsule on its spring (#2338).
    static func slowToggle(times: Int) -> [Shot] {
        (0..<times).map { toggle(on: $0.isMultiple(of: 2), after: Double($0) * 2.5) }
    }

    /// A toast in the turn of a push, then one in the turn of the pop, from
    /// the screen that leaves: a toast lives in the scene's overlay, not in
    /// the screen it was fired from.
    static func pushAndPop(from top: UIViewController) {
        guard let stack = top.navigationController else {
            Feedback.info("This screen has no stack to push on", from: top)
            return
        }
        let pushed = UIViewController()
        pushed.title = "Sample Screen"
        pushed.view.backgroundColor = .systemBackground
        stack.pushViewController(pushed, animated: true)
        Feedback.success("Fired during the push", from: top)
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak stack] in
            guard stack?.topViewController === pushed else { return }
            Feedback.success("Fired during the pop", from: pushed)
            pushed.closeScreen()
        }
    }

    /// `-toast-demo pop`: a push with no animation, and the pop in the same
    /// turn as the toast, which must stay.
    static func popAtOnce(from top: UIViewController) {
        guard let stack = top.navigationController else { return }
        let pushed = UIViewController()
        pushed.view.backgroundColor = .systemBackground
        stack.pushViewController(pushed, animated: false)
        // In the window, as a screen firing a toast is.
        stack.view.layoutIfNeeded()
        Feedback.success("Still here after the pop", from: pushed)
        pushed.closeScreen(animated: false)
    }

    // MARK: - `-toast-demo`

    /// What `-toast-demo <mode>` fires after launch (#954, #2143):
    /// - `kinds`: one of each kind, a beat apart, each replacing the last;
    /// - `undo`: the ring counts down 8 s, then it commits, or a tap undoes;
    /// - `condition`: "Offline", a "Posting…" that becomes "Posted" under it,
    ///   and "Back online" 14 s in;
    /// - `spam`: a toggle spammed, twice over: the latest must win;
    /// - `toggle`: the same toggle slowly, twelve times;
    /// - `long`: a cut message, fired again every 5 s for 20 s;
    /// - `pop`: the toast outlives the screen that fired it;
    /// - anything else: one toast held up for 10 min, for captures.
    static func launchShots(_ mode: String) -> [Shot] {
        switch mode {
        case "kinds":
            [success, warning, info, failure].enumerated().flatMap { index, demo in
                demo.shots.map { $0.later(by: 2.5 + Double(index) * 2) }
            }
        case "undo": undo.shots.map { $0.later(by: 2.5) }
        case "condition":
            offline(lasting: 11.5).map { $0.later(by: 2.5) } + loading(taking: 4).map { $0.later(by: 4) }
        case "spam": burst.shots.map { $0.later(by: 2.5) } + burst.shots.map { $0.later(by: 6.2) }
        case "toggle": slowToggle(times: 12).map { $0.later(by: 2.5) }
        case "long": (0..<4).flatMap { round in long.shots.map { $0.later(by: 3 + Double(round) * 5) } }
        case "pop": [Shot(after: 2.5) { popAtOnce(from: $0) }]
        default: (0..<200).flatMap { round in success.shots.map { $0.later(by: 2.5 + Double(round) * 3) } }
        }
    }
}

/// A local notification shaped as one of the notification service's pushes:
/// the app's own words (`NTF_PUSH_…` in `Localizable.strings`) and the
/// payload a tap reads (`PushPayload`), so it opens what a real one opens.
public struct DebugNotification: Equatable, Sendable {
    public let kind: String
    /// The sender over a message's line. An activity's push has none: iOS
    /// shows the app's name.
    public let title: String?
    public let key: String
    public let arguments: [String]
    public let subjectKind: String
    public let subjectID: String
    public let conversationID: String?

    static func activity(
        _ kind: String, _ name: String, subject: String, _ subjectID: String
    ) -> DebugNotification {
        DebugNotification(
            kind: kind, title: nil, key: "NTF_PUSH_\(kind.uppercased())", arguments: [name],
            subjectKind: subject, subjectID: subjectID, conversationID: nil
        )
    }

    public var userInfo: [String: String] {
        var info = [
            "notification_id": UUID().uuidString, "kind": kind,
            "subject_kind": subjectKind, "subject_id": subjectID,
        ]
        info["conversation_id"] = conversationID
        return info
    }

    var content: UNNotificationContent {
        let content = UNMutableNotificationContent()
        if let title { content.title = title }
        content.body = NSString.localizedUserNotificationString(forKey: key, arguments: arguments)
        content.sound = .default
        content.userInfo = userInfo
        if let conversationID { content.threadIdentifier = conversationID }
        return content
    }
}

/// Fires the demos, now or after a delay.
public final class DebugDemoPlayer {
    public static let shared = DebugDemoPlayer()

    /// What the button and the dashboard say of the notifications' reach.
    public static let limits = "These are local notifications: the banner and what a tap opens are a real push's, "
        + "the server's sending is not tested. Nothing is added to the notifications list or to the bell's badge."

    private let topScreen: @MainActor () -> UIViewController?
    private let schedule: @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void
    private let send: @MainActor (DebugNotification, TimeInterval) -> Void
    /// The last choice's number: a new one drops what the last had still to
    /// fire, so two demos never mix.
    private var turn = 0

    init(
        topScreen: @escaping @MainActor () -> UIViewController? = DebugDemoPlayer.appTopScreen,
        schedule: @escaping @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, work in
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { work() }
        },
        send: @escaping @MainActor (DebugNotification, TimeInterval) -> Void = DebugDemoPlayer.deliver
    ) {
        self.topScreen = topScreen
        self.schedule = schedule
        self.send = send
    }

    /// The app's top screen, never a debug window's: the one presented
    /// highest, else the selected tab's.
    static func appTopScreen() -> UIViewController? {
        DebugWindows.main?.rootViewController.map(topScreen(from:))
    }

    static func topScreen(from root: UIViewController) -> UIViewController {
        var top = root
        while let presented = top.presentedViewController, !presented.isBeingDismissed { top = presented }
        while true {
            if let selected = (top as? UITabBarController)?.selectedViewController {
                top = selected
            } else if let shown = (top as? UINavigationController)?.topViewController {
                top = shown
            } else {
                return top
            }
        }
    }

    public func play(_ demo: DebugDemo, after delay: TimeInterval = 0) {
        // iOS holds the notification's delay: it comes with the app closed too.
        if let notification = demo.notification { send(notification, delay) }
        play(demo.shots.map { $0.later(by: delay) })
    }

    /// `-toast-demo <mode>`.
    public func playAtLaunch(_ mode: String) { play(DebugDemo.launchShots(mode)) }

    private func play(_ shots: [DebugDemo.Shot]) {
        turn += 1
        let turn = turn
        for shot in shots {
            schedule(shot.after) { [weak self] in
                guard let self, self.turn == turn, let top = topScreen() else { return }
                shot.fire(top)
            }
        }
    }

    static func deliver(_ notification: DebugNotification, after delay: TimeInterval) {
        Task {
            let center = UNUserNotificationCenter.current()
            if await center.notificationSettings().authorizationStatus == .notDetermined {
                _ = try? await center.requestAuthorization(options: [.alert, .sound, .badge])
            }
            if await center.notificationSettings().authorizationStatus == .denied, let top = appTopScreen() {
                Feedback.warning("Notifications are off", from: top, action: ToastView.Action("Settings") {
                    URL(string: UIApplication.openNotificationSettingsURLString).map { UIApplication.shared.open($0) }
                })
                return
            }
            let request = UNNotificationRequest(
                identifier: UUID().uuidString, content: notification.content,
                trigger: delay > 0 ? UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false) : nil
            )
            try? await center.add(request)
        }
    }
}
#endif
