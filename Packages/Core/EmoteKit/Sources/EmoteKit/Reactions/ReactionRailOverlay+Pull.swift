import DesignSystem
import UIKit

/// The pull into the full panel (#3078), Telegram's (`ReactionPanelPull`
/// has the measures): a downward drag — the long press's finger carrying
/// on, or a new touch on the dimmed page or on the rail — moves the ♥ down
/// with the scroll view's resistance and stretches the rail after it, both
/// ways, 1:1 with the finger; past the threshold the card grows, lifted
/// short of it everything springs back. Reduce Motion: nothing stretches;
/// the threshold's travel cross-fades the rail into the panel.
extension ReactionRailOverlay {
    /// A pull may start: the rail is up, offers the panel, and the panel is
    /// not up yet.
    var canPull: Bool { isPresented && !isClosing && !isExpanded && showsExpandButton }

    /// The pull's model for this window.
    var pullModel: ReactionPanelPull { ReactionPanelPull(dimension: host.bounds.height) }

    // MARK: - Fingers

    /// Follows the press's own recogniser while its finger stays down: its
    /// carrying on downward is the pull.
    func follow(_ finger: UIGestureRecognizer) {
        guard finger.state == .began || finger.state == .changed else { return }
        stopFollowingFinger()
        followedFinger = finger
        fingerStartY = finger.location(in: host).y
        fingerSamples = []
        finger.addTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
    }

    func stopFollowingFinger() {
        followedFinger?.removeTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
        followedFinger = nil
    }

    func fingerChanged(_ finger: UIGestureRecognizer) {
        guard finger === followedFinger else { return }
        let y = finger.location(in: host).y
        switch finger.state {
        case .began, .changed:
            fingerSamples = Array((fingerSamples + [(y, CACurrentMediaTime())]).suffix(4))
            pullMoved(by: y - fingerStartY)
        default:
            let velocity = fingerVelocity()
            stopFollowingFinger()
            pullEnded(velocity: velocity)
        }
    }

    /// The followed finger's downward speed at its lift, from its last
    /// moves (a long press reports none of its own); 0 if it rested.
    private func fingerVelocity() -> CGFloat {
        guard let last = fingerSamples.last, let first = fingerSamples.first,
              last.time > first.time, CACurrentMediaTime() - last.time < 0.1 else { return 0 }
        return (last.y - first.y) / CGFloat(last.time - first.time)
    }

    func panChanged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began, .changed:
            pullMoved(by: pan.translation(in: host).y)
        case .ended:
            pullEnded(velocity: pan.velocity(in: host).y)
        default:
            pullEnded(velocity: 0)
        }
    }

    // MARK: - The pull

    /// The finger is `translation` points below where the pull began
    /// (negative: back above it).
    func pullMoved(by translation: CGFloat) {
        guard canPull else { return }
        if pullBase == nil { beginPull() }
        pullTravel = max(0, (pullBase ?? 0) + translation)
        let model = pullModel
        if model.crossesThreshold(travel: pullTravel) {
            pullBase = nil
            expand(fromPull: true)
            return
        }
        guard !reducesMotion() else { return }
        applyStretch(model.offset(forTravel: pullTravel))
    }

    /// A pull starts, from where the rail stands (mid-spring, it goes on
    /// from there).
    private func beginPull() {
        springBack.stop()
        pullBase = pullModel.travel(forOffset: rail.stretch)
        preparePanel()
    }

    /// The finger lifted, moving `velocity` points per second down.
    func pullEnded(velocity: CGFloat) {
        guard pullBase != nil else { return }
        pullBase = nil
        guard canPull else { return }
        if pullModel.opensOnRelease(travel: pullTravel, velocity: velocity) {
            expand(fromPull: true)
        } else {
            springBackToRest()
        }
    }

    /// The rail stretched `offset` down and the ♥ moved with it.
    func applyStretch(_ offset: CGFloat) {
        rail.setStretch(offset)
        rail.frame.size = rail.railSize
        lifted.frame = liftedRest.offsetBy(dx: 0, dy: max(0, offset))
    }

    /// Lifted short of the threshold: the rail and the ♥ spring back.
    private func springBackToRest() {
        pullTravel = 0
        let from = rail.stretch
        guard from > 0 else { return }
        springBack.run(
            from: from, response: ReactionPanelGrowth.springBackResponse,
            step: { [weak self] value in self?.applyStretch(value) },
            completion: { [weak self] in self?.applyStretch(0) }
        )
    }

    #if DEBUG
    /// The finger's travel at the threshold in this window. Tests, the demo.
    public var debugThresholdTravel: CGFloat { pullModel.thresholdTravel }
    /// A finger's pull, as the overlay's pan reports it. Tests, the demo.
    public func debugPull(by translation: CGFloat) { pullMoved(by: translation) }
    /// Its lift, `velocity` points per second down. Tests, the demo.
    public func debugEndPull(velocity: CGFloat = 0) { pullEnded(velocity: velocity) }
    /// A scripted pull for the demo: down to `translation` over `duration`,
    /// eased, then lifted when `releases`.
    public func debugScriptPull(to translation: CGFloat, over duration: TimeInterval, releases: Bool) {
        Task { @MainActor [weak self] in
            let start = CACurrentMediaTime()
            while let self, self.isPresented {
                let progress = min(1, (CACurrentMediaTime() - start) / max(0.01, duration))
                self.pullMoved(by: translation * CGFloat(progress * progress * (3 - 2 * progress)))
                guard progress < 1 else { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            if releases { self?.pullEnded(velocity: 0) }
        }
    }
    #endif
}

/// A critically damped spring back to zero, frame by frame (a display
/// link): the rail's stretch lives in layers a `UIView` animation leaves
/// behind.
@MainActor
final class ReactionSpring: NSObject {
    private var link: CADisplayLink?
    private var start: CFTimeInterval = 0
    private var from: CGFloat = 0
    private var omega: Double = 1
    private var step: ((CGFloat) -> Void)?
    private var completion: (() -> Void)?

    var isRunning: Bool { link != nil }

    /// From `value` to zero over a spring of `response`, `step` each frame.
    func run(
        from value: CGFloat, response: TimeInterval,
        step: @escaping (CGFloat) -> Void, completion: @escaping () -> Void
    ) {
        stop()
        from = value
        omega = 2 * Double.pi / max(0.01, response)
        start = CACurrentMediaTime()
        self.step = step
        self.completion = completion
        let link = CADisplayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        step = nil
        completion = nil
    }

    @objc private func tick() {
        let phase = omega * (CACurrentMediaTime() - start)
        let value = from * CGFloat((1 + phase) * exp(-phase))
        guard abs(value) > 0.25 else {
            let done = completion
            stop()
            done?()
            return
        }
        step?(value)
    }
}
