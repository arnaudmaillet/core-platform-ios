import DesignSystem
import UIKit

/// THE FOLLOW'S PLACE ON A LINE OVER MEDIA (#3035): the button in a slot as
/// wide as its word with its insets, or as its glyph once folded.
///
/// ```
///   (◉) Noah Brandt [  Follow  ]     the word fills the slot
///   (◉) Bruno Co…   [ 👤+ ]          folded: as wide as the line is tall
/// ```
///
/// ⚠️ THE LINE NEVER MOVES FOR THE BUTTON (the owner, on device, 2026-12-19:
/// the word came back ~8 pt left of its place, over the name's last letter,
/// and slid home a second later). In a slot of a fixed width the line keeps
/// one layout while the button stands on it, its fade included. Folding
/// (#3044) is a layout decision of the host's (`setFolded`), not a state
/// change.
public final class AuthorFollowBareSlot: UIView {
    /// The Follow itself.
    public let button: AuthorFollowBareButton
    private lazy var width = widthAnchor.constraint(equalToConstant: wordWidth)

    public init(wording: AuthorFollowOffer.Wording = .follow) {
        button = AuthorFollowBareButton(wording: wording)
        super.init(frame: .zero)
        isHidden = true
        button.translatesAutoresizingMaskIntoConstraints = false
        addSubview(button)
        NSLayoutConstraint.activate([
            button.leadingAnchor.constraint(equalTo: leadingAnchor),
            button.topAnchor.constraint(equalTo: topAnchor),
            button.bottomAnchor.constraint(equalTo: bottomAnchor),
            button.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            width,
        ])
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        // The word's width follows the text size.
        registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (slot: Self, _: UITraitCollection) in
            slot.width.constant = slot.reservedWidth
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The width the line keeps for the button: its word's, or the glyph's
    /// when folded (#3044).
    var reservedWidth: CGFloat { button.isFolded ? glyphWidth : wordWidth }

    /// The word at the current text size, as the button draws it.
    private var wordWidth: CGFloat {
        let word = AuthorFollowOffer.follow.buttonTitle(button.wording) ?? "Follow"
        let sizer = UIButton(configuration: AuthorFollowBareButton.configuration(for: .word(word)))
        return max(ceil(sizer.intrinsicContentSize.width), glyphWidth)
    }

    /// The glyph's button: as wide as the line makes it tall.
    private var glyphWidth: CGFloat { max(button.bounds.height, AuthorFollowBareButton.glyphSide) }

    /// Folds Follow into its glyph (#3044), the slot narrowing to it.
    public func setFolded(_ folded: Bool) {
        button.setFolded(folded)
        width.constant = reservedWidth
    }

    /// The button's 44 pt touch reaches past the slot's 34 pt height.
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        button.point(inside: convert(point, to: button), with: event)
    }
}
