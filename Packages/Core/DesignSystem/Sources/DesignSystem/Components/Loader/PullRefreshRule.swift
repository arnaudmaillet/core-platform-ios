import UIKit

/// The pull to refresh's one rule, for every screen (#2235).
///
/// Before it, two mechanisms disagreed: the plain lists (Messages,
/// Notifications, For You, …) fired at UIKit's own `UIRefreshControl`
/// distance, which moves with a list's insets, while the profile and the
/// place fired on a release past 120 pt. The ring filled and the tick
/// sounded at 120 pt on both, so the ring, the tick and the refresh said
/// different things from one screen to the next, and the owner felt the
/// profile and For You fire "as soon as I slide down from the top"
/// (2026-11-10), Messages only once the pull had gone far.
///
/// Now:
/// - **one distance**, `threshold`: the ring is full, the tick sounds and the
///   refresh fires there, together, on every screen;
/// - **one measure**: the content's overscroll past the list's top
///   (`pulled(contentOffsetY:topInset:)`), whatever the insets and the
///   floating headers — so a screen's insets cannot change it;
/// - **one moment**: during the drag, as the pull reaches the threshold —
///   iOS's own feel, Messages', and the only one UIKit's control can keep
///   (it holds the list open from the moment it fires);
/// - **a finger's pull only**: a fling or a bounce that reaches the top never
///   refreshes, nor does a pull let go short of the threshold;
/// - **a pull that starts at the top** (#2686, the owner 2026-12-03): a drag
///   that began down the list and arrives at the top, however fast, neither
///   refreshes nor draws the loader — the profile refreshed "by accident" on
///   a fast swipe back up. The finger lifts and pulls again.
public enum PullRefreshRule {
    /// How far past its top a list is pulled, in content points, before the
    /// refresh fires. The ring fills over it and the tick sounds at it.
    ///
    /// ⚠️ **160, NOT THE 120 OF THE OTHER PULLS** (#2686, the owner
    /// 2026-12-03, measured with `-pull-refresh-trace` on their iPhone 17 Pro
    /// Max): their quick swipes down from the top pulled the list 101 to
    /// 119pt under the finger, their deliberate pulls 168 to 290pt. At 120 a
    /// swipe nearly refreshed and filled the ring; at 160 it shows at most
    /// three quarters of it, and a real pull still crosses it.
    public static let threshold: CGFloat = 160

    /// The app's other pulls' distance — the pull to close, the pull to go
    /// back, a post's pull to the next — the refresh's own until #2686.
    public static let pullDistance: CGFloat = 120

    /// How far down the list a drag may begin and still count as a pull from
    /// the top (`PullRefreshTrigger.pullBeganAtTop`): a list at rest reads 0,
    /// give or take a pixel's rounding.
    public static let topTolerance: CGFloat = 4

    /// The overscroll past the list's top: what `threshold` is expressed in.
    /// `topInset` is the list's top inset AT REST — its adjusted inset, the
    /// header a hosted page floats under included, and never a refresh's own
    /// hold (UIKit adds it to the adjusted inset while it refreshes).
    public static func pulled(contentOffsetY: CGFloat, topInset: CGFloat) -> CGFloat {
        -(contentOffsetY + topInset)
    }

    /// Whether this reading of a pull refreshes: the one decision both
    /// mechanisms take (`PullRefreshTrigger`).
    ///
    /// - `pulled`: the overscroll, `pulled(contentOffsetY:topInset:)`;
    /// - `isTracking`: a finger is on the list — a fling, a bounce or a
    ///   fold-back never refreshes;
    /// - `isRefreshing`: a refresh already runs — one at a time;
    /// - `wasShortUnderFinger`: this drag read the pull short of the
    ///   threshold at least once. A finger catching a bounce already past the
    ///   threshold did not pull it there, so it does not refresh;
    /// - `beganAtTop`: this drag began with the list at its top (#2686).
    public static func shouldRefresh(
        pulled: CGFloat, isTracking: Bool, isRefreshing: Bool, wasShortUnderFinger: Bool, beganAtTop: Bool = true
    ) -> Bool {
        isTracking && !isRefreshing && wasShortUnderFinger && beganAtTop && pulled >= threshold
    }

    /// Where the loader starts to draw: half way to the refresh (#2686, the
    /// owner 2026-12-03 — "the loader appears as soon as I scroll down").
    /// A short pull or a scroll past the top shows nothing; the mark builds
    /// over the second half of the pull.
    public static let drawStart: CGFloat = threshold / 2

    /// The ring's fill for a pull: nothing before `drawStart`, full exactly
    /// where the refresh fires.
    public static func progress(pulled: CGFloat) -> CGFloat {
        min(max((pulled - drawStart) / (threshold - drawStart), 0), 1)
    }

    /// The pull that draws `progress` of the ring — tests and QA hooks.
    public static func pulled(forProgress progress: CGFloat) -> CGFloat {
        drawStart + progress * (threshold - drawStart)
    }
}

