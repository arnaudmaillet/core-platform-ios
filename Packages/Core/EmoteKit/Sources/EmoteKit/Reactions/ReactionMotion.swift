import QuartzCore
import UIKit

/// One share of the reaction preview moving on the pace's spring (#3088,
/// `ReactionPace`), frame by frame — the preview's presence, the panel's
/// growth, the rail's stretch — so a finger can take it over at any frame,
/// and a release hands it back at the finger's speed.
///
/// - **Taken over where it stands**: `stop()` keeps the value it had at
///   that instant; `run` from a running spring keeps its speed too, unless
///   one is given (a release's).
/// - **A display link** writes it (`onChange`): the parts it drives live in
///   layers, masks and a blur a `UIView` animation leaves behind, and every
///   part reads the same share on the same frame.
/// - **Its clock is injectable**: tests hold it and `tick()` by hand.
@MainActor
final class ReactionMotion {
    /// The clock the spring runs on: the media time; tests hold their own.
    var clock: () -> CFTimeInterval = { CACurrentMediaTime() }
    /// Each new value, every frame it moves.
    var onChange: ((CGFloat) -> Void)?
    private(set) var value: CGFloat
    private var curve: ReactionSpringCurve?
    private var start: CFTimeInterval = 0
    private var link: CADisplayLink?
    private var completion: (() -> Void)?

    init(value: CGFloat) {
        self.value = value
    }

    /// Whether a spring is running.
    var isRunning: Bool { curve != nil }
    /// Where the running spring goes; nil at rest.
    var target: CGFloat? { curve?.to }
    /// Its speed now (0 at rest), in shares a second.
    var velocity: CGFloat { curve?.velocity(at: clock() - start) ?? 0 }

    /// Springs from where it stands to `target`, 99 % there in `duration`
    /// (`ReactionPace.response(for:)`), at `velocity` (its own speed when
    /// nil); `completion` once there.
    ///
    /// ⚠️ NEVER PAST ITS TARGET: a speed toward it larger than the spring
    /// can stop in the distance left (a fast finger let go near the end)
    /// would carry it past, and a share past 1 or 0 throws every part out;
    /// it is capped there. A speed away from it — a close catching a lift —
    /// is kept: the turn carries it on.
    func run(
        to target: CGFloat, duration: TimeInterval, velocity: CGFloat? = nil, completion: (() -> Void)? = nil
    ) {
        let now = clock()
        let current = curve?.value(at: now - start) ?? value
        let response = ReactionPace.response(for: duration)
        let speed = Self.capped(
            velocity ?? curve?.velocity(at: now - start) ?? 0, from: current, to: target, response: response
        )
        invalidate()
        value = current
        curve = ReactionSpringCurve(from: current, to: target, velocity: speed, response: response)
        start = now
        self.completion = completion
        let link = CADisplayLink(target: Tick(self), selector: #selector(Tick.fire))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    /// `velocity` from `from`, capped so a critically damped spring of
    /// `response` stops at `to` rather than past it.
    static func capped(_ velocity: CGFloat, from: CGFloat, to: CGFloat, response: TimeInterval) -> CGFloat {
        let offset = from - to
        guard velocity * offset < 0 || offset == 0 else { return velocity }
        let limit = CGFloat(2 * Double.pi / max(0.001, response)) * abs(offset)
        return min(max(velocity, -limit), limit)
    }

    /// At `value` at once, still.
    func set(_ value: CGFloat) {
        invalidate()
        self.value = value
        onChange?(value)
    }

    /// Stops where it stands now; the completion is dropped.
    func stop() {
        if let curve { value = curve.value(at: clock() - start) }
        invalidate()
    }

    /// One frame: the value now, or the rest and the completion once
    /// settled.
    func tick() {
        guard let curve else { return }
        let elapsed = clock() - start
        guard !curve.isSettled(at: elapsed) else {
            let done = completion
            invalidate()
            value = curve.to
            onChange?(value)
            done?()
            return
        }
        value = curve.value(at: elapsed)
        onChange?(value)
    }

    #if DEBUG
    /// At its end at once, its completion run. Tests.
    func debugSettle() {
        guard let curve else { return }
        let done = completion
        invalidate()
        value = curve.to
        onChange?(value)
        done?()
    }
    #endif

    private func invalidate() {
        link?.invalidate()
        link = nil
        curve = nil
        completion = nil
    }

    /// The display link's target, weak: a running link does not keep the
    /// motion alive.
    @MainActor
    private final class Tick: NSObject {
        weak var motion: ReactionMotion?

        init(_ motion: ReactionMotion) { self.motion = motion }

        @objc func fire(_ link: CADisplayLink) {
            guard let motion else {
                link.invalidate()
                return
            }
            motion.tick()
        }
    }
}
