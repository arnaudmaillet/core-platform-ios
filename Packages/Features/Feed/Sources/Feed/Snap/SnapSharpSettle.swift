import LaunchArguments
import UIKit

/// The media pager's own settle (#3052, part B; the default since the owner's
/// yes of 2026-12-23, `-snap-sharp-settle-off` gives UIKit's paging back): the
/// page lands in 0.15–0.2 s after the finger lifts, sooner the faster the
/// flick, on an ease-out that leaves the finger at its own speed and stops
/// exactly on the page — UIKit's paging spring ended in 150–250 ms of
/// 3–30 pt moves (the owner's recordings next to TikTok).
///
/// - **The pager no longer pages itself.** `isPagingEnabled` is off; at the
///   release the page is chosen by the text page's drive arithmetic
///   (`SnapPageDrive`: one page per swipe, from the page a seized settle was
///   going to), UIKit is held where the finger left it
///   (`targetContentOffset`), and the offset is stepped to the page a frame
///   at a time (`SnapPagerSettle`, #2864): never set inside an animation
///   block, where the page left was recycled and showed black.
/// - **Everything else is the swipe's.** The landing is the deceleration's
///   own (`scrollViewDidEndDecelerating`: the activation, autoplay and
///   lookahead, the lock, the footer); the ceiling and the hold read the
///   release as before; a release past an end is UIKit's bounce, as before;
///   a finger on the page mid-settle takes it where it shows.
/// - **With `-snap-sharp-settle-off`, nothing here exists**: the pager has no
///   `SnapSharpSettle`, and every path is UIKit's paging, untouched.
@MainActor
final class SnapSharpSettle {
    /// Whether the reader settles its pages itself: always, unless
    /// `-snap-sharp-settle-off` asks for UIKit's paging. Read once per reader,
    /// at its pager's setup.
    static func isRequested() -> Bool { !DebugFlags.isOn("-snap-sharp-settle-off") }

    // MARK: - The duration

    /// A full page's settle at a gentle release, and at a fast flick.
    static let slowestDuration: TimeInterval = 0.20
    static let fastestDuration: TimeInterval = 0.15
    /// Release speeds (points per millisecond, UIKit's unit) between which
    /// the duration goes from the slowest to the fastest: from a flick's
    /// threshold (`SnapPageFlick.speed`) to a hard one.
    static let gentleSpeed: CGFloat = SnapPageFlick.speed
    static let hardSpeed: CGFloat = 3
    /// The share of the duration a settle with no way left would keep: what
    /// is left of the page scales the rest, so a page nearly there lands
    /// sooner instead of crawling.
    static let shortestShare: Double = 0.55

    /// How long the settle takes: from the release `velocity` (points per
    /// millisecond, either sign) and the way left, `remaining` of a `page`.
    /// Never over `slowestDuration`; faster for a faster flick. Pure.
    static func duration(velocity: CGFloat, remaining: CGFloat, page: CGFloat) -> TimeInterval {
        let speed = min(max((abs(velocity) - gentleSpeed) / (hardSpeed - gentleSpeed), 0), 1)
        let full = slowestDuration - (slowestDuration - fastestDuration) * Double(speed)
        let left = page > 0 ? min(max(Double(abs(remaining) / page), 0), 1) : 1
        return full * (shortestShare + (1 - shortestShare) * left)
    }

    // MARK: - The curve

    /// The curve's end handle: the deceleration is all in the last part, and
    /// the page stops on its last frame with no tail.
    static let landingHandle: CGFloat = 0.58

    /// The ease-out from the finger: its first slope is the release speed
    /// (`velocity` toward the page, points per millisecond) over the average
    /// the settle needs, held between rest and the steepest a handle inside
    /// [0, 1] allows — so the page never passes its target. Pure.
    static func curve(velocity: CGFloat, distance: CGFloat, duration: TimeInterval) -> SnapPagerSettle.Curve {
        let handle: CGFloat = 1.0 / 3.0
        guard distance > 0, duration > 0 else { return .cubic(x1: handle, y1: handle, x2: landingHandle, y2: 1) }
        let slope = velocity * 1000 * CGFloat(duration) / distance
        let start = min(max(slope, 0), 1 / handle)
        return .cubic(x1: handle, y1: start * handle, x2: landingHandle, y2: 1)
    }

    // MARK: - The page

    /// The page a release lands on: the drive's arithmetic (`SnapPageDrive`),
    /// so one swipe moves one page, a flick with no travel still moves it
    /// (#2855), and a swipe that seized a settle goes on from the page that
    /// settle was going to. `velocity` is UIKit's (points per millisecond,
    /// positive toward the next page). Pure.
    static func targetPage(
        offset: CGFloat, dragStart: CGFloat, velocity: CGFloat, settlingTo: Int?, page: CGFloat, ceiling: Int
    ) -> Int {
        guard page > 0 else { return 0 }
        let origin = SnapPageDrive.origin(start: dragStart, page: page, settlingTo: settlingTo)
        // The drive's signs: a drag up (toward the next page) is negative.
        let step = SnapPageDrive.step(translation: dragStart - offset, velocity: -velocity * 1000, page: page)
        return SnapPageDrive.target(origin: origin, step: step, ceiling: ceiling)
    }