/// One pull, read frame by frame: the shared decision
/// (`PullRefreshRule.shouldRefresh`) with what it remembers of the drag, and
/// the tick (`PullThresholdFeedback`, #1354), which sounds on the frame the
/// refresh fires and on no other (#2235). Both indicators wear one:
/// `AppRefreshControl` and `HeroPullToRefreshView`.
@MainActor
public final class PullRefreshTrigger: NSObject {
    /// The tick.
    public let feedback = PullThresholdFeedback()
    /// This drag has read the pull short of the threshold under the finger.
    public private(set) var wasShortUnderFinger = false
    /// The last drag began with the list at its top (#2686): only such a pull
    /// draws the loader and refreshes. A drag that began down the list keeps
    /// it false through its arrival at the top and the bounce after it; the
    /// next drag from the top sets it again. True until a first drag says.
    public private(set) var pullBeganAtTop = true
    private var wasTracking = false
    /// Whether the list stands fully open — every collapsible piece above it
    /// out, the inbox's search field — as the host reads it before each
    /// reading. A drag that begins on a list with its search field folded
    /// away is not from the top (#2686, the owner's device: a quick flick
    /// back up the inbox from just under the field refreshed).
    public var listIsFullyOpen = true

    /// The last reading: where the list stood, and whether fully open — what
    /// a drag the pan begins starts from (`watchDrags(of:)`).
    private var lastPulled: CGFloat = 0
    private var lastFullyOpen = true
    private weak var watchedPan: UIPanGestureRecognizer?

    override public init() {}

    /// Tells every new drag on `scrollView` from its pan, from where the list
    /// stood when the finger came down (#2686).
    ///
    /// ⚠️ **TRACKING ALONE MISSES A NEW DRAG, AND READS ITS START LATE**:
    /// - a finger that lifts with the list still sends no reading, so the
    ///   next drag read as the same one and kept "began at the top" from the
    ///   drag before;
    /// - a drag down on the inbox with its search field folded unfolds the
    ///   field before the first reading of the drag: that reading already
    ///   saw the list fully open.
    /// The owner's device: a flick back up the inbox from under its folded
    /// field refreshed. So the pan's start decides, on the last reading before
    /// it.
    public func watchDrags(of scrollView: UIScrollView?) {
        guard scrollView?.panGestureRecognizer !== watchedPan else { return }
        watchedPan?.removeTarget(self, action: #selector(panChanged(_:)))
        watchedPan = scrollView?.panGestureRecognizer
        watchedPan?.addTarget(self, action: #selector(panChanged(_:)))
    }

    @objc private func panChanged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began: dragBegins()
        case .ended, .cancelled, .failed: wasTracking = false
        default: break
        }
    }

    private func dragBegins() {
        pullBeganAtTop = lastFullyOpen && lastPulled >= -PullRefreshRule.topTolerance
        wasTracking = true
    }

    /// Notes where a drag begins — on the first reading under a finger, for a
    /// host whose pan is not watched — and remembers the reading. Idempotent
    /// within a reading; `update` calls it too, an indicator calls it first to
    /// draw (`progress(pulled:)`).
    public func note(pulled: CGFloat, isTracking: Bool) {
        if isTracking, !wasTracking {
            pullBeganAtTop = listIsFullyOpen && pulled >= -PullRefreshRule.topTolerance
        }
        wasTracking = isTracking
        lastPulled = pulled
        lastFullyOpen = listIsFullyOpen
    }

    #if DEBUG
    /// The list's pan beginning and ending a drag. Tests.
    public func debugPanBegan() { dragBegins() }
    public func debugPanEnded() { wasTracking = false }
    #endif

    /// The ring's fill for this reading: the rule's, for a pull from the top
    /// only — a drag arriving at the top from down the list draws nothing —
    /// and, the finger up, never more than it was.
    ///
    /// ⚠️ **A FLING'S BOUNCE DOES NOT FILL THE RING** (#2686, measured on the
    /// owner's device): a quick flick down from the top pulled 50 to 100pt
    /// under the finger, then the list's momentum carried it to 126–138pt.
    /// Nothing fired, but the ring followed the bounce to full and read as a
    /// refresh. Once the finger lifts, the ring only follows the list down.
    public func progress(pulled: CGFloat) -> CGFloat {
        let fill = pullBeganAtTop ? PullRefreshRule.progress(pulled: pulled) : 0
        drawn = wasTracking ? fill : min(drawn, fill)
        return drawn
    }

    /// The ring as last drawn (`progress(pulled:)`).
    private var drawn: CGFloat = 0

    /// Re-reads the pull. Returns whether it fires now — the tick has sounded
    /// then, and the caller starts the refresh.
    @discardableResult
    public func update(pulled: CGFloat, isTracking: Bool, isRefreshing: Bool) -> Bool {
        note(pulled: pulled, isTracking: isTracking)
        guard isTracking else {
            // The finger lifted: whatever the list does now is not a pull.
            wasShortUnderFinger = false
            feedback.update(pulled: pulled, threshold: PullRefreshRule.threshold, isTracking: false)
            return false
        }
        if pulled < PullRefreshRule.threshold { wasShortUnderFinger = true }
        let fires = PullRefreshRule.shouldRefresh(
            pulled: pulled, isTracking: isTracking, isRefreshing: isRefreshing,
            wasShortUnderFinger: wasShortUnderFinger, beganAtTop: pullBeganAtTop
        )
        if pulled > 0, pullBeganAtTop, !isRefreshing, !feedback.isArmed { feedback.prepare() }
        // The tick hears the pull only when it fires — a caught bounce, or a
        // refresh already running, crosses the line silently.
        let tickable: Bool = fires
        feedback.update(pulled: pulled, threshold: PullRefreshRule.threshold, isTracking: tickable)
        // A refresh fired: a new one needs the pull short again first.
        if fires { wasShortUnderFinger = false }
        return fires
    }
}
