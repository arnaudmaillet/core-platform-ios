import CoreModels
import UIKit

/// The one place that reads the app's state for what plays (#3175): the system's
/// four signals, told to an `AppActivity`. The composition root keeps one for
/// the app's life; tests post on a center of their own.
@MainActor
public final class AppActivityReader {
    private let activity: AppActivity
    private let center: NotificationCenter
    private var observers: [any NSObjectProtocol] = []

    public init(
        activity: AppActivity = .shared, center: NotificationCenter = .default,
        now: UIApplication.State = UIApplication.shared.applicationState
    ) {
        self.activity = activity
        self.center = center
        // Launched in the background, it starts there. Launched by the person it
        // is inactive for a moment, and nothing plays yet: `didBecomeActive`.
        if now == .background { activity.move(to: .background) }
        observers = [
            (UIApplication.willResignActiveNotification, AppActivity.State.inactive),
            (UIApplication.didBecomeActiveNotification, .active),
            (UIApplication.didEnterBackgroundNotification, .background),
            (UIApplication.willEnterForegroundNotification, .inactive),
        ].map { name, state in
            center.addObserver(forName: name, object: nil, queue: nil) { [weak activity] _ in
                MainActor.assumeIsolated { activity?.move(to: state) }
            }
        }
    }

    isolated deinit { observers.forEach(center.removeObserver) }
}
