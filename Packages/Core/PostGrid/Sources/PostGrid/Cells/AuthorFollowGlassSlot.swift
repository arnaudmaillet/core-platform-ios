import DesignSystem
import UIKit

/// THE FOLLOW'S PLACE ON A LINE OVER MEDIA (#3035): the glass button in a
/// slot as wide as its word, whatever it shows.
///
/// ```
///   (◉) Noah Brandt  [( Follow )]     the word fills the slot
///   (◉) Ava Moreau   [(👤🕒)     ]     the round glass at its leading edge
/// ```
///
/// ⚠️ THE LINE NEVER MOVES FOR THE BUTTON (the owner, on device, 2026-12-19:
/// after Cancel Request the word came back ~8 pt left of its place, over the
/// name's last letter, and slid home a second later). The round glass is
/// 34 pt and the word ~70: each change of face asked the line for room or
/// gave it back, so the name truncated or grew while the glass morphed, and
/// the button rode it. In a slot of the word's width the line keeps one
/// layout through every state: UIKit morphs the glass inside the slot, and
/// nothing beside it moves. Folded (#3044) the slot is the glyph's: a
/// layout decision of the host's (`setFolded`), not a state change.
public final class AuthorFollowGlassSlot: UIView {
    /// The Follow itself.
    public let button: AuthorFollowGlassButton
    private lazy var width = widthAnchor.constraint(equalToConstant: wordWidth)

    public init(wording: AuthorFollowOffer.Wording = .follow) {
        button = AuthorFollowGlassButton(wording: wording)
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

    /// The width the line keeps for the button: its word's, or the round
    /// glyph's when folded (#3044).
    var reservedWidth: CGFloat { button.isFolded ? roundWidth : wordWidth }

    /// The word at the current text size, as the button draws it.
    private var wordWidth: CGFloat {
        let word = AuthorFollowOffer.follow.buttonTitle(button.wording) ?? "Follow"
        let sizer = UIButton(configuration: AuthorFollowGlassButton.configuration(for: .word(word), glass: false))
        return max(ceil(sizer.intrinsicContentSize.width), roundWidth)
    }

    /// A round glyph's glass: as wide as the line makes it tall.
    private var roundWidth: CGFloat { max(button.bounds.height, AuthorFollowGlassButton.roundSide) }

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
