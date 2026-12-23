#if DEBUG || LOAD_SUITE
import Instrumentation
import QuartzCore
import UIKit

/// Measures one lap of the endurance journey (#3128): the frames while the
/// map moves, and what the minute cost.
///
/// ⚠️ ITS DISPLAY LINK RUNS ONLY WHILE THE MAP MOVES. A link at 120 Hz over a
/// still map would keep the main thread and the display awake, and heat the
/// phone the journey measures.
@MainActor
final class MapLoadMeter {
    /// Called on each frame of a move, with the seconds since the last.
    private var onFrame: ((Double) -> Void)?
    private var link: CADisplayLink?
    private var last: CFTimeInterval = 0
    private(set) var moving = MapLoadFrames()
    private var startedAt: CFTimeInterval = 0
    private var mainAtStart: Double = 0

    func beginLap() {
        moving = MapLoadFrames()
        startedAt = CACurrentMediaTime()
        mainAtStart = DebugSystemStats.mainThreadSeconds() ?? 0
    }

    /// The main thread's CPU since the lap began, in ms each second.
    var mainThread: Double {
        let elapsed = CACurrentMediaTime() - startedAt
        guard elapsed > 0, let now = DebugSystemStats.mainThreadSeconds() else { return 0 }
        return (now - mainAtStart) / elapsed * 1000
    }

    /// Runs `body` on every display frame until `endMove`, measuring them.
    func beginMove(_ body: @escaping (Double) -> Void) {
        endMove()
        onFrame = body
        last = 0
        let link = CADisplayLink(target: MapLoadTick(self), selector: #selector(MapLoadTick.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func endMove() {
        link?.invalidate()
        link = nil
        onFrame = nil
    }

    fileprivate func tick(_ link: CADisplayLink) {
        defer { last = link.timestamp }
        guard last > 0 else { return }
        let interval = link.timestamp - last
        moving.add(interval, expected: link.targetTimestamp - link.timestamp)
        onFrame?(interval)
    }
}

private final class MapLoadTick: NSObject {
    weak var meter: MapLoadMeter?
    init(_ meter: MapLoadMeter) { self.meter = meter }

    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let meter else { return link.invalidate() }
        meter.tick(link)
    }
}
#endif
