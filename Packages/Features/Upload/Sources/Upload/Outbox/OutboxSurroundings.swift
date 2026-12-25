import CacheKit
import CoreModels
import CoreNetworking
import DesignSystem
import UIKit

/// What the outbox knows of the phone around it (#3107): the network, whether
/// the app is in front, and the extra time iOS gives one that has just left.
@MainActor
protocol OutboxSurroundings: AnyObject {
    var isOnline: Bool { get }
    var isInBackground: Bool { get }
    /// In front and answering touches: not behind the lock screen, the app
    /// switcher or a system prompt.
    var isActive: Bool { get }
    /// Whether the app itself hides its screens: its own lock, a pause screen.
    var isCovered: Bool { get }
    /// How many times the network was lost or the app was left so far. A
    /// publish that failed while it moved was cut short, not refused.
    var interruptions: Int { get }
    /// Called when any of the above changed.
    var onChange: (() -> Void)? { get set }
    /// Whether the phone can keep a post's prepared videos while it waits
    /// (#3158): not one nearly full, where making them again is the better cost.
    func hasRoom() async -> Bool
    /// Asks iOS for time to finish, or gives it back.
    func holdBackgroundTime(_ isNeeded: Bool)
    /// Waits: before a post is tried again, or between two looks.
    func pause(_ delay: Duration) async throws
}

/// The app's own.
@MainActor
final class AppSurroundings: OutboxSurroundings {
    var onChange: (() -> Void)?
    private(set) var interruptions = 0
    var isOnline: Bool { connectivity.isOnline }
    var isInBackground: Bool { application.applicationState == .background }
    var isActive: Bool { application.applicationState == .active }
    /// Those stand in an `AppWindow` of their own, above the app's (App Lock,
    /// the time limits).
    var isCovered: Bool {
        application.connectedScenes.compactMap { $0 as? UIWindowScene }.flatMap(\.windows).contains {
            $0 is AppWindow && !$0.isHidden && $0.windowLevel > .normal
        }
    }

    private let connectivity: ConnectivityMonitor
    private let application = UIApplication.shared
    private let observers = NotificationTokens()
    private let time: BackgroundTime

    init(connectivity: ConnectivityMonitor) {
        self.connectivity = connectivity
        time = BackgroundTime(
            begin: { [application] over in
                let id = application.beginBackgroundTask(withName: "post.publish", expirationHandler: over)
                return id == .invalid ? nil : id
            },
            end: { [application] in application.endBackgroundTask($0) }
        )
        let centre = NotificationCenter.default
        observers.replace(with: [
            centre.addObserver(
                forName: ConnectivityMonitor.didChangeNotification, object: connectivity, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.networkChanged() }
            },
            centre.addObserver(
                forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.left() }
            },
            centre.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.cameBack() }
            },
            centre.addObserver(
                forName: UIApplication.protectedDataWillBecomeUnavailableNotification, object: nil, queue: .main
            ) { _ in PublishTrace.note("phone locked") },
            centre.addObserver(
                forName: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil, queue: .main
            ) { _ in PublishTrace.note("phone unlocked") },
        ])
    }

    private func networkChanged() {
        PublishTrace.note(connectivity.isOnline ? "network back" : "network gone")
        if !connectivity.isOnline { interruptions += 1 }
        onChange?()
    }

    private func left() {
        interruptions += 1
        PublishTrace.note("app left\(time.isHeld ? ", background time held" : "")")
        askForTime()
        onChange?()
    }

    private func cameBack() {
        PublishTrace.note("app in front")
        askForTime()
        onChange?()
    }

    func holdBackgroundTime(_ isNeeded: Bool) {
        if isNeeded {
            time.isNeeded = true
            askForTime()
        } else {
            if isInBackground, time.isHeld { PublishTrace.note("background time given back") }
            time.isNeeded = false
        }
    }

    /// The line under which the caches shut their videos out too. Off the main
    /// thread: the system may take its time to count.
    func hasRoom() async -> Bool {
        await Task.detached {
            DiskPressure(availableCapacity: CacheDevice.current.availableDiskCapacity()) != .critical
        }.value
    }

    private func askForTime() {
        guard time.ask(), isInBackground else { return }
        PublishTrace.note(
            time.isHeld ? "background time taken, \(timeLeft) s"
                : "no background time given"
        )
    }

    /// ⚠️ iOS ANSWERS WITH AN ENDLESS NUMBER while it sets no limit.
    private var timeLeft: Int { Int(min(application.backgroundTimeRemaining, 9_999)) }

    func pause(_ delay: Duration) async throws { try await Task.sleep(for: delay) }
}

/// The extra time iOS gives an app that has left, from when it is asked for to
/// when it is given back.
///
/// ⚠️ ASKED AGAIN EACH TIME THE APP LEAVES, OR IS WOKEN: iOS takes it back at
/// its own moment, and one held past it gets the app killed.
@MainActor
final class BackgroundTime {
    private let begin: (@escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier?
    private let end: (UIBackgroundTaskIdentifier) -> Void
    private var held: UIBackgroundTaskIdentifier?

    var isHeld: Bool { held != nil }
    /// Not needed any more, it goes back at once.
    var isNeeded = false { didSet { if !isNeeded { giveBack() } } }

    init(
        begin: @escaping (@escaping @MainActor @Sendable () -> Void) -> UIBackgroundTaskIdentifier?,
        end: @escaping (UIBackgroundTaskIdentifier) -> Void
    ) {
        self.begin = begin
        self.end = end
    }

    /// Whether iOS was asked: not while it is held, nor when nothing needs it.
    @discardableResult
    func ask() -> Bool {
        guard isNeeded, held == nil else { return false }
        held = begin { [weak self] in
            PublishTrace.note("background time over")
            self?.giveBack()
        }
        return true
    }

    private func giveBack() {
        guard let held else { return }
        self.held = nil
        end(held)
    }
}
