import DesignSystem
import UIKit

/// A card's strip in motion: what its release and its rest are read by.
struct CardStripMotion {
    /// The drag in progress: where it began and which way it last moved
    /// (`RowEdgeSnap.cappedTarget`).
    var drag: RowEdgeDragTracker?
    /// The page the strip rested on before it moved; nil once it rests again.
    var restingPage: Int?
    /// True while a release with no speed is animated to its snap by hand.
    var isSnappingByHand = false
    /// Whether the touch now down landed on a strip still moving: the touch
    /// that stops a coast, read by the tap.
    var touchStoppedACoast = false
    /// How fast the strip moves, and whether the page in front may play.
    var speed = CardPlaybackSpeed()
    /// The wake-up that notices a strip held still (`CardPlaybackSpeed.settle`).
    var stillnessProbe: Task<Void, Never>?
    /// The time the speed is measured against; a test injects its own.
    var clock: () -> CFTimeInterval = CACurrentMediaTime

    /// Back to a strip at rest, keeping the clock.
    mutating func reset() {
        stillnessProbe?.cancel()
        self = CardStripMotion(clock: clock)
    }
}

// A card's snap and rest (#2649): the strip scrolls freely, momentum deciding
// how far within a cap; the page in front plays at rest, or while the strip
// moves slowly (`CardPlaybackSpeed`), and nothing new starts in a fast coast.
extension MediaCarouselView {
    // MARK: - A card's snap

    /// Whether a card's strip has moved off the page it rested on.
    var isMovingOffItsRest: Bool {
        guard style == .card, let resting = cardMotion.restingPage else { return false }
        return resting != currentPage
    }

    /// Whether the page in front is kept from playing: the strip is off its
    /// rest and moving too fast (`currentPageVideoURL`).
    var holdsPlaybackForSpeed: Bool { isMovingOffItsRest && !cardMotion.speed.isPlayable }

    func beginCardDrag(_ scrollView: UIScrollView) {
        cardMotion.drag = RowEdgeDragTracker(offset: scrollView.contentOffset.x)
        cardMotion.isSnappingByHand = false
        // A drag caught mid-coast keeps the rest the coast left from, and the
        // speed it was measured at.
        if cardMotion.restingPage == nil {
            cardMotion.restingPage = currentPage
            cardMotion.speed = CardPlaybackSpeed()
            _ = cardMotion.speed.track(offset: scrollView.contentOffset.x, at: cardMotion.clock())
        }
        focusFollowsOffset = true
    }

    // MARK: - Playing while it moves slowly

    /// Measures the strip's speed on a scroll tick while it is off its rest,
    /// and tells the host when the page in front starts or stops being
    /// playable.
    ///
    /// ⚠️ THE HOST HEARS TRANSITIONS, NOT TICKS: `onPageChanged` fires when
    /// the speed crosses a threshold, and on a page change (`setCurrentPage`),
    /// never on every frame — each call is a reconcile of the grid's playback.
    func trackCardSpeed(_ offset: CGFloat) {
        guard style == .card, cardMotion.restingPage != nil else { return }
        if cardMotion.speed.track(offset: offset, at: cardMotion.clock()) {
            playabilityChanged()
        } else if !cardMotion.speed.isPlayable {
            probeForStillness()
        }
    }

    /// ⚠️ A FINGER HOLDING THE STRIP STILL SENDS NO TICKS, so the speed would
    /// stay at its last, fast value for as long as it is held. One wake-up at
    /// a time asks whether a tick has come since; silence for the hold counts
    /// as slow.
    private func probeForStillness() {
        guard cardMotion.stillnessProbe == nil else { return }
        cardMotion.stillnessProbe = Task { [weak self] in
            try? await Task.sleep(for: .seconds(CardPlaybackSpeed.holdDuration))
            guard !Task.isCancelled, let self else { return }
            self.cardMotion.stillnessProbe = nil
            guard self.style == .card, self.cardMotion.restingPage != nil,
                  !self.cardMotion.speed.isPlayable else { return }
            if self.cardMotion.speed.settle(at: self.cardMotion.clock()) {
                self.playabilityChanged()
            } else {
                self.probeForStillness()
            }
        }
    }

    /// The page in front became playable or stopped being so. On the page the
    /// strip rested on its clip answers either way, so only off the rest is
    /// the host told.
    private func playabilityChanged() {
        guard isMovingOffItsRest else { return }
        onPageChanged?(currentPage)
    }

