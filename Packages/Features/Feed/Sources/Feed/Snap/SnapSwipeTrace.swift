#if DEBUG
import LaunchArguments
import QuartzCore
import UIKit

/// `-swipe-trace` (#2855, the owner's device check 2026-12-12: "one swipe in
/// three does not count"): every page gesture — who got it, what it chose and
/// why — and every main-thread stall over 25 ms, timed on one clock.
///
/// Read it top to bottom: a `touch` with no `pan begin` / `drive began` after
/// it is a swallowed swipe; the `settle`, `lock` and `engage` lines around it
/// say what the page was doing; a `stall` line overlapping it says the main
/// thread was busy instead.
@MainActor
enum SnapSwipeTrace {
    static let isOn = LaunchArgument.swipeTrace.isPassed()

    static func log(_ line: @autoclosure () -> String) {
        guard isOn else { return }
        print(String(format: "[swipe] %.3f ", CACurrentMediaTime()) + line())
    }

    /// A page change's stage (`SnapPageSignposts`) that took over 4 ms.
    static func stage(_ name: StaticString, since started: CFTimeInterval) {
        guard isOn else { return }
        let elapsed = (CACurrentMediaTime() - started) * 1000
        if elapsed > 4 { log("stage \(name) \(String(format: "%.1f", elapsed)) ms") }
    }

    /// Frame gaps over 25 ms on the main thread, from the first call on.
    static func watchStalls() {
        guard isOn, monitor == nil else { return }
        monitor = StallMonitor()
    }

    private static var monitor: StallMonitor?

    private final class StallMonitor: NSObject {
        private var link: CADisplayLink?
        private var last: CFTimeInterval = 0

        override init() {
            super.init()
            let link = CADisplayLink(target: self, selector: #selector(tick(_:)))
            link.add(to: .main, forMode: .common)
            self.link = link
        }

        @objc private func tick(_ link: CADisplayLink) {
            let now = link.timestamp
            if last > 0, now - last > 0.025 {
                print(String(format: "[swipe] %.3f stall %.0f ms", CACurrentMediaTime(), (now - last) * 1000))
            }
            last = now
        }
    }
}
#endif
