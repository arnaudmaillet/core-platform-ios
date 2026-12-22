import DesignSystem
import UIKit

/// The pull into the full panel (#3078), Telegram's turned round (#3088, the
/// owner: the chevron points up, a swipe up opens it; `ReactionPanelPull`
/// has the measures): an upward drag — the long press's finger carrying on,
/// or a new touch on the dimmed page or on the rail — stretches the rail up
/// from its bottom with the scroll view's resistance, both ways, 1:1 with
/// the finger, the preview above rising with it as Telegram's message
/// follows its rail; past the threshold the card grows, lifted short of it
/// the rail springs back on the pace's spring. Reduce Motion: nothing
/// stretches; the threshold's travel cross-fades the rail into the panel.
///
/// One vertical drag, two ways (`dragMode`): up is this pull, down is the
/// way back to the post (`+Back`).
extension ReactionRailOverlay {
    /// What a vertical drag does, decided by its first move.
    enum DragMode {
        case pull, back
    }

    /// How far the press's finger moves before its drag is read as one.
    static let dragSlop: CGFloat = 6

    /// A pull may start: the rail is up, offers the panel, and the panel is
    /// not up yet.
    var canPull: Bool {
        isPresented && !isClosing && !isExpanded && showsExpandButton && backSwipe == nil && presence.target != 0
    }

    /// A drag may start that way: up, a pull; down, the way back.
    func canDrag(upward: Bool) -> Bool { upward ? canPull : canSwipeBack }

    /// The pull's model for this window.
    var pullModel: ReactionPanelPull { ReactionPanelPull(dimension: host.bounds.height) }

    // MARK: - Fingers

    /// Follows the press's own recogniser while its finger stays down: its
    /// carrying on up is the pull, down the way back.
    func follow(_ finger: UIGestureRecognizer) {
        guard finger.state == .began || finger.state == .changed else { return }
        stopFollowingFinger()
        followedFinger = finger
        fingerStartY = finger.location(in: host).y
        fingerSamples = []
        dragMode = nil
        finger.addTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
    }

    func stopFollowingFinger() {
        followedFinger?.removeTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
        followedFinger = nil
    }

    func fingerChanged(_ finger: UIGestureRecognizer) {
        guard finger === followedFinger else { return }
        let y = finger.location(in: host).y
        switch finger.state {
        case .began, .changed:
            fingerSamples = Array((fingerSamples + [(y, CACurrentMediaTime())]).suffix(4))
            let translation = y - fingerStartY
            if dragMode == nil {
                guard abs(translation) >= Self.dragSlop else { return }
                beginDrag(upward: translation < 0)
            }
            dragMoved(by: translation)
        default:
            let velocity = fingerVelocity()
            stopFollowingFinger()
            dragEnded(velocity: velocity)
        }
    }

    /// The followed finger's downward speed at its lift, from its last
    /// moves (a long press reports none of its own); 0 if it rested.
    private func fingerVelocity() -> CGFloat {
        guard let last = fingerSamples.last, let first = fingerSamples.first,
              last.time > first.time, CACurrentMediaTime() - last.time < 0.1 else { return 0 }
        return (last.y - first.y) / CGFloat(last.time - first.time)
    }

