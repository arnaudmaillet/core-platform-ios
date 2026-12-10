import UIKit

/// One end of a horizontal pager, on the screen: `leading` before its first
/// page (the finger moves right), `trailing` past its last (the finger moves
/// left).
public enum PagerEnd: Sendable, Equatable {
    case leading
    case trailing
}

/// What a pager pulled past one of its ends drives — the main tab beside it
/// (#2821, the owner 2026-12-10: Messages' first tab reaches the map, its
/// last the profile), with the pager's OWN pan and the priority it already
/// has over the page's content. It was the notifications drawer as "page −1"
/// (#1739) until the bell became the drawer's only way in.
@MainActor
public protocol PagerEndPullTarget: AnyObject {
    /// A pull past `end` starts; false refuses it, and the pager
    /// rubber-bands as usual.
    func beginEndPull(_ end: PagerEnd) -> Bool
    /// The finger's distance past `end`, in points, outward (≥ 0).
    func updateEndPull(_ end: PagerEnd, distance: CGFloat)
    /// Released at `velocity`, points per second, outward positive.
    func endEndPull(_ end: PagerEnd, velocity: CGFloat)
    /// The finger came back inside: nothing happened.
    func cancelEndPull(_ end: PagerEnd)
}

/// Turns a paging scroll view's overscroll past either end into a pull for a
/// `PagerEndPullTarget`, with the scroll view's OWN pan — so reaching the
/// screen beside is exactly the gesture that pages between the others.
///
/// While pulling, the scroll view is held at its end (no rubber band) and
/// the target follows the finger. The distance is measured in WINDOW space:
/// the target typically moves the whole screen, pager included, and a
/// translation read in the pager's own space would chase itself.
@MainActor
public final class PagerEndPullTracker {
    /// Held STRONGLY: it is the root's own forwarding object (CoreNavigation's
    /// `TabSwitchPull`), which keeps the root weakly, so nothing else owns it.
    public var target: (any PagerEndPullTarget)?
    /// Which ends pull; the others rubber-band as usual.
    public var ends: Set<PagerEnd> = [.leading, .trailing]
    private var pulling: (end: PagerEnd, anchor: CGFloat)?
    private var refused = false

    public init() {}

    /// Whether a pull is under way.
    public var isPulling: Bool { pulling != nil }

    /// The offsets the scroll view rests between, on screen.
    static func bounds(of scrollView: UIScrollView) -> ClosedRange<CGFloat> {
        let low = -scrollView.adjustedContentInset.left
        let high = max(low, scrollView.contentSize.width + scrollView.adjustedContentInset.right
            - scrollView.bounds.width)
        return low...high
    }

    /// The end `offset` has gone past, if any (half a point of slack).
    static func end(past offset: CGFloat, within bounds: ClosedRange<CGFloat>) -> PagerEnd? {
        if offset < bounds.lowerBound - 0.5 { return .leading }
        if offset > bounds.upperBound + 0.5 { return .trailing }
        return nil
    }

    /// The pull's outward distance from a window translation.
    static func distance(_ end: PagerEnd, translation: CGFloat, anchor: CGFloat) -> CGFloat {
        end == .leading ? translation - anchor : anchor - translation
    }

    /// From the scroll view's `scrollViewDidScroll`.
    public func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard let target, scrollView.isTracking else { return }
        let range = Self.bounds(of: scrollView)
        let translation = scrollView.panGestureRecognizer.translation(in: nil).x
        if pulling == nil {
            guard !refused, let end = Self.end(past: scrollView.contentOffset.x, within: range),
                  ends.contains(end) else { return }
            guard target.beginEndPull(end) else {
                refused = true
                return
            }
            // The finger is already past the end by about the overshoot.
            let overshoot = end == .leading
                ? range.lowerBound - scrollView.contentOffset.x : scrollView.contentOffset.x - range.upperBound
            pulling = (end, end == .leading ? translation - overshoot : translation + overshoot)
        }
        guard let pull = pulling else { return }
        let distance = Self.distance(pull.end, translation: translation, anchor: pull.anchor)
        if distance < 0 {
            // Back inside: the pull is off, and the pages are the finger's again.
            pulling = nil
            target.cancelEndPull(pull.end)
            return
        }
        let rest = pull.end == .leading ? range.lowerBound : range.upperBound
        if scrollView.contentOffset.x != rest { scrollView.contentOffset.x = rest }
        target.updateEndPull(pull.end, distance: distance)
    }

    /// From `scrollViewWillEndDragging`: a pull ends where it is, the pager
    /// stays at its end.
    public func scrollViewWillEndDragging(_ scrollView: UIScrollView, targetContentOffset: UnsafeMutablePointer<CGPoint>) {
        refused = false
        guard let pull = pulling else { return }
        pulling = nil
        let range = Self.bounds(of: scrollView)
        targetContentOffset.pointee.x = pull.end == .leading ? range.lowerBound : range.upperBound
        let velocity = scrollView.panGestureRecognizer.velocity(in: nil).x
        target?.endEndPull(pull.end, velocity: pull.end == .leading ? velocity : -velocity)
    }

    /// From `scrollViewDidEndDragging`, for a release that did not go through
    /// `willEndDragging` (a cancelled pan).
    public func scrollViewDidEndDragging(_ scrollView: UIScrollView) {
        refused = false
        guard let pull = pulling else { return }
        pulling = nil
        target?.cancelEndPull(pull.end)
    }
}
