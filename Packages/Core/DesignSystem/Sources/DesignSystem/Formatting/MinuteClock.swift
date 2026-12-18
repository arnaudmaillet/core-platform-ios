import UIKit

/// Something on screen that shows a time and redraws it when the clock moves
/// (#3028): "now" becomes "1m", "Today" becomes "Yesterday", without a reload.
@MainActor
public protocol TimeTicking: AnyObject {
    /// The minute turned, the app came back to the foreground, the day
    /// changed or the device's region or clock did: redraw for `now`.
    func timeDidTick(now: Date)
}

/// The app's one minute clock (#3028, rule 5: ages stay alive).
///
/// It ticks on each minute's turn, when the app comes back to the
/// foreground, at midnight and on any significant time change (a time zone,
/// a clock set by hand), and when the device's region or 12/24-hour setting
/// changes — then it also drops `TimeText`'s cached formatters. A tick
/// redraws only the followers ON SCREEN: a view in no window is skipped, and
/// a `TimeLabel` catches up when it is attached again.
///
/// Following is cheap: one insertion in a weak table, no allocation per
/// configure, nothing to undo when the follower goes. A reused cell that
/// shows no time any more calls `unfollow`.
///
/// `now` is the clock tests and QA clocks inject (`init(now:runsWithSystem:)`);
/// the shared clock reads the device's.
@MainActor
public final class MinuteClock {
    /// ⚠️ PROCESS-WIDE, NOT VIEWER STATE: the device's minute, the same for
    /// every viewer and every screen (`SharedInstanceGuardTests.processWide`).
    /// Tests make their own.
    public static let shared = MinuteClock(runsWithSystem: true)

    private let source: @MainActor () -> Date
    private let runsWithSystem: Bool
    private let followers = NSHashTable<AnyObject>.weakObjects()
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    /// - Parameters:
    ///   - now: what "now" is; the device's clock unless a test fixes it.
    ///   - runsWithSystem: whether the clock ticks by itself (a timer on the
    ///     minute and the system's notifications). False: only `tick()` moves it.
    public init(now: @escaping @MainActor () -> Date = { Date() }, runsWithSystem: Bool = false) {
        source = now
        self.runsWithSystem = runsWithSystem
    }

    /// The clock's now: what every follower formats against.
    public var now: Date { source() }

    /// Starts redrawing `follower` on each tick. Idempotent.
    public func follow(_ follower: any TimeTicking) {
        followers.add(follower)
        if runsWithSystem, timer == nil { start() }
    }

    /// Stops redrawing `follower`: a reused cell that shows no time any more.
    public func unfollow(_ follower: any TimeTicking) {
        followers.remove(follower)
    }

    /// Whether `follower` is redrawn on each tick. Tests.
    public func isFollowing(_ follower: any TimeTicking) -> Bool {
        followers.contains(follower)
    }

    /// Redraws every follower on screen, now.
    public func tick() {
        let now = source()
        for case let follower as any TimeTicking in followers.allObjects {
            if let view = follower as? UIView, view.window == nil { continue }
            follower.timeDidTick(now: now)
        }
    }

    // MARK: - The system's clock

    private func start() {
        let current = Date().timeIntervalSinceReferenceDate
        let nextMinute = (current / 60).rounded(.down) * 60 + 60
        let timer = Timer(fire: Date(timeIntervalSinceReferenceDate: nextMinute), interval: 60, repeats: true) {
            [weak self] _ in
            // A timer on the main run loop fires on the main thread.
            MainActor.assumeIsolated { self?.tick() }
        }
        timer.tolerance = 1
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer

        let center = NotificationCenter.default
        let ticks: [Notification.Name] = [
            UIApplication.willEnterForegroundNotification,
            UIApplication.significantTimeChangeNotification,
            .NSCalendarDayChanged,
        ]
        let resets: [Notification.Name] = [NSLocale.currentLocaleDidChangeNotification, .NSSystemTimeZoneDidChange]
        for name in ticks {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            })
        }
        for name in resets {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    TimeText.resetCaches()
                    self?.tick()
                }
            })
        }
    }
}
