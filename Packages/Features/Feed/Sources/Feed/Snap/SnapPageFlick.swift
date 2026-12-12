import CoreGraphics

/// A flick on the native pager always moves one page (#2855, the owner's
/// device check 2026-12-12): UIKit's paging decides from the pan it saw, and
/// a swipe whose touches all landed in one late turn is a pan with a speed
/// and no travel — it kept the page. Pure, so the rule is unit-tested.
enum SnapPageFlick {
    /// Points per millisecond past which a release is a flick.
    static let speed: CGFloat = 0.5

    /// `proposed` unless a flick was proposed no page in its direction: then
    /// the page after (or before) the settled one.
    static func target(proposed: CGFloat, velocity: CGFloat, settled: Int, page: CGFloat) -> CGFloat {
        guard page > 0, abs(velocity) > speed else { return proposed }
        let settledTop = CGFloat(settled) * page
        if velocity > 0, proposed <= settledTop { return settledTop + page }
        if velocity < 0, proposed >= settledTop, settled > 0 { return settledTop - page }
        return proposed
    }
}