    func panChanged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            if pan === host.cardPan { stopGridScroll() }
            beginDrag(upward: pan.velocity(in: host).y < 0)
            dragMoved(by: pan.translation(in: host).y)
        case .changed:
            dragMoved(by: pan.translation(in: host).y)
        case .ended:
            dragEnded(velocity: pan.velocity(in: host).y)
        default:
            dragEnded(velocity: 0)
        }
    }

    /// The panel's grid stops scrolling under the swipe that closes it.
    private func stopGridScroll() {
        guard let grid = card?.picker.collectionView else { return }
        grid.panGestureRecognizer.isEnabled = false
        grid.panGestureRecognizer.isEnabled = true
        grid.setContentOffset(CGPoint(x: grid.contentOffset.x, y: -grid.adjustedContentInset.top), animated: false)
    }

    // MARK: - One drag, two ways

    /// The drag's way, from its first move: up pulls, if it may; down goes
    /// back.
    func beginDrag(upward: Bool) {
        if upward, canPull {
            dragMode = .pull
        } else if !upward, canSwipeBack {
            dragMode = .back
            beginBackSwipe()
        } else {
            dragMode = nil
        }
    }

    /// The finger `translation` points below where the drag began
    /// (negative: above).
    func dragMoved(by translation: CGFloat) {
        switch dragMode {
        case .pull: pullMoved(by: -translation)
        case .back: backSwipeMoved(by: translation)
        case nil: break
        }
    }

    /// The finger lifted, moving `velocity` points per second down.
    func dragEnded(velocity: CGFloat) {
        let mode = dragMode
        dragMode = nil
        switch mode {
        case .pull: pullEnded(velocity: -velocity)
        case .back: backSwipeEnded(velocity: velocity)
        case nil: break
        }
    }

    // MARK: - The pull

    /// The finger has travelled `travel` points up from where the pull began
    /// (negative: back below it).
    func pullMoved(by travel: CGFloat) {
        guard canPull else { return }
        if pullBase == nil { beginPull() }
        pullTravel = max(0, (pullBase ?? 0) + travel)
        let model = pullModel
        if model.crossesThreshold(travel: pullTravel) {
            pullBase = nil
            expand(fromPull: true)
            return
        }
        guard !motionReduced else { return }
        applyStretch(model.offset(forTravel: pullTravel))
    }

    /// A pull starts, from where the rail stands (mid-spring, it goes on
    /// from there).
    private func beginPull() {
        stretchBack.stop()
        pullBase = pullModel.travel(forOffset: rail.stretch)
        preparePanel()
    }

    /// The finger lifted, moving `velocity` points per second up.
    func pullEnded(velocity: CGFloat) {
        guard pullBase != nil else { return }
        pullBase = nil
        guard canPull else { return }
        if pullModel.opensOnRelease(travel: pullTravel, velocity: velocity) {
            expand(fromPull: true)
        } else {
            springBackToRest()
        }
    }

    /// The rail stretched `offset` up, its bottom kept, the preview risen
    /// with it.
    func applyStretch(_ offset: CGFloat) {
        rail.setStretch(offset)
        render()
    }

    /// Lifted short of the threshold: the rail springs back.
    private func springBackToRest() {
        pullTravel = 0
        guard rail.stretch > 0 else { return }
        stretchBack.set(rail.stretch)
        stretchBack.run(to: 0, duration: ReactionPace.open)
    }

    #if DEBUG
    /// The finger's travel at the threshold in this window. Tests, the demo.
    public var debugThresholdTravel: CGFloat { pullModel.thresholdTravel }
    /// A finger's pull, `travel` points up, as the overlay's pan reports it.
    /// Tests, the demo.
    public func debugPull(by travel: CGFloat) { pullMoved(by: travel) }
    /// Its lift, `velocity` points per second up. Tests, the demo.
    public func debugEndPull(velocity: CGFloat = 0) { pullEnded(velocity: velocity) }
    /// A scripted pull for the demo: up to `travel` over `duration`, eased,
    /// then lifted when `releases`.
    public func debugScriptPull(to travel: CGFloat, over duration: TimeInterval, releases: Bool) {
        Task { @MainActor [weak self] in
            let start = CACurrentMediaTime()
            while let self, self.isPresented {
                let progress = min(1, (CACurrentMediaTime() - start) / max(0.01, duration))
                self.pullMoved(by: travel * CGFloat(progress * progress * (3 - 2 * progress)))
                guard progress < 1 else { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            if releases { self?.pullEnded(velocity: 0) }
        }
    }
    #endif
}
