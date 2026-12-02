import Foundation

/// How fast a card's strip moves, and whether that is slow enough for the page
/// in front to play while it moves (#2649).
///
/// The rule: at rest the page in front plays. Moving, it plays once the strip
/// has stayed under `startBelow` for `holdDuration`, and stops again once it
/// goes past `stopAbove` — so a fast coast starts nothing as items pass, and a
/// slow drag lets the viewer watch what they move through.
///
/// ⚠️ TWO THRESHOLDS, NOT ONE. A finger easing a drag hovers around any single
/// speed, and one threshold would start and stop the clip on every wobble. The
/// gap between them and the hold keep a clip that started playing until the
/// strip clearly speeds up.
///
/// Pure: the caller feeds it offsets and times (`CACurrentMediaTime`), so a
/// test drives it with a clock of its own.
struct CardPlaybackSpeed {
    /// Under this speed, points per second, held for `holdDuration`, the page
    /// in front may play.
    static let startBelow: CGFloat = 250
    /// How long, in seconds, the strip stays under `startBelow` before the
    /// page in front plays.
    static let holdDuration: CFTimeInterval = 0.1
    /// Over this speed, points per second, nothing plays off the strip's rest.
    static let stopAbove: CGFloat = 400
    /// The newest sample's weight in the smoothed speed: scroll ticks are
    /// uneven, and a single short tick would read as a burst.
    static let smoothing: CGFloat = 0.5

    /// Whether the strip is slow enough, for long enough, to play the page in
    /// front.
    private(set) var isPlayable = false
    /// The smoothed speed, points per second; nil until two samples exist.
    private(set) var speed: CGFloat?

    private struct Sample {
        let offset: CGFloat
        let time: CFTimeInterval
    }

    private var last: Sample?
    /// When the strip went under `startBelow` and stayed there.
    private var slowSince: CFTimeInterval?

    /// The strip is at `offset` at `time`. Returns whether `isPlayable`
    /// changed — the only moment the host needs to hear about it.
    mutating func track(offset: CGFloat, at time: CFTimeInterval) -> Bool {
        guard let last else {
            self.last = Sample(offset: offset, time: time)
            return false
        }
        let elapsed = time - last.time
        // Two ticks in one frame: the next one measures across both.
        guard elapsed > 0 else { return false }
        let instant = abs(offset - last.offset) / CGFloat(elapsed)
        let smoothed = speed.map { $0 + Self.smoothing * (instant - $0) } ?? instant
        speed = smoothed
        self.last = Sample(offset: offset, time: time)
        if isPlayable {
            guard smoothed > Self.stopAbove else { return false }
            isPlayable = false
            slowSince = nil
            return true
        }
        guard smoothed < Self.startBelow else {
            slowSince = nil
            return false
        }
        // The sample measured the interval since the previous one, so the
        // slow stretch began there.
        let since = slowSince ?? last.time
        slowSince = since
        guard time - since >= Self.holdDuration else { return false }
        isPlayable = true
        return true
    }

    /// No tick has come since the last sample: the strip may be held still
    /// under a finger, which UIKit reports with silence rather than ticks.
    /// Still for `holdDuration` counts as slow. Returns whether `isPlayable`
    /// changed.
    mutating func settle(at time: CFTimeInterval) -> Bool {
        guard !isPlayable, let last, time - last.time >= Self.holdDuration else { return false }
        speed = 0
        slowSince = nil
        isPlayable = true
        return true
    }
}
