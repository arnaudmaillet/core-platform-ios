import DesignSystem
import UIKit

/// How the media wall moves (#3244): up and down freely, to the side by a step
/// of one or two columns, one way at a time.
///
/// ⚠️ THE SCROLL VIEW'S OWN MOTION, told where to stop (`targetContentOffset`):
/// a glide and its landing are one motion, as for every detent in the app
/// (`PostGridPageView.scrollViewWillEndDragging`). Its host's scroll delegate
/// passes each call on.
@MainActor
public final class MediaWallScroll {
    enum Axis { case vertical, horizontal }

    private let scrollView: UIScrollView
    private let layout: MediaWallLayout
    /// The drag under way: its axis, and where the wall was as it began.
    private var drag: (axis: Axis, from: CGPoint)?
    /// A landing a still finger asked for: the scroll view gives it no motion.
    private var pending: CGPoint?
    /// Whether the host pins the insets now: a post is open over the wall.
    public var isHeld: () -> Bool = { false }
    /// Writes the bottom inset, for a host that keeps that one itself.
    public var setBottomInset: ((CGFloat) -> Void)?
    /// The wall moved: its host loads ahead.
    public var onMove: (() -> Void)?
    /// A finger begins to move it.
    public var onDrag: (() -> Void)?
    /// The rest the wall is at, or on its way to: its left column.
    private(set) var rest = -1

    public init(scrollView: UIScrollView, layout: MediaWallLayout) {
        self.scrollView = scrollView
        self.layout = layout
        scrollView.isDirectionalLockEnabled = true
        scrollView.alwaysBounceHorizontal = true
    }

    /// Puts the first post in the middle of the screen, at the first rest.
    public func standAtFirst() {
        rest = -1
        scrollView.contentOffset = CGPoint(
            x: layout.offsetX(ofRest: rest), y: layout.middle.y - scrollView.bounds.height / 2
        )
    }

    /// Lets the viewer scroll over what is filled, and no farther. What is on
    /// screen does not move. Not while a post holds the wall still over it.
    public func applyReach() {
        let reach = layout.reach, size = layout.collectionViewContentSize
        guard size.width > 0, !isHeld() else { return }
        let inset = UIEdgeInsets(
            top: -reach.minY, left: -reach.minX, bottom: reach.maxY - size.height, right: reach.maxX - size.width
        )
        guard scrollView.contentInset != inset else { return }
        let offset = scrollView.contentOffset
        if let setBottomInset { setBottomInset(inset.bottom) }
        scrollView.contentInset = inset
        // ⚠️ SETTLED HERE, or the next update moves the wall: a collection view
        // re-bases its offset on the inset it recorded at its last update
        // (`PostGridPageView.endHeroFreeze`). An empty update records this one.
        if let wall = scrollView as? UICollectionView {
            UIView.performWithoutAnimation {
                wall.performBatchUpdates(nil)
                wall.layoutIfNeeded()
            }
        }
        scrollView.contentOffset = offset
    }

    // MARK: - The drag

    public func willBeginDragging() {
        pending = nil
        let pan = scrollView.panGestureRecognizer
        var way = pan.translation(in: scrollView)
        if way == .zero { way = pan.velocity(in: scrollView) }
        let axis = Self.axis(of: way)
        drag = (axis, scrollView.contentOffset)
        scrollView.decelerationRate = axis == .horizontal ? .fast : .normal
        onDrag?()
    }

    /// The other way holds still.
    public func didScroll() {
        defer { onMove?() }
        guard let drag, scrollView.isDragging else { return }
        let offset = scrollView.contentOffset
        let held = drag.axis == .vertical
            ? CGPoint(x: drag.from.x, y: offset.y) : CGPoint(x: offset.x, y: drag.from.y)
        if held != offset { scrollView.contentOffset = held }
    }

    /// - Parameter velocity: points a millisecond, as the scroll view says it.
    public func willEndDragging(velocity: CGPoint, target: UnsafeMutablePointer<CGPoint>) {
        guard let drag else { return }
        self.drag = nil
        var speed = velocity.y
        if drag.axis == .horizontal {
            speed = velocity.x
            rest = Self.landing(
                from: rest, moved: scrollView.contentOffset.x - layout.offsetX(ofRest: rest),
                velocity: velocity.x, rests: layout.rests, column: layout.pitch.width
            )
            target.pointee.y = drag.from.y
        }
        // Up and down too: a drag that caught the wall between two rests ends on
        // the one it was going to.
        target.pointee.x = layout.offsetX(ofRest: rest)
        let isStill = abs(speed) < 0.01
        let isAway = abs(target.pointee.x - scrollView.contentOffset.x) > 0.5
        pending = isAway && (isStill || drag.axis == .vertical) ? target.pointee : nil
    }

    public func didEndDragging(willDecelerate: Bool) {
        guard !willDecelerate, let pending else { return }
        self.pending = nil
        scrollView.setContentOffset(pending, animated: true)
    }

    public func didEndDecelerating() {
        guard let pending else { return }
        self.pending = nil
        guard abs(pending.x - scrollView.contentOffset.x) > 0.5 else { return }
        scrollView.setContentOffset(CGPoint(x: pending.x, y: scrollView.contentOffset.y), animated: true)
    }

    // MARK: - The rules, pure

    /// An unclear diagonal goes up or down (#3244).
    static func axis(of way: CGPoint) -> Axis { abs(way.x) > abs(way.y) * 1.3 ? .horizontal : .vertical }

    /// Where a side swipe lands. The tiles say how far, never its strength: the
    /// next rest or this one.
    static func landing(from rest: Int, moved: CGFloat, velocity: CGFloat, rests: [Int], column: CGFloat) -> Int {
        let isFlick = abs(velocity) > 0.25
        guard isFlick || abs(moved) > column / 2 else { return rest }
        // A flick back while the wall is still on the other side only returns.
        if isFlick, moved != 0, (velocity > 0) != (moved > 0) { return rest }
        let next = MediaWallGrid.rest(after: rest, forward: isFlick ? velocity > 0 : moved > 0)
        return rests.contains(next) ? next : rest
    }
}
