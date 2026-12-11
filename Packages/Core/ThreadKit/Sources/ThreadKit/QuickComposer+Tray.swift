import DesignSystem
import EmoteKit
import UIKit

// MARK: - The tray (#2783)

/// The quick composer's ground (#2783, the owner 2026-12-07): ONE dark
/// blurred surface from ~12 pt above "View comments" down to the screen's
/// bottom edge, BEHIND the keys — their rounded corners then sit on it, the
/// clip no longer shows between them, and the page's footer stops showing
/// through the keys. A system dark material, not glass: glass on the
/// keyboard's own material was a second layer that matched neither. Ultra
/// thin, so the post shows through, blurred (the owner, 2026-12-08).
///
/// ```
///   ╭──────────────────╮  ← top corners like the keys', a faint hairline
///   │ (View comments 12) 👏 👑 👍 😆 →│  ← one bubble to the sheet,
///   │                                    then the post's emotes
///   │ [Add a comment… ]☺│  ← plain field, plain glyph
///   │▓▓▓▓ keyboard ▓▓▓▓│  ← dark keys ON the tray
///   ╰──────────────────╯  ← to the screen's bottom
/// ```
///
/// - It rides with the keys: its top hangs from the row, which stands on the
///   bar, which stands on the keyboard's guide; as the keys
///   go, it goes down with them, off the screen (`QuickComposer`).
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
        // Ultra thin (the owner, 2026-12-08): the post shows through,
        // blurred, under a dark tint that keeps the words legible.
        effect = reduced ? nil : UIBlurEffect(style: .systemUltraThinMaterialDark)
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

/// The row over the field (#2783): "View comments 12" first, one bubble,
/// then the post's emotes (the owner, 2026-12-08) — the page's
/// order (most counted first), no counts, each once; free scroll, off the
/// trailing edge to say there is more. A tap WRITES the emote at the cursor
/// (`insertionText`: the emoji, or a house emote's `:name:`), with a light
/// tick — it never reacts to the post, and the keys stay up. Each target is
/// at least 44 pt tall.
///
/// ⚠️ A DRAG ON AN EMOTE SCROLLS (the owner, 2026-12-08: it would not): a
/// scroll view keeps a touch that began on a control unless told it may
/// take it back (`touchesShouldCancel`), so every drag began on a button and
/// stayed a press. The footer's strip says yes; so does this.
final class QuickComposerEmoteRow: UIScrollView {
    static let height: CGFloat = 44
    static let glyphSide: CGFloat = 28
    static let pitch: CGFloat = 44
    /// The room between the leading bubble and the first emote's slot.
    static let leadingGap: CGFloat = Spacing.sm
    /// The leading bubble's height: a step under the field's 44 pt, centred
    /// in the row (the owner, 2026-12-08: as tall as its words it was a thin
    /// strip; as tall as the field it pressed on it).
    static let bubbleHeight: CGFloat = 36
    /// Room added either side of the bubble's words (the owner, 2026-12-08:
    /// they nearly touched its ends).
    static let bubbleExtraPadding: CGFloat = Spacing.xs

    /// "View comments 12" (`QuickComposer`), first in the row.
    private(set) var leadingItem: UIView?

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
        canCancelContentTouches = true
        accessibilityIdentifier = "quick-composer.emotes"
    }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// The row's first item: "View comments 12"; nil for none.
    func setLeadingItem(_ view: UIView?) {
        if leadingItem !== view { leadingItem?.removeFromSuperview() }
        leadingItem = view
        setNeedsLayout()
        guard let view else { return }
        view.translatesAutoresizingMaskIntoConstraints = true
        addSubview(view)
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

    /// Where the first emote's slot starts: after the leading bubble.
    private(set) var emotesStart: CGFloat = 0

    override func layoutSubviews() {
        super.layoutSubviews()
        let side = Self.glyphSide
        var start: CGFloat = 0
        if let lead = leadingItem, lead.superview === self {
            let size = lead.intrinsicContentSize.width > 0
                ? lead.intrinsicContentSize
                : lead.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
            let height = min(Self.bubbleHeight, bounds.height)
            lead.frame = CGRect(
                x: 0, y: ((bounds.height - height) / 2).rounded(),
                width: ceil(size.width) + 2 * Self.bubbleExtraPadding, height: height
            )
            start = lead.frame.maxX + Self.leadingGap
        }
        emotesStart = start
        for (index, button) in buttons.enumerated() {
            button.frame = CGRect(x: start + CGFloat(index) * Self.pitch, y: 0, width: Self.pitch, height: bounds.height)
            tiles[index].frame = CGRect(
                x: (Self.pitch - side) / 2, y: ((bounds.height - side) / 2).rounded(), width: side, height: side
            )
        }
        contentSize = CGSize(width: start + CGFloat(buttons.count) * Self.pitch, height: bounds.height)
    }

    #if DEBUG
    /// Taps the `index`th emote. Tests.
    func debugTap(_ index: Int) { buttons[index].sendActions(for: .primaryActionTriggered) }
    /// The `index`th target's frame. Tests.
    func debugTargetFrame(_ index: Int) -> CGRect { buttons[index].frame }
    #endif
}
