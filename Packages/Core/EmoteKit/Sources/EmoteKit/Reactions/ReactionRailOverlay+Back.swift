import UIKit

/// The swipe down back to the post (#3088, the owner: « un swipe vers le bas
/// retourne au post, en interactif »; `ReactionBackSwipe` has the measures).
///
/// - **In step with the finger**: the finger sets the shares themselves —
///   the panel's (`panelShare`), then the preview's (`presence`) — so the
///   copy flies home, the rail drops away and the page's interface comes
///   back exactly as far as the finger has gone, both ways.
/// - **The panel up**: the swipe closes it first, the card's top edge
///   coming down onto the rail, which takes its row back; the finger then
///   carries on home. Once closed, the panel stays closed for that swipe.
/// - **The release** finishes it (past halfway, or flicked down) or springs
///   it back (short of halfway, or flicked up), on the pace's spring at the
///   finger's speed: the close's 0.16 s home, the opening's 0.2 s back up.
/// - **Interruptible**: a swipe takes the shares where they stand — the
///   opening still under way, a spring back, or a close another swipe let
///   go — and goes on from there.
/// - From the long press's own finger carrying on down, or a new touch on
///   the dimmed page, the rail, or the panel scrolled to its top.
extension ReactionRailOverlay {
    /// A swipe under way: where it caught the shares, its model, how far
    /// the finger has gone, and the travel that closed the panel.
    struct BackSwipe {
        var start: ReactionBackSwipe.Shares
        var model: ReactionBackSwipe
        var translation: CGFloat = 0
        var panelClosedAt: CGFloat = 0
    }

    /// A swipe back may start: the rail up, or a close a swipe let go.
    var canSwipeBack: Bool { (isPresented && !isClosing) || closeIsCatchable }

    /// The finger's travel that closes the panel: the card's top coming down
    /// onto the rail's capsule, never under 120 pt.
    private var panelTravel: CGFloat {
        guard isExpanded, let pose = panelPose else { return 0 }
        let capsuleTop = railRest.minY + ReactionRailLayout.tailDepth
        return max(120, capsuleTop - pose.to.minY)
    }

    /// The swipe catches the shares where they stand.
    func beginBackSwipe() {
        if closeIsCatchable, !isPresented {
            // A close another swipe let go, caught on its way home.
            isPresented = true
            isClosing = false
        }
        closeIsCatchable = false
        presence.stop()
        panelShare.stop()
        pullBase = nil
        if isExpanded { prepareCollapse() }
        let start = ReactionBackSwipe.Shares(panel: isExpanded ? panelShare.value : 0, presence: presence.value)
        backSwipe = BackSwipe(
            start: start, model: ReactionBackSwipe(panelTravel: panelTravel, dimension: host.bounds.height)
        )
    }

    /// The finger `translation` points below where the swipe began.
    func backSwipeMoved(by translation: CGFloat) {
        guard var swipe = backSwipe else { return }
        swipe.translation = translation
        backSwipe = swipe
        let shares = swipe.model.shares(from: swipe.start, translation: translation - swipe.panelClosedAt)
        if isExpanded {
            guard shares.panel <= 0 else {
                panelShare.set(shares.panel)
                return
            }
            // The panel closed under the finger: the rest of the way is home.
            panelShare.set(0)
            panelClosed()
            let closedAt = swipe.start.panel * swipe.model.panelTravel
            backSwipe = BackSwipe(
                start: ReactionBackSwipe.Shares(panel: 0, presence: swipe.start.presence),
                model: ReactionBackSwipe(panelTravel: 0, dimension: host.bounds.height),
                translation: translation, panelClosedAt: closedAt
            )
        }
        presence.set(shares.presence)
    }

    /// The finger lifted, moving `velocity` points per second down: home or
    /// back up, at its speed.
    func backSwipeEnded(velocity: CGFloat) {
        guard let swipe = backSwipe else { return }
        backSwipe = nil
        let shares = ReactionBackSwipe.Shares(panel: isExpanded ? panelShare.value : 0, presence: presence.value)
        let travel = swipe.translation - swipe.panelClosedAt
        let target = swipe.model.release(shares, travel: travel, velocity: velocity)
        if isExpanded {
            let speed = swipe.model.shareVelocity(velocity, panel: true)
            if target.panel == 0 {
                collapsePanel(velocity: speed)
            } else {
                panelShare.run(to: 1, duration: ReactionPace.open, velocity: speed)
            }
            return
        }
        let speed = swipe.model.shareVelocity(velocity, panel: false)
        if target.presence == 0 {
            close(animated: true, velocity: speed, catchable: true)
        } else {
            presence.run(to: 1, duration: ReactionPace.open, velocity: speed)
        }
    }

    #if DEBUG
    /// A swipe down `translation` points, as the overlay's pan reports it
    /// (the first call begins it). Tests.
    public func debugSwipeBack(by translation: CGFloat) {
        if backSwipe == nil {
            guard canSwipeBack else { return }
            dragMode = .back
            beginBackSwipe()
        }
        backSwipeMoved(by: translation)
    }

    /// Its lift, `velocity` points per second down. Tests.
    public func debugEndSwipeBack(velocity: CGFloat = 0) {
        dragMode = nil
        backSwipeEnded(velocity: velocity)
    }

    /// Whether a swipe back is under way. Tests.
    public var debugIsSwipingBack: Bool { backSwipe != nil }

    /// A scripted swipe down for the demo: `translation` points over
    /// `duration`, eased, then lifted (at rest: the release decides).
    public func debugScriptSwipeBack(to translation: CGFloat, over duration: TimeInterval) {
        Task { @MainActor [weak self] in
            let start = CACurrentMediaTime()
            while let self, self.isPresented || self.backSwipe != nil {
                let progress = min(1, (CACurrentMediaTime() - start) / max(0.01, duration))
                self.debugSwipeBack(by: translation * CGFloat(progress * progress * (3 - 2 * progress)))
                guard progress < 1 else { break }
                try? await Task.sleep(for: .milliseconds(8))
            }
            self?.debugEndSwipeBack()
        }
    }
    #endif
}
