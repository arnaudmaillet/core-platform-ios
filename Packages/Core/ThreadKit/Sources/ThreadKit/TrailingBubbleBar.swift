import DesignSystem
import UIKit

/// THE ROW'S LAST BUBBLE AT REST: A BAR OF ONE ITEM (#3160, the owner on the
/// device, 2026-12-26: « l'animation/morphing native uikit de changement de
/// contenu du liquid glass »).
///
/// ⚠️ A UITOOLBAR, NOT A GLASS VIEW. Only a bar's items change content as Liquid
/// Glass does: the item made again under its identifier and set animated (R3 of
/// `dev/BAR_CONTRACT.md`), its glyph blurs into the next in the same glass, which
/// takes the new colour at the same size (without an identifier, it swells).
/// Filmed side by side on iOS 27.2, 2026-12-26: a `UIGlassEffect` view changes
/// its tint and leaves its content to a cross-fade or a symbol Replace; a glass
/// button's configuration changed in an animation cross-fades. Changed ten times
/// a second, the bar goes from what shows to the last face asked for.
final class TrailingBubbleBar: UIToolbar {
    /// What the bubble shows and says.
    struct Worn: Equatable {
        let face: CommentsInputBar.TrailingFace
        let label: String
        /// Nothing to send, or a send on its way: the bubble hears no tap.
        var isEnabled: Bool { face == .microphone || face == .send }
    }

    var onTap: (() -> Void)?
    /// Nil: no bubble (a hold's disc is in its place, or the row is gone).
    private(set) var worn: Worn?

    /// A bar's item is 48 pt, whatever its bar's height (measured on iOS 27.2);
    /// the row's are smaller (`ComposerPlace`): the bar is drawn at their size.
    static let itemSide: CGFloat = 48
    static let fit = CommentsInputBar.Metrics.controlSize / itemSide
    /// How wide UIKit swells the item's glass under a finger, as the row draws
    /// it (filmed on iOS 27.2): a hold's disc grows from it.
    static let pressedSide: CGFloat = 61
    /// The row's glyphs' size once drawn at `fit`.
    private static let glyphConfiguration = UIImage.SymbolConfiguration(
        pointSize: CommentsInputBar.rowGlyphPointSize / fit, weight: .medium, scale: .large
    )
    static let microphone = AppSymbol.mic.image(role: .control, glyphConfiguration)
    static let arrow = AppSymbol.sendArrow.image(role: .primary, glyphConfiguration)?
        .withTintColor(.white, renderingMode: .alwaysOriginal)

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.itemSide, height: Self.itemSide))
        showNoBackground()
        place(.identity)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Moved by the row, at the row's size.
    func place(_ transform: CGAffineTransform) {
        self.transform = CGAffineTransform(scaleX: Self.fit, y: Self.fit).concatenating(transform)
    }

    func wear(_ worn: Worn?, animated: Bool) {
        guard worn != self.worn else { return }
        let sameFace = worn?.face == self.worn?.face
        self.worn = worn
        // The words only: said by the item in place.
        if sameFace, let worn, let item = items?.first { return item.accessibilityLabel = worn.label }
        setItems(animated: animated)
    }

    /// Once in a window, as every glass: one made off screen stalls headless CI.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        if window != nil { setItems(animated: false) }
    }

    private func setItems(animated: Bool) {
        guard window != nil else { return }
        let items = worn.map { [item($0)] } ?? []
        guard animated, UIView.areAnimationsEnabled else {
            // Laid out at once: left to the pass of a push or of the keyboard, the
            // glyph grew from nothing in its animation.
            return UIView.performWithoutAnimation {
                setItems(items, animated: false)
                layoutIfNeeded()
            }
        }
        setItems(items, animated: true)
    }

    private func item(_ worn: Worn) -> UIBarButtonItem {
        let microphone = worn.face == .microphone
        let item = UIBarButtonItem(
            primaryAction: UIAction(image: microphone ? Self.microphone : Self.arrow) { [weak self] _ in self?.onTap?() }
        )
        if worn.face == .sending { item.customView = Self.spinner() }
        item.identifier = "composer.trailing"
        item.style = microphone ? .plain : .prominent
        item.tintColor = Self.tint(worn.face)
        item.isEnabled = worn.isEnabled
        item.accessibilityLabel = worn.label
        item.largeContentSizeImage = item.image
        return item
    }

    static func tint(_ face: CommentsInputBar.TrailingFace) -> UIColor {
        face == .microphone ? CommentsInputBar.bubbleTint : CommentsInputBar.sendTint
    }

    /// A busy control's own spinner, never touched.
    private static func spinner() -> UIView {
        let button = UIButton(configuration: .plain())
        button.configuration?.contentInsets = .zero
        button.configuration?.showsActivityIndicator = true
        button.configuration?.baseForegroundColor = .white
        button.maximumContentSizeCategory = .large
        button.isUserInteractionEnabled = false
        return button
    }

    /// ⚠️ ITS ITEM'S TOUCHES, NEVER ITS OWN: empty, a bar still takes the taps on
    /// what lies under it (`CapsuleGlassView`).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard worn != nil else { return nil }
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }
}

#if DEBUG
extension CommentsInputBar {
    var debugTrailingItem: UIBarButtonItem? { bubbleBar.items?.first }
    var debugTrailingLabel: String? { trailingWorn?.label }
    var debugTrailingIsEnabled: Bool { trailingWorn?.isEnabled == true }
    func debugTapTrailing() { if debugTrailingIsEnabled { trailingBubbleTapped() } }
}
#endif
