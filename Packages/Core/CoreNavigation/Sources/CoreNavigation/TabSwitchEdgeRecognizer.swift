import DesignSystem
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// How a grab in an edge strip starts (#2821): once the finger has moved
/// `decisionDistance` from where it landed, a mostly horizontal move OUTWARD
/// — leftward from the right edge for a trailing exit — is the tab switch;
/// anything else is not (the map's edge zoom takes a vertical start). Pure,
/// for tests.
public struct TabSwitchEdgeStart: Equatable, Sendable {
    public enum Verdict: Equatable, Sendable {
        case undecided
        case exit
        case fail
    }

    /// The first stretch of movement that decides, in points: the edge
    /// zoom's (#2668), so the two read the same start.
    public static let decisionDistance: CGFloat = 8

    public let origin: CGPoint
    public let end: PagerEnd

    public init(origin: CGPoint, end: PagerEnd) {
        self.origin = origin
        self.end = end
    }

    public func verdict(at point: CGPoint) -> Verdict {
        let dx = point.x - origin.x
        let dy = point.y - origin.y
        guard (dx * dx + dy * dy).squareRoot() >= Self.decisionDistance else { return .undecided }
        let outward = end == .leading ? dx : -dx
        return outward > 0 && outward >= abs(dy) ? .exit : .fail
    }

    /// The pull's outward distance at `point`.
    public func distance(at point: CGPoint) -> CGFloat {
        end == .leading ? point.x - origin.x : origin.x - point.x
    }
}

/// A tab root's exit from an edge strip (#2821: the map's right edge, a
/// leftward swipe to Messages). One finger landing in the strip (`inStrip`),
/// decided by its first points (`TabSwitchEdgeStart`); it fails at once
/// anywhere else, so gestures that wait for it are not delayed outside the
/// strip. Once begun it drives `pullTarget` — a `TabSwitchPull` — and the
/// screen's own gestures, waiting for it to fail, are held till the lift.
///
/// It begins only if `pullTarget` takes the pull: with the swipe off, or
/// nothing beside, it fails and the touch is the screen's again.
public final class TabSwitchEdgeRecognizer: UIGestureRecognizer {
    /// Whether a touch-down point (in the recogniser's view) is in the strip.
    public var inStrip: (CGPoint) -> Bool = { _ in false }
    /// Held strongly, as a pager's end-pull holds it: the root's own
    /// `TabSwitchPull`, which keeps the root weakly.
    public var pullTarget: (any PagerEndPullTarget)?
    public let end: PagerEnd
    private var start: TabSwitchEdgeStart?
    private weak var tracked: UITouch?
    /// The last two samples, for the release's velocity.
    private var samples: [(time: TimeInterval, distance: CGFloat)] = []

    public init(end: PagerEnd) {
        self.end = end
        super.init(target: nil, action: nil)
        cancelsTouchesInView = true
        delaysTouchesBegan = false
        delaysTouchesEnded = false
    }

    override public func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if tracked != nil {
            // A second finger: before the decision it is the screen's, after
            // it the switch keeps going alone.
            if state == .possible { state = .failed } else { touches.forEach { ignore($0, for: event) } }
            return
        }
        guard touches.count == 1, let touch = touches.first, inStrip(touch.location(in: view)) else {
            state = .failed
            return
        }
        tracked = touch
        start = TabSwitchEdgeStart(origin: touch.location(in: nil), end: end)
    }

    override public func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked), let start else { return }
        let point = tracked.location(in: nil)
        if state == .possible {
            switch start.verdict(at: point) {
            case .undecided: return
            case .fail:
                state = .failed
                return
            case .exit:
                guard pullTarget?.beginEndPull(end) == true else {
                    state = .failed
                    return
                }
                state = .began
            }
        } else {
            state = .changed
        }
        let distance = max(start.distance(at: point), 0)
        record(distance, at: tracked.timestamp)
        pullTarget?.updateEndPull(end, distance: distance)
    }

    override public func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        guard state != .possible else {
            state = .failed
            return
        }
        pullTarget?.endEndPull(end, velocity: velocity(at: tracked.timestamp))
        state = .ended
    }

    override public func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) {
        guard let tracked, touches.contains(tracked) else { return }
        guard state != .possible else {
            state = .failed
            return
        }
        pullTarget?.cancelEndPull(end)
        state = .cancelled
    }

    override public func reset() {
        super.reset()
        tracked = nil
        start = nil
        samples = []
    }

    private func record(_ distance: CGFloat, at time: TimeInterval) {
        samples.append((time, distance))
        if samples.count > 2 { samples.removeFirst() }
    }

    /// Outward points per second from the last two moves; nothing if the
    /// finger had stopped (a release 0.1 s after the last move).
    private func velocity(at time: TimeInterval) -> CGFloat {
        guard samples.count == 2, time - samples[1].time < 0.1 else { return 0 }
        let span = samples[1].time - samples[0].time
        guard span > 0 else { return 0 }
        return (samples[1].distance - samples[0].distance) / span
    }
}
