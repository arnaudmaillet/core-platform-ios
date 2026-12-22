import DesignSystem
import UIKit

/// The "On the map" row (#3102), the same on every compose screen: its title,
/// where others will see the post, and a chevron. The two stack once the text
/// is too large for one line. Its ground is its host's.
///
/// ```
///   On the map                Around Bercy  ›
/// ```
final class PostPlaceRowView: UIControl {
    var onTap: (() -> Void)?
    private(set) var value: String?

    private let titleLabel = UILabel()
    private let valueLabel = UILabel()
    private let chevron = UIImageView(image: AppSymbol.chevronRight.image(role: .control))
    private let words = UIStackView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        titleLabel.text = PostPlaceCopy.rowTitle
        titleLabel.font = .appFont(forTextStyle: .body)
        titleLabel.textColor = .label
        valueLabel.font = .appFont(forTextStyle: .body)
        valueLabel.textColor = .secondaryLabel
        for label in [titleLabel, valueLabel] {
            label.adjustsFontForContentSizeCategory = true
        }
        titleLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        titleLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
        chevron.tintColor = .tertiaryLabel
        chevron.preferredSymbolConfiguration = .init(textStyle: .footnote, scale: .medium)
        chevron.setContentHuggingPriority(.required, for: .horizontal)
        chevron.setContentCompressionResistancePriority(.required, for: .horizontal)

        words.addArrangedSubview(titleLabel)
        words.addArrangedSubview(valueLabel)
        words.spacing = Spacing.sm
        let line = UIStackView(arrangedSubviews: [words, chevron])
        line.alignment = .center
        line.spacing = Spacing.sm
        line.isUserInteractionEnabled = false
        line.translatesAutoresizingMaskIntoConstraints = false
        addSubview(line)
        NSLayoutConstraint.activate([
            line.topAnchor.constraint(equalTo: topAnchor, constant: Spacing.sm),
            line.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -Spacing.sm),
            line.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Spacing.lg),
            line.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.lg),
            heightAnchor.constraint(greaterThanOrEqualToConstant: 44)
        ])
        addAction(UIAction { [weak self] _ in self?.onTap?() }, for: .touchUpInside)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = PostPlaceCopy.rowTitle
        accessibilityHint = "Choose where others see this post"
        accessibilityIdentifier = "post.onTheMap"
        fitTheText()
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) {
            (view: PostPlaceRowView, _: UITraitCollection) in view.fitTheText()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isHighlighted: Bool {
        didSet { words.alpha = isHighlighted ? 0.5 : 1 }
    }

    func show(_ value: String) {
        self.value = value
        valueLabel.text = value
        accessibilityValue = value
    }

    private func fitTheText() {
        let isLarge = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
        words.axis = isLarge ? .vertical : .horizontal
        words.alignment = isLarge ? .fill : .firstBaseline
        valueLabel.textAlignment = isLarge ? .natural : .right
        valueLabel.numberOfLines = isLarge ? 0 : 1
    }
}
