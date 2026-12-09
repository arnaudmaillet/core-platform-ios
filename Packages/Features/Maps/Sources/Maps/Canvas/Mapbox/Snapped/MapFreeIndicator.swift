import DesignSystem
import QuartzCore
import UIKit

/// What the lasting free mode wears (#2809): the edge light (`edge`,
/// `MapFreeGlowMetalView`) or the pill. Shown and hidden from the double tap's
/// point.
@MainActor
protocol MapFreeIndicator: UIView {
    func show(from point: CGPoint, wave: MapFreeWave)
    func hide(into point: CGPoint, wave: MapFreeWave, completion: @escaping () -> Void)
}

/// The pill (#2809, `pill`, to compare): a small glass pill under the top
/// bar — four arrows and "Free" — born as the ripple passes it. A tap on it
/// leaves the free mode.
@MainActor
final class MapFreePillView: UIView, MapFreeIndicator {
    var onTap: (() -> Void)?
    private let glass = UIVisualEffectView(effect: UIGlassEffect())
    private let label = UILabel()
    private let icon = UIImageView(image: UIImage(systemName: "arrow.up.and.down.and.arrow.left.and.right"))

    override init(frame: CGRect) {
        super.init(frame: frame)
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Free navigation"
        accessibilityHint = "Leaves free navigation"
        label.text = "Free"
        label.font = .preferredFont(forTextStyle: .subheadline).withWeight(.semibold)
        label.adjustsFontForContentSizeCategory = true
        icon.preferredSymbolConfiguration = UIImage.SymbolConfiguration(textStyle: .subheadline, scale: .small)
        icon.tintColor = .label
        let row = UIStackView(arrangedSubviews: [icon, label])
        row.spacing = 6
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        glass.contentView.addSubview(row)
        glass.translatesAutoresizingMaskIntoConstraints = false
        addSubview(glass)
        NSLayoutConstraint.activate([
            glass.leadingAnchor.constraint(equalTo: leadingAnchor),
            glass.trailingAnchor.constraint(equalTo: trailingAnchor),
            glass.topAnchor.constraint(equalTo: topAnchor), glass.bottomAnchor.constraint(equalTo: bottomAnchor),
            row.leadingAnchor.constraint(equalTo: glass.contentView.leadingAnchor, constant: 14),
            row.trailingAnchor.constraint(equalTo: glass.contentView.trailingAnchor, constant: -14),
            row.topAnchor.constraint(equalTo: glass.contentView.topAnchor, constant: 8),
            row.bottomAnchor.constraint(equalTo: glass.contentView.bottomAnchor, constant: -8),
        ])
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        glass.layer.cornerRadius = bounds.height / 2
        glass.clipsToBounds = true
    }

    override func accessibilityActivate() -> Bool {
        tapped()
        return true
    }

    @objc private func tapped() { onTap?() }

    /// Born when the ripple reaches it: a pop from nothing.
    func show(from point: CGPoint, wave: MapFreeWave) {
        let distance = hypot(center.x - point.x, center.y - point.y)
        let travel = Double(Float(distance) / wave.tuning.rippleSpeed)
        let delay = UIAccessibility.isReduceMotionEnabled ? 0 : travel
        alpha = 0
        transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 0.6, y: 0.6)
        UIView.animate(withDuration: 0.35, delay: delay, usingSpringWithDamping: 0.75, initialSpringVelocity: 0) {
            self.alpha = 1
            self.transform = .identity
        }
    }

    func hide(into point: CGPoint, wave: MapFreeWave, completion: @escaping () -> Void) {
        UIView.animate(withDuration: 0.2, animations: {
            self.alpha = 0
            if !UIAccessibility.isReduceMotionEnabled { self.transform = CGAffineTransform(scaleX: 0.6, y: 0.6) }
        }, completion: { _ in completion() })
    }
}

private extension UIFont {
    func withWeight(_ weight: UIFont.Weight) -> UIFont {
        let descriptor = fontDescriptor.addingAttributes([.traits: [UIFontDescriptor.TraitKey.weight: weight]])
        return UIFont(descriptor: descriptor, size: 0)
    }
}
