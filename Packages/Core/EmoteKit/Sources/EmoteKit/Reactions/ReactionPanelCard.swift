import UIKit

/// The card the reaction rail grows into (#3078): the rail's own platter —
/// its fill, its corners, its shadow — holding the emote keyboard's panel
/// (`EmotePickerView`, embedded), whose first row is the rail's emotes.
///
/// While it grows, the panel keeps its final size and the card's edges
/// reveal it (`pickerOffset`): the first row stays on the rail's emotes as
/// the top edge rises over the section title, and the bottom edge falls
/// over the rows (`ReactionPanelGrowth`).
@MainActor
final class ReactionPanelCard: UIView {
    let picker: EmotePickerView
    private let platter = UIView()
    /// The rail's corner radius, kept as it grows.
    var cornerRadius: CGFloat = ReactionRailLayout.height / 2 { didSet { setNeedsLayout() } }
    /// The panel's size: the card's final one, fixed while the card grows.
    var pickerSize: CGSize = .zero { didSet { setNeedsLayout() } }
    /// Where the panel stands in the card: zero once grown.
    var pickerOffset: CGPoint = .zero { didSet { setNeedsLayout() } }

    init(picker: EmotePickerView) {
        self.picker = picker
        super.init(frame: .zero)
        accessibilityIdentifier = "reaction-panel"
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = ReactionRailView.shadowOpacity
        layer.shadowRadius = ReactionRailView.shadowRadius
        layer.shadowOffset = ReactionRailView.shadowOffset
        platter.backgroundColor = ReactionRailView.platterFill
        platter.layer.cornerCurve = .circular
        platter.clipsToBounds = true
        addSubview(platter)
        platter.addSubview(picker)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        platter.frame = bounds
        platter.layer.cornerRadius = cornerRadius
        picker.frame = CGRect(origin: pickerOffset, size: pickerSize)
        layer.shadowPath = ReactionRailShape.rounded(bounds, radius: cornerRadius)
    }

    /// The shadow follows the card's growth from `start` (its path then),
    /// on the card's own spring: a `UIView` animation leaves it behind.
    func animateShadow(from start: CGPath?, response: TimeInterval) {
        guard let start else { return }
        let spring = CASpringAnimation(perceptualDuration: response, bounce: 0)
        spring.keyPath = "shadowPath"
        spring.fromValue = start
        spring.toValue = layer.shadowPath
        spring.duration = spring.settlingDuration
        layer.add(spring, forKey: "grow.shadow")
    }

    /// A still of `view` (the rail's chevron) at `frame` in the panel's
    /// space, fading and shrinking away as Telegram's does.
    func fadeOut(_ ghost: UIView, at frame: CGRect, duration: TimeInterval) {
        ghost.frame = frame
        ghost.isUserInteractionEnabled = false
        picker.addSubview(ghost)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseOut]) {
            ghost.alpha = 0
            ghost.transform = CGAffineTransform(scaleX: 0.01, y: 0.01)
        } completion: { _ in
            ghost.removeFromSuperview()
        }
    }
}
