import DesignSystem
import EmoteKit
import UIKit

/// The one line over the keyboard, at the page's foot when it is down: where
/// the post stands on the map, then @ and the emotes.
///
/// ```
///   (📍 Around Bercy…)              @  ☺
/// ```
final class TextPostKeyboardLine: UIView {
    private static let button: CGFloat = 44
    /// A bar's glyph at the default text size, and at every other one: larger,
    /// the two touch. The comments' field holds its own the same way.
    private static let glyph = UIImage.SymbolConfiguration(pointSize: 17, weight: .regular, scale: .large)

    /// `place`: nil when the app places no post.
    init(place: UIView?, keyboard: EmoteKeyboard) {
        super.init(frame: .zero)
        let mention = UIButton(type: .system)
        mention.setImage(AppSymbol.atSign.image(role: .control), for: .normal)
        mention.setPreferredSymbolConfiguration(Self.glyph, forImageIn: .normal)
        mention.accessibilityLabel = "Mention someone"
        mention.accessibilityIdentifier = "textpost.mention"
        mention.addAction(UIAction { [weak keyboard] _ in keyboard?.startMention() }, for: .primaryActionTriggered)

        let emotes = keyboard.toggleButton
        emotes.setPreferredSymbolConfiguration(Self.glyph, forImageIn: .normal)
        for button in [mention, emotes] {
            button.tintColor = .secondaryLabel
            button.showsLargeContentViewer = true
            button.scalesLargeContentImage = true
            button.widthAnchor.constraint(equalToConstant: Self.button).isActive = true
            button.heightAnchor.constraint(equalToConstant: Self.button).isActive = true
        }
        addInteraction(UILargeContentViewerInteraction())
        let room = UIView()
        room.setContentHuggingPriority(.fittingSizeLevel, for: .horizontal)
        room.setContentCompressionResistancePriority(.fittingSizeLevel, for: .horizontal)
        // The place gives way first, cut with "…".
        place?.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        let line = UIStackView(arrangedSubviews: [place, room, mention, emotes].compactMap { $0 })
        line.alignment = .center
        line.pin(to: self, insets: NSDirectionalEdgeInsets(
            top: Spacing.xs, leading: Spacing.lg, bottom: Spacing.xs, trailing: Spacing.sm
        ))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}
