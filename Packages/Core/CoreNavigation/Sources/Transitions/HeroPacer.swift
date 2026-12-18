import LaunchArguments
import UIKit

/// Where a hero landing's property animator keeps its clock: on a view the
/// hero owns (#3004).
///
/// ⚠️ A LANDING'S ANIMATOR ENDS WHEN ONE LAYER LOSES ONE ANIMATION. A running
/// `UIViewPropertyAnimator` keeps its progress in one extra animation that
/// UIKit adds to ONE of the layers it animates, taken from its set of animated
/// views (not the first one the block writes, and a different one from run
/// to run). A landing animates everything inside keyframes
/// (`ZoomLandingBounce.land`), so that clock is the only animation the
/// animator itself waits on: when it stops, for any reason, the animator reads
/// as stopped, runs its completions and FINALIZES every animation it started,
/// at the end. (A block without keyframes waits on all its animations: the
/// grab's way back to the page, its clock taken the same way in a test run,
/// flew on.)
///
/// A grab's landing animates the page with the card (the page rides the
/// card's curve, `ZoomDismissState`), so the clock sat on the page's comment
/// ticker, caption, author row, avatar, video view or glass — recorded on 40
/// scripted releases in the simulator, the card itself only twice. A page
/// view stopping its own animations, or the luminance tracker of the page's
/// glass resetting itself, then ended the flight: the card flew one or two
/// frames and cut to the tile. Filmed on the device (the owner's recording,
/// 1.40 s: the page, one frame of the card, the grid) and logged there
/// (`[release]` at the tile 24–34 ms after the release, 2 grabs in 29); caught
/// in the simulator: the clock's `animationDidStop(finished: false)` on the
/// page's glass, then every animation of the landing removed in the same pass.
///
/// So a landing's animator gets a FIRST block that animates this view alone:
/// UIKit puts the clock on the first animation it adds, so it lives on a view
/// nothing but the hero touches, and the page's own churn can no longer end
/// the flight (`DismissDragCatchTests.aLandingFliesWhenThePageDropsItsAnimations`).
final class HeroPacer: UIView {
    /// Paces `animator` on a pacer of its own in `host` — a view of the flight
    /// that goes with it (its dim) —, removed when the animator ends. Call it
    /// before any other `addAnimations`: the clock goes on the first.
    static func pace(_ animator: UIViewPropertyAnimator, in host: UIView) {
        let pacer = HeroPacer(frame: CGRect(x: 0, y: 0, width: 1, height: 1))
        host.insertSubview(pacer, at: 0)
        animator.addAnimations { pacer.alpha = 0.5 }
        #if DEBUG
        let start = CACurrentMediaTime()
        let duration = animator.duration
        #endif
        animator.addCompletion { position in
            pacer.removeFromSuperview()
            #if DEBUG
            // A leg that reached its end in a fraction of its duration was cut,
            // unless a hand scrubbed it there.
            let elapsed = CACurrentMediaTime() - start
            if position == .end, elapsed < duration * 0.6, LaunchArgument.zoomLiveLog.isPassed() {
                print(String(format: "[hero-pace] ⚠️ an animator reached its end after %.3f s of %.3f s",
                             elapsed, duration))
            }
            #endif
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        isAccessibilityElement = false
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
