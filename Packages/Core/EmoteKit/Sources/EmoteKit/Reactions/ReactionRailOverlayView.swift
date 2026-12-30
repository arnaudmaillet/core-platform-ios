import DesignSystem
import UIKit

/// What the bubble holds (`ReactionPopover`): the rail, the library, the arrow. A
/// vertical swipe opens the library or goes back, the way
/// `RailPlacement.Direction` says — on the library too, once its grid is at
/// the end it goes back from (`cardPan`); a long press on an emote repeats it
/// (`hold`, #3216). A tap outside is `ReactionOutsideTap`'s, and closes.
@MainActor
final class ReactionRailOverlayView: UIView, UIGestureRecognizerDelegate {
    /// Laid out: the bubble has a new size.
    var onLayout: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPan: ((UIPanGestureRecognizer) -> Void)?
    /// The press's own recogniser moved (`ReactionRailOverlay.follow`).
    var onFinger: ((UIGestureRecognizer) -> Void)?
    /// Whether a drag may start now, down or up; `onCard`, over the grid.
    var canDrag: ((_ down: Bool, _ onCard: Bool) -> Bool)?
    /// Whether a long press at a point is an emote's, and its way (#3216).
    var canHold: ((CGPoint) -> Bool)?
    var onHold: ((UIGestureRecognizer.State, CGPoint) -> Void)?
    let hold = UILongPressGestureRecognizer()
    let pan = UIPanGestureRecognizer()
    /// The drag on the library itself, its grid at its end.
    let cardPan = UIPanGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "reaction-rail.overlay"
        for recogniser in [pan, cardPan] {
            recogniser.addTarget(self, action: #selector(panned(_:)))
            recogniser.delegate = self
            recogniser.maximumNumberOfTouches = 1
        }
        addGestureRecognizer(pan)
        hold.minimumPressDuration = AppControl.Metrics.holdDuration
        hold.addTarget(self, action: #selector(held(_:)))
        hold.delegate = self
        addGestureRecognizer(hold)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }

    @objc private func panned(_ pan: UIPanGestureRecognizer) { onPan?(pan) }
    @objc private func held(_ hold: UILongPressGestureRecognizer) { onHold?(hold.state, hold.location(in: self)) }
    @objc func fingerChanged(_ finger: UIGestureRecognizer) { onFinger?(finger) }

    /// The library, whose touches are its own but for `cardPan`.
    weak var card: UIView? {
        didSet {
            guard card !== oldValue else { return }
            oldValue?.removeGestureRecognizer(cardPan)
            card?.addGestureRecognizer(cardPan)
        }
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard gestureRecognizer !== cardPan, gestureRecognizer !== hold, let view = touch.view else { return true }
        if let card, view.isDescendant(of: card) { return false }
        return true
    }

    /// The library's drag tracks alongside its grid's scroll, which it stops
    /// once it begins.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === cardPan && otherGestureRecognizer !== hold
    }

    /// A drag more vertical than sideways, the way it may go.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === hold { return canHold?(hold.location(in: self)) == true }
        guard let recogniser = gestureRecognizer as? UIPanGestureRecognizer,
              recogniser === pan || recogniser === cardPan
        else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = recogniser.velocity(in: self)
        guard abs(velocity.y) > abs(velocity.x) else { return false }
        return canDrag?(velocity.y > 0, recogniser === cardPan) == true
    }

    override func accessibilityPerformEscape() -> Bool {
        onEscape?()
        return true
    }
}
