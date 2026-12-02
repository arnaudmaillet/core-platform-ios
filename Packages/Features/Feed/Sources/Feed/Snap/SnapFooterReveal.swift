import DesignSystem
import UIKit

/// The page foot (#2651, the owner) as the side list opens over the
/// page (`SnapSideListController`, the leftward swipe, #1425): everything
/// under the page strip — the dark band and the footer (the emote strip and
/// its field, or the danmaku and its placeholder) — fades out, and the strip,
/// edge to edge at rest, narrows back to the content's 16 pt insets. Driven
/// by the list's own progress, so it follows the finger and runs back with
/// it; fully gone by `fadeEnd` of the reveal, so nothing lingers half
/// transparent while the card shrinks.
///
/// ```
///   progress   0 ─────── 0.35 ───────────────── 1
///   footer     1 ╲smooth╱ 0 ───────────────────── 0     (alpha, no touches at 0)
///   strip inset 0 ╱     ╲ 16 pt ───────────────── 16 pt
/// ```
///
/// - A release or a tap that springs the list (`settle`) applies its end
///   pose inside the spring's animation block: the same mapping is then
///   replayed on the spring's timing (`timing`), from where the last pose
///   left it, rather than faded linearly over the whole spring.
/// - Zero everywhere else: a flight, a landing, a page swipe never move the
///   list, and a page configured while it is open takes its pose
///   (`applyColumnLayout`).
@MainActor
enum SnapFooterReveal {
    /// The share of the reveal by which the foot is gone.
    static let fadeEnd: CGFloat = 0.35
    /// The strip's insets once the foot is gone: the content's.
    static let narrowInset: CGFloat = Spacing.lg

    /// 0 at rest … 1 from `fadeEnd` on, eased at both ends (smoothstep).
    static func amount(_ progress: CGFloat) -> CGFloat {
        let t = min(1, max(0, progress / fadeEnd))
        return t * t * (3 - 2 * t)
    }

    /// The foot at the list's `progress`, on `chrome`'s page (the default layout's
    /// media pages only: no footer, nothing to do).
    static func apply(_ progress: CGFloat, to chrome: SnapChromeView) {
        guard let footer = SnapPageFooter.installed(in: chrome), !footer.isHidden else { return }
        let from = footer.revealProgress
        footer.revealProgress = progress
        let amount = amount(progress)
        let ground = chrome.subviews.lazy.compactMap { $0 as? SnapBarGround.GroundView }.first
        footer.isUserInteractionEnabled = amount < 1
        let pose = {
            footer.alpha = 1 - amount
            ground?.alpha = 1 - amount
            footer.stripInset = narrowInset * amount
            // A constant against the chrome's own edges marks only ITS
            // superview: the chrome is told itself.
            chrome.setNeedsLayout()
            chrome.layoutIfNeeded()
        }
        let duration = UIView.inheritedAnimationDuration
        guard duration > 0, let span = timing(from: from, to: progress) else {
            UIView.performWithoutAnimation(pose)
            return
        }
        UIView.animate(
            withDuration: duration * (span.end - span.start), delay: duration * span.start,
            options: [
                .beginFromCurrentState, .allowUserInteraction, .curveEaseInOut,
                .overrideInheritedDuration, .overrideInheritedCurve, .overrideInheritedOptions,
            ],
            animations: pose
        )
    }

    /// When, as shares of a settle's duration, a move from `from` to `to`
    /// crosses the faded range `0…fadeEnd`; nil when it never does. The
    /// spring is read as an ease-out (`1 − (1 − u)³`), close to a 0.9
    /// damping's travel.
    static func timing(from: CGFloat, to: CGFloat) -> (start: CGFloat, end: CGFloat)? {
        let low = min(from, to), high = max(from, to)
        guard high > low, low < fadeEnd else { return nil }
        func share(at value: CGFloat) -> CGFloat {
            let travelled = min(1, max(0, (value - from) / (to - from)))
            return 1 - pow(1 - travelled, 1.0 / 3.0)
        }
        let edges = [share(at: 0), share(at: min(fadeEnd, high))]
        return (edges.min() ?? 0, max(edges.max() ?? 1, (edges.min() ?? 0) + 0.05))
    }
}
