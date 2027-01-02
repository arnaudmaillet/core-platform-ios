import DesignSystem
import UIKit

/// "On the map" on the line over a keyboard (#3272): the place alone, its pin
/// before it, on one line whatever the text size.
///
/// ```
///   (📍 Around Bercy)                    @  ☺
/// ```
final class PostPlaceCompactRow: UIControl {
    var onTap: (() -> Void)?
    private(set) var value: String?

    private let plate = UIView()
    private let pin = UIImageView()
    private let valueLabel = UILabel()

    override init(frame: CGRect) {
        super.init(frame: frame)
        valueLabel.font = .appFont(forTextStyle: .subheadline)
        valueLabel.adjustsFontForContentSizeCategory = true
        valueLabel.textColor = .label
        pin.tintColor = .secondaryLabel
        pin.preferredSymbolConfiguration = .init(textStyle: .subheadline)
        pin.setContentHuggingPriority(.required, for: .horizontal)
        pin.setContentCompressionResistancePriority(.required, for: .horizontal)
        plate.backgroundColor = Surface.cardOnPlainPage
        plate.cornerConfiguration = .capsule()
        plate.isUserInteractionEnabled = false

        let line = UIStackView(arrangedSubviews: [pin, valueLabel])
        line.alignment = .center
        line.spacing = Spacing.xs
        line.pin(to: plate, insets: NSDirectionalEdgeInsets(
            top: Spacing.sm, leading: Spacing.md, bottom: Spacing.sm, trailing: Spacing.md
        ))
        plate.translatesAutoresizingMaskIntoConstraints = false
        addSubview(plate)
        NSLayoutConstraint.activate([
            plate.leadingAnchor.constraint(equalTo: leadingAnchor),
            plate.trailingAnchor.constraint(equalTo: trailingAnchor),
            plate.centerYAnchor.constraint(equalTo: centerYAnchor),
            plate.topAnchor.constraint(greaterThanOrEqualTo: topAnchor),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = PostPlaceCopy.rowTitle
        accessibilityHint = "Choose where others see this post"
        accessibilityIdentifier = "post.onTheMap"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isHighlighted: Bool {
        didSet { plate.alpha = isHighlighted ? 0.5 : 1 }
    }

    func show(_ value: String, isOnTheMap: Bool) {
        self.value = value
        valueLabel.text = value
        pin.image = (isOnTheMap ? AppSymbol.mappin : .mappinSlash).image(role: .control)
        accessibilityValue = value
    }
}
