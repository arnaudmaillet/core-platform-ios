import UIKit

/// The danmaku at rest and awake (#2759, the owner on the device,
/// 2026-12-06: "le rendre plus transparent pour eviter qu'il pollue
/// visuellement et le mettre completement opaque que lorsque l'utilisateur
/// interagit/scroll dessus"): the page strip's rule (`SnapMediaPageBarView`)
/// on the band — held back at its resting opacity, at full while a finger
/// is on it and for the strip's wake after it lifts, then back. Its own
/// resting opacity, a little stronger than the strip's (the owner, the same
/// day: "trop transparent par defaut, rend le un peu plus opaque").
///
/// It watches the band's touches with a recognizer of its own that never
/// claims them (`cancelsTouchesInView` off, recognizing alongside every
/// other), so the band's tap and scrub and the page's drags are untouched.
/// It owns the band's `alpha`; the viewer's own bubble opacity (Settings)
/// stays on each bubble and multiplies with it.
@MainActor
final class SnapBandRest: NSObject, UIGestureRecognizerDelegate {
    /// The band's opacity at rest: words, so a little stronger than the
    /// strip's 0.45.
    static let restingOpacity: CGFloat = 0.65
    /// How long it stays awake after the finger lifts: the strip's.
    static let wakeDuration = SnapMediaPageBarView.wakeDuration
    static let wakeFade: TimeInterval = 0.18
    static var restFade: TimeInterval { SnapMediaPageBarView.restFade }

    private weak var band: UIView?
    private let touch = UILongPressGestureRecognizer()
    private var restTimer: Timer?
    /// Whether the band is at full now.
    private(set) var isAwake = false
    /// How much of it shows besides, 1 whole: less while the reaction rail is
    /// up (#3216).
    var dimming: CGFloat = 1 {
        didSet {
            guard dimming != oldValue else { return }
            band?.layer.removeAnimation(forKey: "opacity")
            band?.alpha = opacity
        }
    }
    private var opacity: CGFloat { (isAwake ? 1 : Self.restingOpacity) * dimming }

    init(band: UIView) {
        self.band = band
        super.init()
        touch.minimumPressDuration = 0
        touch.allowableMovement = .greatestFiniteMagnitude
        touch.cancelsTouchesInView = false
        touch.delaysTouchesBegan = false
        touch.delaysTouchesEnded = false
        touch.delegate = self
        touch.addTarget(self, action: #selector(touched(_:)))
        band.addGestureRecognizer(touch)
        band.alpha = Self.restingOpacity
    }

    @objc private func touched(_ recognizer: UILongPressGestureRecognizer) {
        switch recognizer.state {
        case .began: wake()
        case .ended, .cancelled, .failed: scheduleRest()
        default: break
        }
    }

    /// Full at once-ish, held until `scheduleRest`.
    func wake() {
        restTimer?.invalidate()
        restTimer = nil
        guard !isAwake else { return }
        isAwake = true
        fade(duration: Self.wakeFade)
    }

    /// Back to rest after the wake.
    func scheduleRest() {
        restTimer?.invalidate()
        restTimer = Timer.scheduledTimer(withTimeInterval: Self.wakeDuration, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.rest(animated: true) }
        }
    }

    /// At rest: faded there, or at once (a reused cell, a new post).
    func rest(animated: Bool) {
        restTimer?.invalidate()
        restTimer = nil
        isAwake = false
        if animated {
            fade(duration: Self.restFade)
        } else {
            band?.layer.removeAnimation(forKey: "opacity")
            band?.alpha = opacity
        }
    }

    private func fade(duration: TimeInterval) {
        guard let band else { return }
        let alpha = opacity
        // A fade, not a motion: kept under Reduce Motion.
        UIView.animate(
            withDuration: duration, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            band.alpha = alpha
        }
    }

    // MARK: UIGestureRecognizerDelegate

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool { true }

    #if DEBUG
    /// The recognizer it watches the band's touches with. Tests.
    var debugTouch: UILongPressGestureRecognizer { touch }
    #endif
}
