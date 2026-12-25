import CoreModels
import DesignSystem
import UIKit

/// What tells the heard face that a cover came or went (#2839): the face
/// held under a sheet or Notification Centre plays on the moment it goes,
/// not a poll's tick later — and never stays stopped.
///
/// - **A presentation** — the app's sheets, the system's, any SDK's: its
///   container joins or leaves the window (`AppWindow.subviewsDidChange`,
///   the signal `ScreenCovers` reads, #1970). The presentation chain is
///   settled a turn later, so `changed` runs then, once per turn.
/// - **The app inactive and back** — Notification Centre, Control Centre,
///   a call's banner, Siri: told by `AppActivity` (#3175).
///
/// The center is injected: the tests post on their own, never on the
/// app's.
@MainActor
final class MapHeardCoverWatch {
    private let observers: NotificationTokens
    private let window: @MainActor () -> UIWindow?
    private let changed: @MainActor () -> Void
    private var isScheduled = false

    init(
        center: NotificationCenter = .default,
        activity: AppActivity = .shared,
        window: @escaping @MainActor () -> UIWindow?,
        changed: @escaping @MainActor () -> Void
    ) {
        observers = NotificationTokens(center: center)
        self.window = window
        self.changed = changed
        activity.follow(self) { [weak self] from, state in
            if from == .active || state == .active { self?.changed() }
        }
        let windows = AppWindow.subviewsDidChange
        observers.add(center.addObserver(forName: windows, object: nil, queue: .main) { [weak self] note in
            nonisolated(unsafe) let object = note.object
            MainActor.assumeIsolated {
                guard let self, let window = self.window(), object as AnyObject? === window else { return }
                self.scheduleChanged()
            }
        })
    }

    /// `changed` on the next turn, once, however many subviews came and went.
    private func scheduleChanged() {
        guard !isScheduled else { return }
        isScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            isScheduled = false
            changed()
        }
    }
}
