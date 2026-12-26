import UIKit

/// How far up a screen's bottom edge — the blur at its foot,
/// `BottomEdgeBlurView` — reaches (#2947, the owner 2026-12-15). A screen
/// declares it beside its ground (`GroundedScreen`) and its top edge
/// (`applyTopEdge(for:)`); the stack it joins applies it
/// (`ChevronBackNavigationController`), alongside the push and the pop.
@MainActor
public enum ScreenBottomEdge {
    /// The status band's height, mirrored at the foot (#1002): 62 pt on an
    /// iPhone with a Dynamic Island. Every screen's default.
    case standard
    /// Behind `view`: from the screen's foot to `margin` above the view's
    /// top. The band tracks the view's frame — it moves, folds, fades and
    /// hides with it — rather than a height in points that drifts when the
    /// view moves. What must read on the blur (the map row's first names,
    /// #2947) sits in the view, which stays sharp over it.
    case behind(UIView, margin: CGFloat)
    /// The screen's own bar stands at the foot and wears its edge
    /// (`SoftBottomEdge`), UNDER the bar. The stack's band lies over the
    /// screens, bar included: it blurred the lower third of a conversation's
    /// writing row (the owner's capture, 2026-12-26, #3160). It goes.
    case underOwnBar

    /// Whether this is the default: what `BottomEdgeGuardTests` lists the
    /// exceptions to.
    public var isStandard: Bool {
        if case .standard = self { return true }
        return false
    }
}

/// A screen stating how far up its bottom edge reaches (#2947). A screen
/// that states nothing is `.standard`; `BottomEdgeGuardTests` (RepoGuards)
/// lists every screen that states something else, with its reason.
///
/// ⚠️ A SCREEN NEVER INSTALLS OR MOVES A BAND ITSELF. The stack reads the
/// declaration of its screen on top as it pushes, pops, is re-set and
/// appears (`BottomEdgeBlurView.follow(_:alongside:)`).
@MainActor
public protocol BottomEdgeDeclaring: UIViewController {
    var bottomEdge: ScreenBottomEdge { get }
}

public extension UIViewController {
    /// What this screen declares (`BottomEdgeDeclaring`), or `.standard`.
    var declaredBottomEdge: ScreenBottomEdge {
        (self as? BottomEdgeDeclaring)?.bottomEdge ?? .standard
    }

    /// What this screen declares has changed while it is up (a bar came to its
    /// foot, or left it): its stack reads it again.
    func setNeedsBottomEdgeUpdate() {
        guard let stack = navigationController, stack.topViewController === self else { return }
        BottomEdgeBlurView.installed(in: stack)?.follow(self, alongside: stack.transitionCoordinator)
    }
}

/// An edge band's strength (its effect's opacity, 0…1) taken to `target`:
/// alongside `coordinator`'s transition when it is animated — an
/// interactive pop's finger drives it, and it goes back to `current` if the
/// transition is cancelled — at once otherwise. The one rule both edges
/// follow (`StatusBarBlurView`, #2827; `BottomEdgeBlurView`, #2947).
/// `effect` is the view whose opacity `set` changes.
///
/// ⚠️ UIKIT LEAVES THE FADE BEHIND after a post is dragged closed on the map
/// (2026-12-26, iOS 27.2): stopped at its start on the layer, so the stack's
/// band stayed drawn over the row's own, and the app never counted as idle. The
/// band's own fade takes over as the finger commits, from where the band is
/// drawn (the owner: « je préfère un fondu »): it goes during the landing, as
/// it does when Back closes the post. The system's own swipe back runs its
/// fade to the end, and keeps it. The completion ends whatever is left.
@MainActor
func followEdgeStrength(
    of effect: UIView, from current: CGFloat, to target: CGFloat,
    alongside coordinator: UIViewControllerTransitionCoordinator?,
    set: @escaping @MainActor (CGFloat) -> Void
) {
    let target = min(max(target, 0), 1)
    guard target != current else { return }
    guard let coordinator, coordinator.isAnimated else {
        set(target)
        return
    }
    let handover = EdgeFadeHandover(effect: effect, target: target, set: set)
    coordinator.animate(
        alongsideTransition: { _ in set(target) },
        completion: { context in
            guard context.isCancelled else { return handover.takeOver() }
            effect.layer.removeAllAnimations()
            set(current)
        }
    )
    guard coordinator.isInteractive else { return }
    coordinator.notifyWhenInteractionChanges { context in
        guard !context.isInteractive, !context.isCancelled else { return }
        // A turn later: this runs inside UIKit's own report of the release.
        DispatchQueue.main.async { handover.takeOverIfStopped() }
    }
}

/// The band's own fade, in place of the one UIKit was driving; once.
@MainActor
private final class EdgeFadeHandover {
    private weak var effect: UIView?
    private let target: CGFloat
    private let set: @MainActor (CGFloat) -> Void
    private var isDone = false

    init(effect: UIView, target: CGFloat, set: @escaping @MainActor (CGFloat) -> Void) {
        self.effect = effect
        self.target = target
        self.set = set
    }

    /// At the release: only from a fade that no longer runs.
    func takeOverIfStopped() {
        guard effect?.layer.animation(forKey: "opacity")?.speed == 0 else { return }
        takeOver()
    }

    /// Fades from the drawn opacity; nothing if no fade is left on the band.
    func takeOver() {
        guard !isDone else { return }
        isDone = true
        guard let layer = effect?.layer, layer.animationKeys()?.isEmpty == false,
              let drawn = layer.presentation()?.opacity else { return }
        layer.removeAllAnimations()
        UIView.performWithoutAnimation { set(CGFloat(drawn)) }
        UIView.animate(withDuration: AppearMotion.fadeDuration) { [set, target] in set(target) }
    }
}
