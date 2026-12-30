import DesignSystem
import UIKit

/// The vertical drag (#3088, #3215, #3216; `ReactionDrag` has the measures): from
/// the rail to the library and back, along the way the arrow points, the bubble
/// under the finger; on past the rail, iOS's own closing.
///
/// - **The release** finishes or gives back, on the pace's spring at the
///   finger's speed.
/// - **Interruptible**: a drag takes the bubble where it stands.
/// - **From** the long press's own finger carrying on, or a new touch on the
///   rail, the arrow, or the library with its grid at its end.
/// - **The long press's finger can pick nothing**: UIKit gives a touch to one
///   view for as long as it lasts, and this one's is the page's ♥, although
///   the finger may now rest on an emote or on the arrow. Here its recogniser
///   is only followed, past `dragSlop`; while it is down no other finger
///   drags.
extension ReactionRailOverlay {
    /// A drag under way.
    struct Drag {
        let model: ReactionDrag
        var travel: CGFloat = 0
        /// The tick at the release's threshold has played.
        var isArmed = false
    }

    /// How far the press's finger moves before its drag is read as one.
    static let dragSlop: CGFloat = 6

    private var sign: CGFloat { placement?.direction.sign ?? 1 }

    /// A drag may go toward the library while it is not fully grown; or back.
    func canDrag(down: Bool, onCard: Bool = false) -> Bool {
        guard isPresented, !isClosing else { return false }
        if (down ? 1 : -1) == sign { return !onCard && showsExpandButton && grown < 1 }
        // The grid scrolls first, up to the end the drag goes back from.
        return !onCard || card?.picker.isScrolled(to: down ? .top : .bottom) == true
    }

    // MARK: - Fingers

    /// Follows the press's own recogniser while its finger stays down.
    func follow(_ finger: UIGestureRecognizer) {
        guard finger.state == .began || finger.state == .changed else { return }
        stopFollowingFinger()
        followedFinger = finger
        fingerStartY = finger.location(in: window).y
        fingerSamples = []
        finger.addTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
    }

    func stopFollowingFinger() {
        followedFinger?.removeTarget(host, action: #selector(ReactionRailOverlayView.fingerChanged(_:)))
        followedFinger = nil
    }

    func fingerChanged(_ finger: UIGestureRecognizer) {
        guard finger === followedFinger else { return }
        let y = finger.location(in: window).y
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

    /// The bubble's own pan, or the library's; in the window's space, for the
    /// bubble moves under the finger.
    func panChanged(_ pan: UIPanGestureRecognizer) {
        switch pan.state {
        case .began:
            if pan === host.cardPan { card?.picker.stopScrolling() }
            beginDrag(down: pan.velocity(in: window).y > 0, onCard: pan === host.cardPan)
            dragMoved(by: pan.translation(in: window).y)
        case .changed:
            dragMoved(by: pan.translation(in: window).y)
        case .ended:
            dragEnded(velocity: pan.velocity(in: window).y)
        default:
            dragEnded(velocity: 0)
        }
    }

    // MARK: - The drag

    /// The drag catches the bubble where it stands.
    func beginDrag(down: Bool, onCard: Bool = false) {
        guard drag == nil, canDrag(down: down, onCard: onCard) else { return }
        panelShare.stop()
        if isExpanded { beginFold() }
        card?.isFolding = false
        drag = Drag(model: ReactionDrag(panelTravel: showsExpandButton ? (growth?.travel ?? 0) : 0, start: grown))
    }

    /// The finger `translation` points below where the drag began.
    func dragMoved(by translation: CGFloat) {
        guard var drag else { return }
        drag.travel = translation * sign
        guard !drag.model.closes(at: drag.travel) else {
            self.drag = nil
            // On the rail again, which goes home as from a tap outside.
            if isExpanded { panelClosed() }
            return dismiss()
        }
        let share = drag.model.share(at: drag.travel)
        if !drag.isArmed, drag.model.start < ReactionDrag.opensPast, share >= ReactionDrag.opensPast {
            drag.isArmed = true
            Haptics.play(.armed)
        }
        self.drag = drag
        if share > 0, !isExpanded { mountPanel() }
        guard isExpanded else { return }
        // Grown back whole, it gave a scrolled grid its scroll again: the
        // same finger folding it once more starts a new fold.
        if grown == 1, share < 1 { beginFold() }
        panelShare.set(share)
    }

    /// The finger lifted, moving `velocity` points per second down.
    func dragEnded(velocity: CGFloat) {
        guard let drag else { return }
        self.drag = nil
        guard isExpanded else { return }
        let velocity = velocity * sign
        let speed = drag.model.shareVelocity(velocity)
        if drag.model.opens(at: drag.travel, velocity: velocity) {
            growPanel(velocity: speed)
        } else {
            foldPanel(velocity: speed)
        }
    }

    #if DEBUG
    /// A finger's drag, `translation` points down, as the bubble's pan reports it
    /// (the first call begins it, its way the first move's). Tests, the demo.
    public func debugDrag(by translation: CGFloat) {
        if drag == nil { beginDrag(down: translation > 0) }
        dragMoved(by: translation)
    }

    /// Its lift, `velocity` points per second down. Tests, the demo.
    public func debugEndDrag(velocity: CGFloat = 0) { dragEnded(velocity: velocity) }
    /// A finger's swipe, `opening` points toward the library (negative: back).
    /// The demo.
    public func debugSwipe(_ opening: CGFloat) {
        debugDrag(by: opening * sign)
        debugEndDrag()
    }
    #endif
}
