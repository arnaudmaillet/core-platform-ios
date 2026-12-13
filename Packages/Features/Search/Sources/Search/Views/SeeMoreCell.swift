import DesignSystem
import UIKit

/// The row that ends a truncated Recent section: "See more", and how many
/// more there are.
///
/// The count is in the row rather than left implicit. "See more" alone asks
/// the viewer to tap to find out whether it is worth tapping; "See 7 more"
/// is a row they can decide about without spending a tap on it.
///
/// The only row on this screen that is NOT a `PersonListCell`: it is a control
/// rather than a thing, so it takes no disc and leaves the leading column to
/// the rows it belongs to. It is one line of the compact list it ends, so it
/// stands on that list's one-line height: 48 pt (#2853).
///
/// ⚠️ LAID OUT BY HAND, as `PersonListCell` is. A `UIListContentConfiguration`
/// keeps a floor of its own under the margins it is given: asked for 48, it
/// drew 52 (measured, 2026-12-12).
final class SeeMoreCell: UICollectionViewListCell {
    private static let glyphSide: CGFloat = 22

    private let glyph = UIImageView()
    private let label = UILabel()
    private var topPin: NSLayoutConstraint?
    private var bottomPin: NSLayoutConstraint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        // Tinted, not label-coloured: this row is a control, and the rows
        // above it are content. Same weight of type, different job.
        glyph.image = UIImage.symbol(named: "core.chevron.down", configuration: AppSymbol.textStyle(.body))
        glyph.tintColor = .tintColor
        glyph.contentMode = .center
        label.font = .appFont(forTextStyle: .subheadline)
        label.adjustsFontForContentSizeCategory = true
        label.textColor = .tintColor

        let row = UIStackView(arrangedSubviews: [glyph, label])
        row.alignment = .center
        row.spacing = Spacing.lg
        let top = row.topAnchor.constraint(equalTo: contentView.topAnchor)
        let bottom = contentView.bottomAnchor.constraint(equalTo: row.bottomAnchor)
        topPin = top
        bottomPin = bottom
        row.constrain(in: contentView) { parent in
            top
            bottom
            row.leadingAnchor.constraint(equalTo: parent.layoutMarginsGuide.leadingAnchor)
            row.trailingAnchor.constraint(lessThanOrEqualTo: parent.layoutMarginsGuide.trailingAnchor)
            glyph.widthAnchor.constraint(equalToConstant: Self.glyphSide)
            glyph.heightAnchor.constraint(equalToConstant: Self.glyphSide)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(hiddenCount: Int) {
        label.text = "See \(hiddenCount) more"
        accessibilityLabel = label.text
        // The compact list's one-line height, from this row's own content;
        // a larger text size grows it.
        let inset = PersonListKind.shortcuts.density.verticalInset(
            forContentHeight: max(Self.glyphSide, label.intrinsicContentSize.height)
        )
        topPin?.constant = inset
        bottomPin?.constant = inset
    }
}
