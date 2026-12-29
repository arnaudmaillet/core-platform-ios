import DesignSystem
import UIKit

/// The vertical drag (#3088, #3215; `ReactionDrag` has the measures): one
/// line from the post to the rail to the library, along the way the arrow
/// points.
///
/// - **In step with the finger**: it sets the shares themselves, the
///   library's (`panelShare`) and the rail's (`presence`), 1:1, both ways —
///   through the rail and on, if it goes that far.
/// - **The release** finishes or gives back, on the pace's spring at the
///   finger's speed.
/// - **Interruptible**: a drag takes the shares where they stand — a growth
///   under way, a fold, or a close another drag let go.
/// - **From** the long press's own finger carrying on, or a new touch on the
///   page, the rail, the arrow, or the library with its grid at its end.
/// - **The long press's finger can pick nothing**: UIKit gives a touch to one
///   view for as long as it lasts, and this one's is the page's ♥, although
///   the finger may now rest on an emote or on the arrow. Here its recogniser
///   is only followed, past `dragSlop`; while it is down no other finger
///   drags.
extension ReactionRailOverlay {
    /// A drag under way: where it caught the shares, its model, how far it has
    /// gone toward the library.
    struct Drag {
        let start: ReactionDrag.Shares
        let model: ReactionDrag
        var travel: CGFloat = 0
        /// The tick at the release's threshold has played.
        var isArmed = false
    }

    /// How far the press's finger moves before its drag is read as one.
    static let dragSlop: CGFloat = 6

    private var sign: CGFloat { placement?.direction.sign ?? 1 }

    /// A drag may go toward the library: the rail is up and it is not fully
    /// grown; or back. A close may be caught, but for the end of one from the
    /// library, where the rail leaves before the library is all folded: no
    /// place of the finger's line is there.
    func canDrag(down: Bool, onCard: Bool = false) -> Bool {
        let catches = closeIsCatchable && (panelShare.value == 0 || presence.value == 1)
        guard (isPresented && !isClosing) || catches else { return false }
        if (down ? 1 : -1) == sign { return !onCard && showsExpandButton && panelShare.value < 1 }
        // The grid scrolls first, up to the end the drag goes back from.
        return !onCard || card?.picker.isScrolled(to: down ? .top : .bottom) == true
    }

    // MARK: - Fingers

    /// Follows the press's own recogniser while its finger stays down.
    func follow(_ finger: UIGestureRecognizer) {
        guard finger.state == .began || finger.state == .changed else { return }
        stopFollowingFinger()
        followedFinger = finger
        fingerStartY = finger.location(in: host).y
        fingerSamples = []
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
            if drag == nil {
                guard abs(translation) >= Self.dragSlop else { return }
                beginDrag(down: translation > 0)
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
            if pan === host.cardPan { card?.picker.stopScrolling() }
            beginDrag(down: pan.velocity(in: host).y > 0, onCard: pan === host.cardPan)
            dragMoved(by: pan.translation(in: host).y)
        case .changed:
            dragMoved(by: pan.translation(in: host).y)
        case .ended:
            dragEnded(velocity: pan.velocity(in: host).y)
        default:
            dragEnded(velocity: 0)
        }
    }

    // MARK: - The drag

    /// The drag catches the shares where they stand.
    func beginDrag(down: Bool, onCard: Bool = false) {
        guard drag == nil, canDrag(down: down, onCard: onCard) else { return }
        if closeIsCatchable, !isPresented {
            isPresented = true
            isClosing = false
        }
        closeIsCatchable = false
        leaving.stop()
        panelShare.stop()
        if isExpanded { beginFold() }
        card?.isFolding = false
        // Toward the library while the rail is still opening: it goes on
        // opening by itself, and the finger has the library at once.
        let arrives = (down ? 1 : -1) == sign && (presence.target ?? presence.value) == 1
        if !arrives { presence.stop() }
        drag = Drag(
            start: ReactionDrag.Shares(
                panel: isExpanded ? panelShare.value : 0, presence: arrives ? 1 : presence.value
            ),
            model: ReactionDrag(
                panelTravel: showsExpandButton ? (growth?.travel ?? 0) : 0, dimension: host.bounds.height
            )
        )
    }

