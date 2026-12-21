#if DEBUG
import UIKit

// The scripted grab, out of `ZoomDismissInteractionController` (#3004) so the
// driver's own file stays under its size baseline.
extension ZoomDismissInteractionController {
    /// Scripted grab for sim recordings (`-maps-demo-grab`): touch injection
    /// is impossible in the simulator, so this walks the exact
    /// begin/update/release path a finger drives — a diagonal drag to
    /// (`peakProgress` × span, `drift` across it), a hold, then a release.
    /// Whether it completes or springs back is decided by the same threshold
    /// logic as a real release. `axis` substitutes for the velocity vetting a
    /// real gesture gets in `gestureRecognizerShouldBegin`.
    func debugPerformGrab(
        peakProgress: CGFloat, verticalDrift: CGFloat = 0, axis: ZoomDismissAxis = .horizontal
    ) async {
        guard let view = pannedView else { return }
        // ⚠️ THE SAME TWO AUTHORITIES A FINGER PASSES, or this script reports on
        // a transition the app would never have run.
        //
        // `gestureRecognizerShouldBegin` cannot be called here — it needs a real
        // recognizer with a velocity — so the two gates that decide whether this
        // driver claims a drag AT ALL are restated. Everything else in that
        // method is about touches and timing; these two are about the post.
        //
        // Without them the harness drove a hero over a landing the hero refuses,
        // filmed it, and called the result the product's behaviour. The card
        // close is what a finger gets there, and it was never once measured.
        guard DismissalArbiter.heroCarries(
            kind: destination?.zoomDismissalKind, landingAcceptsHero: source?.zoomLandingAcceptsHero,
            landingTakesTextPage: source?.zoomLandingTakesTextPage
        ) else {
            print("[zoom-live] scripted grab DECLINED"
                + " kind=\(String(describing: destination?.zoomDismissalKind))"
                + " landingAcceptsHero=\(String(describing: source?.zoomLandingAcceptsHero))")
            return
        }
        activeAxis = axis
        beginGrab()
        let peak = axis.offset(
            along: peakProgress * axis.span(of: view.bounds.size), across: verticalDrift
        )
        let steps = 30
        for step in 1...steps {
            try? await Task.sleep(nanoseconds: 16_000_000)
            let t = CGFloat(step) / CGFloat(steps)
            updateDrag(translation: CGPoint(x: peak.x * t, y: peak.y * t), in: view)
        }
        try? await Task.sleep(nanoseconds: 250_000_000)
        releaseGrab(translation: peak, velocity: .zero, ended: true, in: view)
    }
}
#endif
