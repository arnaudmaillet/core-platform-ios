import UIKit

/// How far the keys have carried a composer up, as UIKit animates them
/// (#3170): one spring per move, each ADDED to the ones still running, which
/// is what UIKit does when the keys turn round halfway. Pure, for tests.
///
/// UIKit's keyboard curve (7) is a critically damped spring — read off the
/// keyboard guide's own animation, iOS 27.2: mass 1, stiffness 555.03,
/// damping 47.12 over 0.3833 s — cut at its duration.
struct KeysPath: Equatable {
    struct Move: Equatable {
        /// `CACurrentMediaTime()` as the keys were told to go.
        var start: CFTimeInterval
        /// Points up; down is negative.
        var delta: CGFloat
        var duration: TimeInterval
    }

    private(set) var moves: [Move] = []

    /// The spring's frequency times its duration (23.56 × 0.3833).
    private static let phase = 9.03

    /// A move's share done `elapsed` after its start.
    static func progress(_ elapsed: TimeInterval, of duration: TimeInterval) -> CGFloat {
        // A start plus a duration, less that start, can fall a hair short of the
        // duration: the spring's cut end, 0.4 pt off, was then kept at rest.
        guard elapsed < duration - 1e-6 else { return 1 }
        guard elapsed > 0 else { return 0 }
        let x = phase * elapsed / duration
        return CGFloat(1 - (1 + x) * exp(-x))
    }

    /// Where the keys will have carried it once every move is over.
    var target: CGFloat { moves.reduce(0) { $0 + $1.delta } }

    /// When the last move is over.
    var end: CFTimeInterval { moves.map { $0.start + $0.duration }.max() ?? 0 }

    func rise(at time: CFTimeInterval) -> CGFloat {
        moves.reduce(0) { $0 + $1.delta * Self.progress(time - $1.start, of: $1.duration) }
    }

    /// The keys go to `height` points up the screen, wherever they stand.
    mutating func move(to height: CGFloat, at start: CFTimeInterval, duration: TimeInterval) {
        let delta = height - target
        // What is over counts as one step.
        let over = moves.filter { $0.start + $0.duration <= start }
        moves.removeAll { $0.start + $0.duration <= start }
        let done = over.reduce(0) { $0 + $1.delta }
        if done != 0 { moves.insert(Move(start: start, delta: done, duration: 0), at: 0) }
        if delta != 0 { moves.append(Move(start: start, delta: delta, duration: duration)) }
    }

    /// How far over its ride on the keys the composer's field stands: held at
    /// its place in the bar, `slack` over where the resting keys would put
    /// it, until the keys reach it. Zero from there on: a constant distance.
    func lift(slack: CGFloat, at time: CFTimeInterval) -> CGFloat {
        max(0, slack - max(0, rise(at: time)))
    }

    /// When the keys on their way down leave the field in the bar: from there
    /// on its lift grows. `time` itself when it stands there already.
    func landing(slack: CGFloat, from time: CFTimeInterval) -> CFTimeInterval {
        let steps = max(1, Int(((end - time) * 240).rounded(.up)))
        let times = (0...steps).map { time + (end - time) * Double($0) / Double(steps) }
        return times.first { rise(at: $0) <= slack } ?? max(time, end)
    }

    /// `lift`, sampled from `start` to the end of the moves.
    func lifts(slack: CGFloat, from start: CFTimeInterval) -> [CGFloat] {
        let steps = max(1, Int(((end - start) * 120).rounded(.up)))
        return (0...steps).map { step in
            lift(slack: slack, at: start + (end - start) * Double(step) / Double(steps))
        }
    }
}
