#if DEBUG
import UIKit

/// Per-frame intervals across a benched window.
///
/// ⚠️ **THIS EXISTS BECAUSE CUMULATIVE CPU MEASURED NOTHING.** App CPU and
/// render-server CPU over the identical album walk came back 1.82s with the
/// arrival animation against 2.04s without — the animated run LOWER — inside a
/// run-to-run spread of 1.41-2.84s. The effect under investigation is GPU work
/// (group opacity forcing an offscreen composite, path-less shadows, squircle
/// masks), and on a simulator that lands on the Mac's GPU where those counters
/// do not look. Frame duration is agnostic: a long frame is a long frame
/// whichever unit produced it.
///
/// `NSObject` because `#selector` requires it; `@MainActor` because a
/// `static let shared` of a non-Sendable class is an error under strict
/// concurrency — and a display link's callbacks belong on the main run loop.
@MainActor
final class BenchFrameTimer: NSObject {
    static let shared = BenchFrameTimer()

    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private var deltas: [Double] = []

    func start() {
        link?.invalidate()
        deltas.removeAll(keepingCapacity: true)
        deltas.reserveCapacity(4096)
        last = 0
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    @objc private func tick(_ link: CADisplayLink) {
        if last > 0 { deltas.append(link.timestamp - last) }
        last = link.timestamp
    }

    /// ⚠️ **THE DENOMINATOR IS IN THE LINE.** `frames=0` is a display link that
    /// never ticked — a broken instrument — not a run with nothing to draw, and
    /// the two must never read alike. An empty instrument has already passed for
    /// a clean result four times on this branch.
    func stop() -> String {
        link?.invalidate()
        link = nil
        guard deltas.count > 1 else { return "frames=\(deltas.count) VOID-no-ticks" }
        let sorted = deltas.sorted()
        let mean = deltas.reduce(0, +) / Double(deltas.count)
        let p95 = sorted[min(sorted.count - 1, Int(Double(sorted.count) * 0.95))]
        let nominal = 1.0 / 60.0
        let long = deltas.filter { $0 > nominal * 1.5 }.count
        return String(
            format: "frames=%ld mean=%.2fms p95=%.2fms max=%.2fms long=%ld",
            deltas.count, mean * 1000, p95 * 1000, sorted[sorted.count - 1] * 1000, long
        )
    }
}
#endif
