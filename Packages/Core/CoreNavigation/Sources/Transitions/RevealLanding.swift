import UIKit

/// How the text window lands on its source: #2646's travel and bounce, apart,
/// on the reveal's own clock (#2653).
///
/// ⚠️ A SPRING ON THE MASK'S FRAME SQUASHED THE BUBBLE ON ONE AXIS. Both closes
/// — the tap-back (`RevealPopAnimator`) and the released grab
/// (`RevealDismissInteractionController`) — flew the window's `mask.frame` home
/// on the reveal's spring (damping 0.78), and a spring overshoots by a share of
/// each value's own travel (`ZoomLandingBounce`). A full-height page closing
/// onto a small or wide landing travels far more in height than in width.
/// Sampled on the simulator, a place page closing onto its 44 pt text marker
/// (830 pt down, 358 across) dipped to 36.9 × 27.6, 84 % × 63 %, 1.34 times
/// wider than tall; the released grab to 38.8 × 31.8 (1.22). The rounded
/// text bubble (about 291 × 74) loses the same ~16 pt off its height and
/// ~2 pt off its width (`dev/reveal-landing-2653/`).
///
/// So the close lands as the zoom hero does since #2646:
/// - **the travel** (the mask's frame and corner, the page, the stand-in, the
///   dim, the depth, the destination's ground and veil) takes the first
///   `ZoomLandingBounce.arrival` of the progress, on `curve`, which never
///   passes 1, and stops on the source's rect;
/// - **the bounce** is `ZoomLandingBounce`'s: one dip constant at a tap, deeper
///   for a fling, none under Reduce Motion. It is drawn as a uniform scale of
///   the whole window around the landed window's centre: the HOST, whose mask
///   is the window and which holds the page and the stand-in, and a stand-in
///   that overhangs the window from beside it. The drawn shape is the source's
///   own at every frame from the arrival on.
///
/// `curve` is the reveal's own fit (`dev/reveal-landing-2653/fit.py`): it
/// follows the old spring's rise and reaches the arrival at 0.239 s of
/// 0.55 s, where that spring first touched the bubble. The hand-off's fades,
/// scheduled against the spring's visible window
/// (`RevealStage.springVisibleFraction`), meet the window where they always
/// did, and the close ends, and hands off, when it always did.
@MainActor
enum RevealLanding {
    /// The landing's timing, as cubic control points: off the mark as gently as
    /// the old spring, never past 1.
    static let curve = (CGPoint(x: 0.3, y: 0.475), CGPoint(x: 0, y: 1))

    static var timing: UICubicTimingParameters { ZoomLandingBounce.timing(curve) }

    /// The bounce a close earns: `ZoomLandingBounce.tapVelocity` at a tap-back
    /// (exactly `ZoomLandingBounce.dip`), the hand's release speed for a grab
    /// (`ZoomTransitionGeometry.springVelocity`). Reduce Motion gets none.
    static func bounce(springVelocity: CGFloat = ZoomLandingBounce.tapVelocity) -> ZoomLandingBounce {
        ZoomLandingBounce(springVelocity: springVelocity, reducesMotion: HeroMotionPolicy.reducesMotion())
    }

    /// The landing, from inside its animation block (a property animator on
    /// `timing`): `travel` poses the closed state over the first `arrival` of
    /// the progress, then `host` dips around the centre of `window` (the
    /// landed mask, in the host's own space) and comes back, with `beside` (a
    /// stand-in mounted next to the host, framed on the window) wearing the same
    /// scale around its own centre, which is the window's at the landing.
    ///
    /// The scale rides `transform`, which no pose writes on the host, and ends
    /// at identity, so the hand-off sees the window exactly on the bubble.
    static func land(
        with bounce: ZoomLandingBounce, host: UIView, onto window: CGRect, beside: UIView?,
        travel: @escaping () -> Void
    ) {
        // The transform applies about the host's anchor, its bounds' centre.
        let pivot = CGPoint(x: window.midX - host.bounds.midX, y: window.midY - host.bounds.midY)
        bounce.land(travel: travel) { scale in
            host.transform = CGAffineTransform(translationX: pivot.x, y: pivot.y)
                .scaledBy(x: scale, y: scale)
                .translatedBy(x: -pivot.x, y: -pivot.y)
            beside?.transform = CGAffineTransform(scaleX: scale, y: scale)
        }
    }

    /// The stand-in that needs its own scale: one mounted beside the host
    /// (`RevealStage.mountDismissStandIn`). One inside it rides the host's.
    static func standInBeside(_ standIn: UIView?, host: UIView) -> UIView? {
        standIn?.superview === host ? nil : standIn
    }

    /// `rect`, in `layer`'s own coordinates, where it is DRAWN in the
    /// superlayer's: through the layer's position, anchor and transform. What
    /// the probe logs and the release's settle watch reads: the window's frame
    /// alone leaves the bounce out.
    static func drawn(_ rect: CGRect, through layer: CALayer) -> CGRect {
        let bounds = layer.bounds
        let pivot = CGPoint(
            x: bounds.minX + layer.anchorPoint.x * bounds.width,
            y: bounds.minY + layer.anchorPoint.y * bounds.height
        )
        return rect.offsetBy(dx: -pivot.x, dy: -pivot.y)
            .applying(layer.affineTransform())
            .offsetBy(dx: layer.position.x, dy: layer.position.y)
    }

    /// A transform's scale on each axis.
    static func scale(of transform: CGAffineTransform) -> CGPoint {
        CGPoint(x: hypot(transform.a, transform.b), y: hypot(transform.c, transform.d))
    }
}
