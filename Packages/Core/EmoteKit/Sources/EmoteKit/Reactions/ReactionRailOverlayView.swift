import UIKit

/// The overlay's view, over the window: a tap outside the rail and the
/// panel closes; a vertical pan pulls the panel open (up, #3078) or goes
/// back to the post (down, #3088) — on the panel too, once its grid is at
/// its top (`cardPan`); VoiceOver stays inside it and its escape closes.
@MainActor
final class ReactionRailOverlayView: UIView, UIGestureRecognizerDelegate {
    var onTapOutside: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPan: ((UIPanGestureRecognizer) -> Void)?
    /// The press's own recogniser moved (`ReactionRailOverlay.follow`).
    var onFinger: ((UIGestureRecognizer) -> Void)?
    /// Whether a drag may start now, up or down.
    var canDrag: ((_ upward: Bool) -> Bool)?
    /// Whether the panel's grid is scrolled to its top.
    var cardIsAtTop: (() -> Bool)?
    private let tap = UITapGestureRecognizer()
    let pan = UIPanGestureRecognizer()
    /// The swipe down on the panel, its grid at its top: the panel closes
    /// in step with the finger, then the way home (#3088).
    let cardPan = UIPanGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "reaction-rail.overlay"
        accessibilityViewIsModal = true
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        for recogniser in [pan, cardPan] {
            recogniser.addTarget(self, action: #selector(panned(_:)))
            recogniser.delegate = self
        }
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func tapped() { onTapOutside?() }
    @objc private func panned(_ pan: UIPanGestureRecognizer) { onPan?(pan) }
    @objc func fingerChanged(_ finger: UIGestureRecognizer) { onFinger?(finger) }

    /// The rail, whose own touches are its slots' (a drag may start there).
    weak var rail: UIView?
    /// The panel, whose touches are its own but for `cardPan`.
    weak var card: UIView? {
        didSet {
            guard card !== oldValue else { return }
            oldValue?.removeGestureRecognizer(cardPan)
            card?.addGestureRecognizer(cardPan)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer !== cardPan, let view = touch.view else { return true }
        if let card, view.isDescendant(of: card) { return false }
        if gestureRecognizer === tap, let rail, view.isDescendant(of: rail) { return false }
        return true
    }

    /// The panel's swipe tracks alongside its grid's scroll, which it stops
    /// once it begins.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === cardPan
    }

    /// A drag more vertical than sideways: up pulls, down goes back; on the
    /// panel, down only, from its top.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard let recogniser = gestureRecognizer as? UIPanGestureRecognizer,
              recogniser === pan || recogniser === cardPan
        else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = recogniser.velocity(in: self)
        guard abs(velocity.y) > abs(velocity.x) else { return false }
        if recogniser === cardPan { return velocity.y > 0 && cardIsAtTop?() == true && canDrag?(false) == true }
        return canDrag?(velocity.y < 0) == true
    }

    override func accessibilityPerformEscape() -> Bool {
        onEscape?()
        return true
    }
}