    /// A card's strip comes to rest on an item's edge, the side picked by the
    /// gesture's direction, as far as the momentum carries it but at most
    /// `RowEdgeSnap.maxItemsPerFling` items from where the drag began —
    /// `RowEdgeSnap.cappedTarget`. The coast is bent onto that target, so it
    /// slows into it rather than stopping dead; `decelerationRate = .fast`
    /// keeps it short.
    ///
    /// ⚠️ A RELEASE WITH NO SPEED IS ANIMATED BY HAND, as the rows do. Handed
    /// a new target with a zero velocity, UIScrollView jumps to it rather than
    /// gliding, so a slow drag lifted from a standstill would teleport the
    /// strip. There the strip is told to stay where it is and is then
    /// animated to the snap.
    func snapCard(
        _ scrollView: UIScrollView, velocity: CGFloat,
        targetContentOffset: UnsafeMutablePointer<CGPoint>
    ) {
        let live = scrollView.contentOffset.x
        let drag = cardMotion.drag
        cardMotion.drag = nil
        let direction = RowEdgeSnap.direction(velocity: velocity, lastMovement: drag?.lastMovement)
        let target = RowEdgeSnap.cappedTarget(
            projected: targetContentOffset.pointee.x,
            start: drag?.start ?? live,
            direction: direction,
            maxItems: RowEdgeSnap.maxItemsPerFling,
            items: itemExtents,
            viewport: bounds.width,
            margin: 0,
            offsets: offsetRange
        )
        #if DEBUG
        if CarouselPlaybackAudit.isEnabled {
            CarouselPlaybackAudit.trace(
                String(format: "card snap start=%.1f live=%.1f projected=%.1f -> %.1f v=%.2f",
                       drag?.start ?? live, live, targetContentOffset.pointee.x, target, velocity)
            )
        }
        #endif
        guard abs(velocity) < RowEdgeSnap.flickVelocity, offsetRange.contains(live),
              scrollView === scroller else {
            // Moving — or pulled past an end, where UIKit's own spring back is
            // the motion wanted: the deceleration is bent onto the snap.
            targetContentOffset.pointee.x = target
            return
        }
        targetContentOffset.pointee.x = live
        guard target != live else { return }
        cardMotion.isSnappingByHand = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            guard !self.scroller.isTracking else {
                // A new touch took the strip: its own release decides.
                self.cardMotion.isSnappingByHand = false
                return
            }
            self.glide(to: target)
        }
    }

    /// Animates the strip to `target`, or rests it at once when it is there.
    private func glide(to target: CGFloat) {
        guard abs(target - scroller.contentOffset.x) > RowEdgeSnap.slack else {
            markRested()
            return
        }
        cardMotion.isSnappingByHand = true
        scroller.setContentOffset(CGPoint(x: target, y: 0), animated: true)
    }

    // MARK: - A card's rest

    /// The strip has come to rest: the page in front may play now, so the
    /// host is told once more (`onPageChanged`, page unchanged).
    func markRested() {
        guard style == .card, cardMotion.restingPage != nil else { return }
        cardMotion.restingPage = nil
        cardMotion.isSnappingByHand = false
        cardMotion.speed = CardPlaybackSpeed()
        cardMotion.stillnessProbe?.cancel()
        cardMotion.stillnessProbe = nil
        onPageChanged?(currentPage)
    }

    /// ⚠️ A TAP DURING A COAST STOPS IT, AS UIKIT DOES — and leaves the strip
    /// wherever the touch caught it, mid-item. It then rests on the NEAREST
    /// edge (no direction), and the tap opens nothing: it was a stop.
    func restOnNearestEdge() {
        cardMotion.touchStoppedACoast = false
        focusFollowsOffset = true
        let target = RowEdgeSnap.target(
            projected: scroller.contentOffset.x, direction: nil, items: itemExtents,
            viewport: bounds.width, margin: 0, offsets: offsetRange
        )
        glide(to: target)
    }

    public func scrollViewDidEndDragging(_ scrollView: UIScrollView, willDecelerate decelerate: Bool) {
        guard style == .card, !decelerate, !cardMotion.isSnappingByHand else { return }
        markRested()
    }

    public func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard style == .card, !cardMotion.isSnappingByHand else { return }
        markRested()
    }

    public func scrollViewDidEndScrollingAnimation(_ scrollView: UIScrollView) {
        guard style == .card else { return }
        cardMotion.isSnappingByHand = false
        guard !scrollView.isDragging else { return }
        markRested()
    }

    /// Asked at TOUCH-DOWN. ⚠️ READ FROM THE REST, NOT `isDecelerating`:
    /// whether the scroll view has already stopped the coast by then is the
    /// order UIKit delivers the touch in, and no rest has been reached either
    /// way.
    public func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        if gestureRecognizer === tapRecognizer {
            cardMotion.touchStoppedACoast = style == .card && cardMotion.restingPage != nil
                && !scroller.isDragging
        }
        return true
    }
}
