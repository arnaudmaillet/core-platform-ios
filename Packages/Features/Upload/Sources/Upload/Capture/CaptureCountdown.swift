import DesignSystem
import Foundation

/// The capture timer's count: `seconds` ticks a second apart, the first at
/// once, then the end a second after the last. The camera draws each tick
/// and acts at the end; this only keeps the time.
///
/// ⚠️ **ON AN INJECTED CLOCK, SO A TEST STEPS THE SECONDS.** The camera runs
/// on `LoadingClock.system`; a test gives it a `ManualLoadingClock` of its
/// own before the first count and advances it. A count read against the wall
/// clock lost a tick on a starved runner, whose sleeps ran long (#2606).
@MainActor
final class CaptureCountdown {
    /// The seconds' source, set before a count starts.
    var clock: LoadingClock = .system
    private var pending: LoadingTimer?

    /// From the first tick until the end has been called, or the count was
    /// called off.
    var isRunning: Bool { pending != nil }

    /// Ticks `seconds`, `seconds - 1`, … 1, a second apart, then ends a
    /// second after the last tick. A count already running is called off.
    func start(
        seconds: Int,
        tick: @escaping @MainActor (_ remaining: Int) -> Void,
        end: @escaping @MainActor () -> Void
    ) {
        cancel()
        step(seconds, tick: tick, end: end)
    }

    /// Calls the count off: no tick and no end after this.
    func cancel() {
        pending?.cancel()
        pending = nil
    }

    private func step(
        _ remaining: Int,
        tick: @escaping @MainActor (Int) -> Void,
        end: @escaping @MainActor () -> Void
    ) {
        guard remaining > 0 else {
            pending = nil
            end()
            return
        }
        tick(remaining)
        pending = clock.schedule(1) { [weak self] in
            self?.step(remaining - 1, tick: tick, end: end)
        }
    }
}
