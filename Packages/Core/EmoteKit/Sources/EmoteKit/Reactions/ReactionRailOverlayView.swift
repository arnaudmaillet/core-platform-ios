import UIKit

/// The overlay's view, over the window: a tap outside the rail and the
/// library closes; a vertical drag opens the library or goes back, the way
/// `RailPlacement.Direction` says — on the library too, once its grid is at
/// the end it goes back from (`cardPan`); VoiceOver stays inside it and its
/// escape closes.
@MainActor
final class ReactionRailOverlayView: UIView, UIGestureRecognizerDelegate {
    var onTapOutside: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPan: ((UIPanGestureRecognizer) -> Void)?
    /// The press's own recogniser moved (`ReactionRailOverlay.follow`).
    var onFinger: ((UIGestureRecognizer) -> Void)?
    /// Whether a drag may start now, down or up; `onCard`, over the grid.
    var canDrag: ((_ down: Bool, _ onCard: Bool) -> Bool)?
    private let tap = UITapGestureRecognizer()
    let pan = UIPanGestureRecognizer()
    /// The drag on the library itself, its grid at its end.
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
            recogniser.maximumNumberOfTouches = 1
        }
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func tapped() { onTapOutside?() }
    @objc private func panned(_ pan: UIPanGestureRecognizer) { onPan?(pan) }
    @objc func fingerChanged(_ finger: UIGestureRecognizer) { onFinger?(finger) }

    /// What takes its own taps: the rail and the arrow (a drag may start on
    /// them).
    var controls: [UIView] = []
    /// The library, whose touches are its own but for `cardPan`.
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
        if gestureRecognizer === tap { return !controls.contains { view.isDescendant(of: $0) } }
        return true
    }

    /// The library's drag tracks alongside its grid's scroll, which it stops
    /// once it begins.
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        gestureRecognizer === cardPan
    }

    /// A drag more vertical than sideways, the way it may go.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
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