    /// The finger `translation` points below where the drag began.
    func dragMoved(by translation: CGFloat) {
        guard var drag else { return }
        drag.travel = translation * sign
        let shares = drag.model.shares(from: drag.start, travel: drag.travel)
        if !drag.isArmed, drag.start.panel < ReactionDrag.opensPast, shares.panel >= ReactionDrag.opensPast {
            drag.isArmed = true
            Haptics.play(.armed)
        }
        self.drag = drag
        if shares.panel > 0, !isExpanded { mountPanel() }
        if isExpanded {
            // Grown back whole, it gave a scrolled grid its scroll again: the
            // same finger folding it once more starts a new fold.
            if panelShare.value == 1, shares.panel < 1 { beginFold() }
            panelShare.set(shares.panel)
        }
        guard shares.presence < 1 || !presence.isRunning else { return }
        if shares.presence < 1, slideStart == nil { slideStart = drag.start.presence }
        presence.set(shares.presence)
    }

    /// The finger lifted, moving `velocity` points per second down.
    func dragEnded(velocity: CGFloat) {
        guard let drag else { return }
        self.drag = nil
        let velocity = velocity * sign
        let shares = ReactionDrag.Shares(panel: isExpanded ? panelShare.value : 0, presence: presence.value)
        let target = drag.model.release(shares, from: drag.start, travel: drag.travel, velocity: velocity)
        // Brought back whole: a later close fades where it stands.
        if shares.presence == 1 { slideStart = nil }
        if shares.panel > 0 {
            let speed = drag.model.shareVelocity(velocity, panel: true)
            if target.panel == 1 { growPanel(velocity: speed) } else { foldPanel(velocity: speed) }
            return
        }
        if isExpanded { panelClosed() }
        guard shares.presence < 1, !presence.isRunning else { return }
        let speed = drag.model.shareVelocity(velocity, panel: false)
        if target.presence == 0 {
            close(animated: true, velocity: speed, catchable: true)
        } else {
            presence.run(to: 1, duration: ReactionPace.open, velocity: speed) { [weak self] in self?.slideStart = nil }
        }
    }

    #if DEBUG
    /// A finger's drag, `translation` points down, as the overlay's pan
    /// reports it (the first call begins it, its way the first move's). Tests,
    /// the demo.
    public func debugDrag(by translation: CGFloat) {
        if drag == nil { beginDrag(down: translation > 0) }
        dragMoved(by: translation)
    }

    /// Its lift, `velocity` points per second down. Tests, the demo.
    public func debugEndDrag(velocity: CGFloat = 0) { dragEnded(velocity: velocity) }
    public var debugIsDragging: Bool { drag != nil }

    /// A scripted drag for the demo, `opening` points toward the library
    /// (negative: back), eased over `duration`, by way of `through` first when
    /// given; then lifted at rest.
    public func debugScriptDrag(_ opening: CGFloat, through turn: CGFloat? = nil, over duration: TimeInterval) {
        let way = sign
        Task { @MainActor [weak self] in
            var from: CGFloat = 0
            for stop in [turn, opening].compactMap({ $0 }) {
                let start = CACurrentMediaTime()
                while let self, self.isPresented || self.drag != nil {
                    let progress = min(1, (CACurrentMediaTime() - start) / max(0.01, duration))
                    let eased = CGFloat(progress * progress * (3 - 2 * progress))
                    let travel = (from + (stop - from) * eased) * way
                    if travel != 0 { self.debugDrag(by: travel) }
                    guard progress < 1 else { break }
                    try? await Task.sleep(for: .milliseconds(8))
                }
                from = stop
            }
            self?.debugEndDrag()
        }
    }
    #endif
}
