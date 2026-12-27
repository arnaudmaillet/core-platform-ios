import UIKit

/// The one way a skeleton leaves and its content arrives (charter P10): a
/// cross-fade, never a pop.
///
/// ⚠️ **FOUR SCREENS WROTE THIS ANIMATION BEFORE IT LIVED HERE** — the media
/// picker, Notifications, the Search people page, the conversation list —
/// each with its own duration and its own idea of whether the bones are
/// hidden or removed afterwards. One helper, one duration, and a screen
/// that reimplements it is a review comment.
///
/// Four shapes:
///
/// - `fadeOut(removing:)` when the skeleton is a view laid over the content
///   (the common case): it fades to clear and is then hidden, or removed
///   when it is never coming back (a grid of shimmering layers under the
///   content would keep animating for nothing).
/// - `crossfade(to:)` when the skeleton and the content are two views that
///   swap: both animate in the one block, so there is no frame with neither.
/// - `crossfadeSkeleton(swapping:)` when the skeleton is cells of the
///   content's own list (P9): the view cross-dissolves while `swap` replaces
///   the bone rows with the real ones, at the same duration.
/// - `UIView.revealRedacted(_:completion:)` when the skeleton is bones laid
///   over a real view's own parts (a redacted header): `reveal` brings the
///   parts in and the bones out, at the same duration (#1769).
///
/// Both are safe to call when nothing is showing: a hidden skeleton is left
/// alone, and calling twice while the fade runs restarts it from where it is.
public extension UIView {
    /// The settled duration of a skeleton's exit.
    static var skeletonFadeDuration: TimeInterval { MotionPace.duration(of: .element, .arriving, today: 0.25) }

    /// Fades this view (the skeleton) out; hides it afterwards, or removes
    /// it from its superview when `removing`.
    func fadeOutSkeleton(removing: Bool = false) {
        guard !isHidden, superview != nil else { return }
        UIView.animate(withDuration: Self.skeletonFadeDuration, delay: 0, options: [.beginFromCurrentState]) {
            self.alpha = 0
        } completion: { _ in
            // A reveal that started while the fade ran has already put the
            // alpha back; leave it.
            guard self.alpha == 0 else { return }
            if removing {
                self.removeFromSuperview()
            } else {
                self.isHidden = true
            }
        }
    }

    /// Shows this view (the skeleton) again, whole, for a fresh load.
    func showSkeleton() {
        isHidden = false
        alpha = 1
    }

    /// Fades this view (the skeleton) out while `content` fades in, in one
    /// block: the content is unhidden and brought from clear to opaque.
    func crossfadeSkeleton(to content: UIView) {
        content.isHidden = false
        if content.alpha == 1, isHidden { return }
        content.alpha = 0
        UIView.animate(withDuration: Self.skeletonFadeDuration, delay: 0, options: [.beginFromCurrentState]) {
            self.alpha = 0
            content.alpha = 1
        } completion: { _ in
            guard self.alpha == 0 else { return }
            self.isHidden = true
        }
    }

    /// Cross-dissolves this view (a list whose skeleton is its own cells)
    /// while `swap` replaces the bone rows with the content — typically a
    /// diffable apply without animated differences. Off screen there is
    /// nothing to see, and `swap` runs at once.
    func crossfadeSkeleton(swapping swap: @escaping () -> Void) {
        guard window != nil else {
            swap()
            return
        }
        UIView.transition(with: self, duration: Self.skeletonFadeDuration, options: .transitionCrossDissolve, animations: swap)
    }

    /// Runs `reveal` — the redacted parts to opaque, their bones to clear —
    /// as a skeleton's exit, then `completion` (whether it finished).
    static func revealRedacted(_ reveal: @escaping () -> Void, completion: ((Bool) -> Void)? = nil) {
        UIView.animate(
            withDuration: skeletonFadeDuration, delay: 0, options: [.beginFromCurrentState, .curveEaseInOut],
            animations: reveal, completion: completion
        )
    }
}
