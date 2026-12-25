import QuartzCore

/// A sound's level, faded on one clock (#2769): the pool's audible volume, a
/// song's. Each is one number, so two fades never run at once — a new one finishes the
/// one before it at once (its completion runs) and starts from where it was.
@MainActor
public final class SoundFade {
    private var link: CADisplayLink?
    private var from: Float = 0
    private var to: Float = 0
    private var start: CFTimeInterval = 0
    private var duration: TimeInterval = 0
    private var apply: (@MainActor (Float) -> Void)?
    private var completion: (@MainActor () -> Void)?
    /// The level now.
    public private(set) var level: Float

    public init(level: Float = 0) { self.level = level }

    /// Fades from `level` to `target` over `duration`, through `apply`.
    public func fade(
        to target: Float, over duration: TimeInterval, apply: @escaping @MainActor (Float) -> Void,
        completion: (@MainActor () -> Void)? = nil
    ) {
        finish()
        from = level
        to = target
        self.duration = duration
        self.apply = apply
        self.completion = completion
        start = CACurrentMediaTime()
        guard duration > 0 else { return finish() }
        let link = CADisplayLink(target: SoundFadeTarget(self), selector: #selector(SoundFadeTarget.tick))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    fileprivate func tick() {
        let progress = Float(min(1, (CACurrentMediaTime() - start) / duration))
        level = from + (to - from) * progress
        apply?(level)
        if progress >= 1 { finish() }
    }

    /// Lands the running fade where it was going, now.
    public func finish() {
        link?.invalidate()
        link = nil
        guard let apply else { return }
        level = to
        apply(level)
        self.apply = nil
        let done = completion
        completion = nil
        done?()
    }
}

private final class SoundFadeTarget: NSObject {
    weak var fade: SoundFade?
    init(_ fade: SoundFade) { self.fade = fade }
    @MainActor @objc func tick() { fade?.tick() }
}
