import UIKit

/// A TRUE CIRCLE, OR A TRUE CAPSULE (#2913, the owner on the device,
/// 2026-12-13: the trailing bubbles "ne semblent pas parfaitement rondes …
/// comme l'avatar à gauche"). A glass element's shape is drawn by the glass
/// itself from its corner configuration — its layer says nothing (radius 0,
/// a continuous curve: measured in the simulator) — and a continuous corner
/// at half the side is a squircle, not a circle. So every glass element of
/// the composer's row is also CLIPPED to its true shape: its layer's radius
/// half its short side, a circular curve. A square is a circle, a wider
/// frame a capsule whose ends are half circles.
enum GlassRound {
    /// Clips `view` to its circle or capsule, for its bounds as they stand —
    /// call it on every layout pass (inside an animation block it follows).
    @MainActor static func round(_ view: UIView) {
        let radius = radius(for: view.bounds.size)
        if view.layer.cornerRadius != radius { view.layer.cornerRadius = radius }
        if view.layer.cornerCurve != .circular { view.layer.cornerCurve = .circular }
        if !view.clipsToBounds { view.clipsToBounds = true }
    }

    /// Half the short side: a circle for a square, half circles for a
    /// capsule's ends. Pure, for tests.
    static func radius(for size: CGSize) -> CGFloat {
        max(0, min(size.width, size.height) / 2)
    }

    /// Whether `view` is clipped to its true shape now. Tests.
    @MainActor static func isRound(_ view: UIView) -> Bool {
        view.clipsToBounds && view.layer.cornerCurve == .circular
            && abs(view.layer.cornerRadius - radius(for: view.bounds.size)) < 0.01
    }
}

/// THE ROW'S GLASS CAPSULE (#2913, the owner on the device, 2026-12-13): a
/// glass effect view whose corners are a capsule — a circle on a square
/// frame — with its control INSIDE it, so the glass hears the touch and its
/// press swells it natively. The folded ⚡ bubble is one (the owner: "c'est
/// bon"); the own bubble and "View comments" are built the same, never as a
/// glass button configuration with an effect of its own (its background took
/// no capsule style, 5.95 pt) nor clipped (a clip shaved the glass, drawn a
/// little past its bounds, and cut its press — "un container dans un
/// container"). No ancestor in the row clips it.
class CapsuleGlassView: UIVisualEffectView {
    init() {
        super.init(effect: nil)
        cornerConfiguration = .capsule()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// ⚠️ ITS CONTROL'S TOUCHES, NEVER ITS OWN: with the control gone the glass
    /// draws nothing and is still there. Over a locked take's send — the own
    /// bubble stepped aside, the field in its place — it took every tap (a real
    /// finger in the simulator, 2026-12-25, #3170).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === contentView ? nil : hit
    }

    /// The interactive glass: a control's press response.
    static func glass() -> UIGlassEffect {
        let glass = UIGlassEffect()
        glass.isInteractive = true
        return glass
    }
}

extension CommentsInputBar {
    /// The own bubble inside its glass (`CapsuleGlassView`), the glass on the
    /// button's frame — it follows the hold's growth.
    func installOwnBubbleGlass() {
        ownBubbleGlass.translatesAutoresizingMaskIntoConstraints = false
        rowActionButton.translatesAutoresizingMaskIntoConstraints = false
        addSubview(ownBubbleGlass)
        ownBubbleGlass.contentView.addSubview(rowActionButton)
        NSLayoutConstraint.activate([
            ownBubbleGlass.leadingAnchor.constraint(equalTo: rowActionButton.leadingAnchor),
            ownBubbleGlass.trailingAnchor.constraint(equalTo: rowActionButton.trailingAnchor),
            ownBubbleGlass.topAnchor.constraint(equalTo: rowActionButton.topAnchor),
            ownBubbleGlass.bottomAnchor.constraint(equalTo: rowActionButton.bottomAnchor),
        ])
    }

    /// Whether the own bubble wears its own glass: no attachments' capsule
    /// drawing it, no hold (the button's prominent glass), not stepped aside
    /// or gone with the row.
    var ownBubbleWearsOwnGlass: Bool {
        attachmentColumn == nil && !voiceHolding && !rowActionStepsAside && !rowActionButton.isHidden
            && docking.shown.contains(.ownBubble)
    }

    /// The own bubble's glass in or out, as the state asks — once in a window,
    /// as every glass (headless CI stalls on one made off screen).
    func applyOwnBubbleGlass() {
        // The button sits in the glass's content: laid out in the bar's pass,
        // so a first layout inside an animation never grows it from the corner.
        ownBubbleGlass.contentView.layoutIfNeeded()
        guard window != nil, ownBubbleWearsOwnGlass else {
            if ownBubbleGlass.effect != nil { ownBubbleGlass.effect = nil }
            return
        }
        guard ownBubbleGlass.effect == nil else { return }
        ownBubbleGlass.effect = CapsuleGlassView.glass()
    }

    #if DEBUG
    /// The own bubble's frame in the bar's space: it sits inside its glass.
    /// Tests.
    var debugOwnBubbleFrame: CGRect { rowActionButton.convert(rowActionButton.bounds, to: self) }
    #endif
}