    // MARK: - The settle

    /// The motion, stepped frame by frame; a test steps it by hand.
    let motion = SnapPagerSettle()
    /// Where the finger took the pager.
    private var dragStart: CGFloat?
    /// The page a settle seized by the finger was going to.
    private var seizedTarget: Int?
    /// The page the settle under way goes to.
    private(set) var target: Int?
    /// A release held for its settle: the page's offset and the release
    /// speed, started once UIKit has let go (`start`).
    private var pending: (offset: CGFloat, page: Int, velocity: CGFloat)?

    /// The settle stopping itself (a finger's seize, a new run): no landing.
    private var stopsItself = false

    /// Whether the settle has the pager: from UIKit letting go to the
    /// landing (a deceleration UIKit ends meanwhile is not the landing).
    var isRunning: Bool { target != nil || motion.isRunning }

    /// A finger took the pager: a settle under way stops where it shows, and
    /// its page is the next release's origin.
    func fingerDown(on pager: UIScrollView) {
        seizedTarget = motion.isRunning ? target : nil
        stopOwnMotion()
        pending = nil
        dragStart = pager.contentOffset.y
    }

    /// The finger let go at `velocity`: the page it lands on, held to
    /// `ceiling`. Inside the content the settle takes it (`start`); past an
    /// end UIKit's bounce brings the page back, as it always did.
    /// `driveTarget` is the page a text page's drive was settling to when
    /// this finger seized it (`SnapPagerDrive.takeSeizedOrigin`).
    func release(
        _ pager: UIScrollView, velocity: CGFloat, ceiling: Int, driveTarget: Int?,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) -> Int {
        let page = pager.bounds.height
        let offset = pager.contentOffset.y
        let choice = Self.targetPage(
            offset: offset, dragStart: dragStart ?? offset, velocity: velocity,
            settlingTo: seizedTarget ?? driveTarget, page: page, ceiling: ceiling
        )
        dragStart = nil
        seizedTarget = nil
        let landing = min(choice, max(ceiling, 0))
        let landingOffset = CGFloat(landing) * page
        guard Self.isWithinContent(offset, of: pager) else {
            targetContentOffset.pointee.y = landingOffset
            return landing
        }
        // UIKit holds still where the finger left the page: the settle is ours.
        targetContentOffset.pointee.y = offset
        pending = (landingOffset, landing, velocity)
        return landing
    }

    /// UIKit has let go of the pager: the release held is settled, and
    /// `landed` runs on the page. False when there was none to settle.
    func start(_ pager: UIScrollView, landed: @escaping @MainActor () -> Void) -> Bool {
        guard let pending else { return false }
        self.pending = nil
        stopOwnMotion()
        // UIKit's own deceleration, read before the settle claims the pager
        // (`SnapFeedCollectionView.isDecelerating`), stops where it shows.
        let uikitMoves = pager.isDecelerating
        target = pending.page
        if uikitMoves { pager.setContentOffset(pager.contentOffset, animated: false) }
        let distance = abs(pending.offset - pager.contentOffset.y)
        guard distance > 0.5 else {
            pager.contentOffset.y = pending.offset
            target = nil
            landed()
            return true
        }
        let duration = Self.duration(velocity: pending.velocity, remaining: distance, page: pager.bounds.height)
        let toward: CGFloat = pending.offset > pager.contentOffset.y ? 1 : -1
        let curve = Self.curve(velocity: pending.velocity * toward, distance: distance, duration: duration)
        motion.run(pager, to: pending.offset, duration: duration, curve: curve) { [weak self, weak pager] finished in
            guard let self else { return }
            target = nil
            if finished {
                landed()
            } else if !stopsItself, let pager, !pager.isTracking, !pager.isDragging,
                      SnapPagerScrollLock.isBetweenPages(pager) {
                // Someone else moved the offset with no finger on it: the page
                // is not left between two, it goes to the nearest one.
                pager.setContentOffset(SnapPagerScrollLock.restingOffset(of: pager), animated: true)
            }
        }
        return true
    }

    /// Stops the settle under way, as its own decision: it lands nowhere.
    private func stopOwnMotion() {
        stopsItself = true
        motion.stop()
        stopsItself = false
    }

    /// Whether `offset` is inside the pager's content: past an end, the
    /// release is UIKit's bounce.
    static func isWithinContent(_ offset: CGFloat, of pager: UIScrollView) -> Bool {
        let top = -pager.adjustedContentInset.top
        let bottom = pager.contentSize.height + pager.adjustedContentInset.bottom - pager.bounds.height
        return offset >= top - 0.5 && offset <= max(top, bottom) + 0.5
    }
}
