import DesignSystem
import EmoteKit
import UIKit

// MARK: - The tray (#2783)

/// The quick composer's ground (#2783, the owner 2026-12-07): ONE dark
/// blurred surface from ~12 pt above "View comments" down to the screen's
/// bottom edge, BEHIND the keys — their rounded corners then sit on it, the
/// clip no longer shows between them, and the page's footer stops showing
/// through the keys. A system dark material, not glass: glass on the
/// keyboard's own material was a second layer that matched neither.
///
/// ```
///   ╭──────────────────╮  ← top corners like the keys', a faint hairline
///   │ View comments 12 │
///   │ 👏 👑 👍 😆 🤣 🔥 →│  ← the post's emotes: a tap writes one
///   │ [Add a comment… ]☺│  ← plain field, plain glyph
///   │▓▓▓▓ keyboard ▓▓▓▓│  ← dark keys ON the tray
///   ╰──────────────────╯  ← to the screen's bottom
/// ```
///
/// - It rides with the keys: its top hangs from "View comments", which
///   stands on the bar, which stands on the keyboard's guide.
/// - Reduce Transparency: opaque, near black.
final class QuickComposerTray: UIVisualEffectView {
    /// How far above "View comments" it starts.
    static let topInset: CGFloat = 12
    /// Its top corners: the keys' on iOS 26, to the eye, so the two read as
    /// one piece (the owner judges it on the device).
    static let cornerRadius: CGFloat = 26
    /// The opaque ground under Reduce Transparency.
    static let opaqueGround = UIColor(white: 0.07, alpha: 1)

    private let hairline = UIView()

    init() {
        super.init(effect: nil)
        clipsToBounds = true
        layer.cornerCurve = .continuous
        layer.cornerRadius = Self.cornerRadius
        layer.maskedCorners = [.layerMinXMinYCorner, .layerMaxXMinYCorner]
        hairline.backgroundColor = UIColor(white: 1, alpha: 0.12)
        hairline.isUserInteractionEnabled = false
        contentView.addSubview(hairline)
        applyTransparency()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The dark material, or the opaque ground under Reduce Transparency.
    func applyTransparency(reduced: Bool = UIAccessibility.isReduceTransparencyEnabled) {
        effect = reduced ? nil : UIBlurEffect(style: .systemThickMaterialDark)
        backgroundColor = reduced ? Self.opaqueGround : nil
    }

    /// A touch on the tray is inside the composer: it is kept here, never
    /// passed on to the host, whose touches close (`QuickComposerHost`).
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}

    override func layoutSubviews() {
        super.layoutSubviews()
        let scale = window?.screen.scale ?? 3
        hairline.frame = CGRect(x: 0, y: 0, width: bounds.width, height: 1 / scale)
    }
}

// MARK: - The emote row (#2783)

/// The post's emotes over the field (#2783): the page's order (most counted
/// first), no counts, each once; free scroll, off the trailing edge to say
/// there is more. A tap WRITES the emote at the cursor (`insertionText`: the
/// emoji, or a house emote's `:name:`), with a light tick — it never reacts
/// to the post, and the keys stay up. Each target is at least 44 pt tall.
final class QuickComposerEmoteRow: UIScrollView {
    static let height: CGFloat = 44
    static let glyphSide: CGFloat = 28
    static let pitch: CGFloat = 44

    var onEmote: ((Emote) -> Void)?
    private(set) var emotes: [Emote] = []
    private var buttons: [UIButton] = []
    private var tiles: [EmoteTileView] = []
    var engine: EmoteEngine = .shared

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceHorizontal = true
        alwaysBounceVertical = false
        contentInsetAdjustmentBehavior = .never
        scrollsToTop = false
        delaysContentTouches = false
        accessibilityIdentifier = "quick-composer.emotes"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The emotes it offers; an unchanged list keeps it where it is.
    func setEmotes(_ emotes: [Emote]) {
        guard emotes != self.emotes else { return }
        self.emotes = emotes
        buttons.forEach { $0.removeFromSuperview() }
        tiles = emotes.map { _ in EmoteTileView() }
        buttons = zip(emotes, tiles).map { emote, tile in
            let button = UIButton(type: .custom)
            button.accessibilityLabel = emote.name
            button.accessibilityHint = "Adds it to your comment"
            tile.isUserInteractionEnabled = false
            button.addSubview(tile)
            button.addAction(UIAction { [weak self] _ in
                Haptics.play(.tick)
                self?.onEmote?(emote)
            }, for: .primaryActionTriggered)
            addSubview(button)
            return button
        }
        for (emote, tile) in zip(emotes, tiles) {
            tile.configure(emote, engine: engine, prefersAnimation: false)
        }
        contentOffset = CGPoint(x: -contentInset.left, y: 0)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.glyphSide
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: CGFloat(index) * Self.pitch, y: 0, width: Self.pitch, height: bounds.height)
            tiles[index].frame = CGRect(
                x: (Self.pitch - side) / 2, y: ((bounds.height - side) / 2).rounded(), width: side, height: side
            )
        }
        contentSize = CGSize(width: CGFloat(buttons.count) * Self.pitch, height: bounds.height)
    }

    #if DEBUG
    /// Taps the `index`th emote. Tests.
    func debugTap(_ index: Int) { buttons[index].sendActions(for: .primaryActionTriggered) }
    /// The `index`th target's frame. Tests.
    func debugTargetFrame(_ index: Int) -> CGRect { buttons[index].frame }
    #endif
}
