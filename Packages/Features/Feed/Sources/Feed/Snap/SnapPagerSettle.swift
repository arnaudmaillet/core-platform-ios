import QuartzCore
import UIKit

/// A text page's drive settling onto its page (#2864): the pager's offset
/// moved FRAME BY FRAME, on the curve `UIView.animate` would use, as a
/// scroll moves it.
///
/// ⚠️ NEVER THE PAGER'S OFFSET INSIDE AN ANIMATION BLOCK. The settle used to
/// set `contentOffset` inside `UIView.animate`: the collection view took the
/// target offset at once and laid out for it, so the page being left was no
/// longer in its visible rect and went back to the reuse pool on the
/// animation's first frame — while the pixels still showed it sliding up. It
/// turned black at once (`-snap-fling-drive`). Stepped by a display link,
/// every frame's offset is a real one: both pages stay as long as either
/// shows, exactly as under a finger or UIKit's own deceleration.
///
/// The curve is a cubic Bézier with its control points inside [0, 1], so the
/// offset never passes the page, and the last frame puts it exactly on the
/// page (#2855: a settle cut short of its page jumped when it ended).
///
/// Someone else moving the pager (a finger, a repoint) ends the settle where
/// it is, unfinished: the settle never fights another owner of the offset.
@MainActor
final class SnapPagerSettle {
    /// `UIView.AnimationCurve`'s own control points, or a cubic of the
    /// caller's (`SnapSharpSettle.curve`, #3052) — its handles inside
    /// [0, 1], so it never passes the page either.
    enum Curve {
        case easeOut
        case easeInOut
        case cubic(x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat)

        /// The fraction of the way travelled at `progress` of the time.
        func value(at progress: CGFloat) -> CGFloat {
            switch self {
            case .easeOut: Self.bezier(x1: 0, y1: 0, x2: 0.58, y2: 1, at: progress)
            case .easeInOut: Self.bezier(x1: 0.42, y1: 0, x2: 0.58, y2: 1, at: progress)
            case let .cubic(x1, y1, x2, y2): Self.bezier(x1: x1, y1: y1, x2: x2, y2: y2, at: progress)
            }
        }

        /// A unit cubic Bézier from (0, 0) to (1, 1): `y` where `x` is
        /// `progress`, `x(t)` solved by Newton's method and bisection.
        private static func bezier(
            x1: CGFloat, y1: CGFloat, x2: CGFloat, y2: CGFloat, at progress: CGFloat
        ) -> CGFloat {
            let x = min(max(progress, 0), 1)
            func curve(_ param: CGFloat, _ p1: CGFloat, _ p2: CGFloat) -> CGFloat {
                let rest: CGFloat = 1 - param
                let first: CGFloat = 3 * rest * rest * param * p1
                let second: CGFloat = 3 * rest * param * param * p2
                return first + second + param * param * param
            }
            func slope(_ param: CGFloat, _ p1: CGFloat, _ p2: CGFloat) -> CGFloat {
                let rest: CGFloat = 1 - param
                let first: CGFloat = 3 * rest * rest * p1
                let second: CGFloat = 6 * rest * param * (p2 - p1)
                return first + second + 3 * param * param * (1 - p2)
            }
            var param = x
            for _ in 0..<8 {
                let error = curve(param, x1, x2) - x
                if abs(error) < 1e-6 { return curve(param, y1, y2) }
                let slopeAt = slope(param, x1, x2)
                guard abs(slopeAt) > 1e-6 else { break }
                param = min(max(param - error / slopeAt, 0), 1)
            }
            var low: CGFloat = 0
            var high: CGFloat = 1
            param = x
            for _ in 0..<32 {
                let value = curve(param, x1, x2)
                if abs(value - x) < 1e-6 { break }
                if value < x { low = param } else { high = param }
                param = (low + high) / 2
            }
            return curve(param, y1, y2)
        }
    }

    private struct Run {
        weak var pager: UIScrollView?
        let from: CGFloat
        let to: CGFloat
        let start: CFTimeInterval
        let duration: TimeInterval
        let curve: Curve
        let completion: (Bool) -> Void
        /// The offset the settle set last: any other is someone else's.
        var placed: CGFloat
    }

    private var active: Run?
    private var link: CADisplayLink?
    /// The time a frame is read against; a test injects its own.
    var now: () -> CFTimeInterval = CACurrentMediaTime
    /// Whether a display link steps the settle; a test steps it by hand
    /// (`step(at:)`).
    var stepsItself = true

    /// Whether a settle is under way.
    var isRunning: Bool { active != nil }
    /// When the settle under way started, for a test stepping it.
    var startTime: CFTimeInterval? { active?.start }

    /// Moves `pager` to `target` over `duration` on `curve`, a frame at a
    /// time; `completion(true)` once it is there, `(false)` if it stopped
    /// before. A settle under way stops first.
    func run(
        _ pager: UIScrollView, to target: CGFloat, duration: TimeInterval, curve: Curve,
        completion: @escaping (Bool) -> Void
    ) {
        stop()
        let from = pager.contentOffset.y
        active = Run(
            pager: pager, from: from, to: target, start: now(), duration: duration,
            curve: curve, completion: completion, placed: from
        )
        guard stepsItself else { return }
        let link = CADisplayLink(target: Ticker(self), selector: #selector(Ticker.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// Stops the settle under way where it shows, unfinished.
    func stop() {
        guard let ended = active else { return }
        end()
        ended.completion(false)
    }

    /// The frame shown at `time`.
    func step(at time: CFTimeInterval) {
        guard var current = active, let pager = current.pager else {
            stop()
            return
        }
        // A finger, a repoint: the offset is someone else's now.
        guard abs(pager.contentOffset.y - current.placed) <= 0.5 else {
            stop()
            return
        }
        let progress = current.duration > 0 ? CGFloat((time - current.start) / current.duration) : 1
        if progress >= 1 {
            end()
            pager.contentOffset.y = current.to
            current.completion(true)
            return
        }
        let offset = current.from + (current.to - current.from) * current.curve.value(at: progress)
        current.placed = offset
        active = current
        pager.contentOffset.y = offset
    }

    private func end() {
        active = nil
        link?.invalidate()
        link = nil
    }

    /// The link's target: weak, so the link never keeps the settle alive.
    /// Main-actor: the link is scheduled on the main run loop.
    @MainActor
    private final class Ticker: NSObject {
        private weak var settle: SnapPagerSettle?
        init(_ settle: SnapPagerSettle) { self.settle = settle }

        @objc func tick(_ link: CADisplayLink) {
            guard let settle else {
                link.invalidate()
                return
            }
            settle.step(at: link.targetTimestamp)
        }
    }
}
