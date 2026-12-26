import DesignSystem
import UIKit

/// The tab switch's numbers (#2821): where the two screens stand for a pull,
/// and whether a release commits. Pure, for tests.
///
/// The screens stand side by side at full size, `gap` apart, on black: no
/// scale, no shadow, no dim. With no neighbour that way the screen
/// rubber-bands alone, as a scroll view past its end does.
public enum TabSwitchMotion {
    /// Between the two screens, in points (the owner: about 6–8).
    public static let gap: CGFloat = 7
    /// A release past this share of the way commits.
    public static let commitProgress: CGFloat = 0.5
    /// An outward flick this fast commits from anywhere past `flickMinimum`.
    public static let commitVelocity: CGFloat = 500
    /// A flick needs this much of the way behind it, so a twitch at the
    /// start is not a switch.
    public static let flickMinimum: CGFloat = 0.04
    /// The rubber band's stiffness: UIKit's own scroll view constant.
    static let rubberBand: CGFloat = 0.55

    /// The whole way: one screen and the gap.
    public static func travel(width: CGFloat) -> CGFloat { width + gap }

    /// The pull's progress, 0 at rest to 1 with the neighbour in place.
    public static func progress(distance: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 0 }
        return min(max(distance / travel(width: width), 0), 1)
    }

    /// How far the current screen moves on screen for an outward `distance`:
    /// with the finger, or damped with no neighbour. Positive = outward.
    public static func shift(distance: CGFloat, width: CGFloat, hasNeighbour: Bool) -> CGFloat {
        let distance = max(distance, 0)
        guard !hasNeighbour else { return min(distance, travel(width: width)) }
        guard width > 0 else { return 0 }
        return (1 - 1 / (distance * rubberBand / width + 1)) * width
    }

    /// The current screen's x and the neighbour's, for a shift outward past
    /// `end`. Leading: the finger moves right, the previous tab comes in
    /// from the left.
    public static func origins(shift: CGFloat, width: CGFloat, end: PagerEnd) -> (current: CGFloat, neighbour: CGFloat) {
        switch end {
        case .leading: (shift, shift - travel(width: width))
        case .trailing: (-shift, travel(width: width) - shift)
        }
    }

    /// Whether a release at `distance` with an outward `velocity` (points per
    /// second) lands on the neighbour. Without one it never does. A flick
    /// back inward cancels, wherever the finger is.
    public static func commits(distance: CGFloat, width: CGFloat, velocity: CGFloat, hasNeighbour: Bool) -> Bool {
        guard hasNeighbour else { return false }
        let progress = progress(distance: distance, width: width)
        if velocity <= -commitVelocity { return false }
        if velocity >= commitVelocity, progress >= flickMinimum { return true }
        return progress >= commitProgress
    }

    /// The settle's spring: a page change's landing, critically damped, so
    /// nothing overshoots. Reduce Motion: a short ease.
    public static func settle(reducesMotion: Bool, remaining: CGFloat, velocity: CGFloat) -> UITimingCurveProvider {
        if reducesMotion { return UICubicTimingParameters(animationCurve: .easeOut) }
        let initial = remaining > 1 ? min(abs(velocity) / remaining, 30) : 0
        return UISpringTimingParameters(dampingRatio: 1, initialVelocity: CGVector(dx: initial, dy: 0))
    }

    /// The settle's duration. Under Reduce Motion, a surface's (`MotionPace`).
    public static func settleDuration(reducesMotion: Bool) -> TimeInterval {
        reducesMotion ? MotionPace.duration(of: .surface, .arriving) : 0.38
    }
}
