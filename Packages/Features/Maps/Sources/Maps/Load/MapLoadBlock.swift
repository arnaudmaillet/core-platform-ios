#if DEBUG || LOAD_SUITE
import QuartzCore

/// The main thread's longest turn given to posts that come or go, for the load
/// suite (#3238): a batch reconciled, or a frame's cards built and drawn. A
/// frame has 8.3 ms at 120 Hz, the map's own drawing included.
@MainActor
enum MapLoadBlock {
    /// Since the last `take`, in ms.
    private(set) static var worst = 0.0

    static func measure<T>(_ work: () throws -> T) rethrows -> T {
        let started = CACurrentMediaTime()
        defer { worst = max(worst, (CACurrentMediaTime() - started) * 1000) }
        return try work()
    }

    /// The posts that came since the last `take`: a block means nothing over a
    /// map that brought none.
    static var came = 0

    /// The worst and the posts since the last time, forgotten.
    @discardableResult
    static func take() -> (worst: Double, came: Int) {
        defer { (worst, came) = (0, 0) }
        return (worst, came)
    }
}
#endif
