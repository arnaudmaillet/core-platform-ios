import UIKit

/// The launch screen faded out over the shell (#1812, the owner 2026-10-28).
///
/// A hard cut from the launch screen to the shell showed the shell's first
/// layout in one frame. The shell is installed UNDER the launch view instead,
/// laid out, and the launch view fades out over it.
///
/// It once waited for Shots' first post to have its picture, with a 2 s cap.
/// The app opens on the map since #2453: the curtain waits for its first whole
/// frame, `longestHold` at most (#3196, the owner 2026-12-27) — interface and
/// map come in together, and a slow network never looks like a frozen app.
///
/// ⚠️ THE SHELL IS NEVER HIDDEN UNDER IT. The curtain is a view over the
/// shell, never an `isHidden` or `alpha = 0` on it.
@MainActor
public enum LaunchCurtain {
    /// The fade: ease-out, no zoom.
    public static let fadeDuration: TimeInterval = 0.3
    /// The longest the curtain waits for the first screen to be drawn.
    public static let longestHold: TimeInterval = 1

    /// Puts `curtain` over `window`'s new root and fades it out once `drawn`
    /// calls back, or after `longest`; at once without one. It leaves the
    /// window once faded. `owner` (what drives the curtain's own loader,
    /// `LaunchViewController`) lives until then.
    public static func lift(
        _ curtain: UIView, over window: UIWindow, owner: AnyObject, longest: TimeInterval = longestHold,
        when drawn: ((@escaping @MainActor () -> Void) -> Void)? = nil
    ) {
        curtain.frame = window.bounds
        curtain.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        window.addSubview(curtain)
        guard let drawn else { return fade(curtain, owner: owner) }
        var isLifted = false
        let lift: @MainActor () -> Void = {
            guard !isLifted else { return }
            isLifted = true
            fade(curtain, owner: owner)
        }
        drawn(lift)
        DispatchQueue.main.asyncAfter(deadline: .now() + longest) { MainActor.assumeIsolated { lift() } }
    }

    private static func fade(_ curtain: UIView, owner: AnyObject) {
        LaunchTimeline.mark("launch.revealed")
        UIView.animate(withDuration: fadeDuration, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
            curtain.alpha = 0
        } completion: { _ in
            curtain.removeFromSuperview()
            withExtendedLifetime(owner) {}
        }
    }
}
