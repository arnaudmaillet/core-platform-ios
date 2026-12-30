import DesignSystem
import UIKit

/// The reaction rail (#3077, epic #3075): Telegram's capsule of emotes, with
/// our one difference, a count under each emote. Its numbers are
/// `ReactionRailLayout`; where it stands, `RailPlacement` (#3215: over the
/// pressed ♥'s row).
///
/// - **Over the page as it is** (#3215): what is round it is neither blurred
///   nor dimmed; it has no ground of its own, it stands in the overlay's bubble
///   (`ReactionPopover`, iOS's glass).
/// - **The emotes** are the emote panel's own tiles (`EmoteTileView`,
///   playing as in the keyboard), so the rail grows into the panel (#3078)
///   with the same art in place.
/// - **One row that scrolls sideways** (#3086): every emote handed, in a
///   horizontal scroll view (`row`) under the whole capsule; the arrow stands
///   over its end (`ReactionArrowView`, the overlay's), and the emotes pass
///   behind it (#3088). A sideways drag on an emote scrolls the row; a
///   vertical one is the overlay's.
/// - **A tap is the slot's `.touchUpInside`** (#3088): ⚠️ A PLAIN `UIControl`
///   NEVER SENDS `.primaryActionTriggered` — only `UIButton` and the system
///   controls do — so a slot listening for it answered no finger on the
///   device, while the tests, sending the event themselves, passed.
/// - **❤️ is the page's like** (`ReactionRailItem.isLike`, the owner,
///   2026-12-21): its slot shows the post's like count and the viewer's like
///   (`setLike`), and its tap is the host's like, whose own feedback plays.
@MainActor
public final class ReactionRailView: UIView {
    /// The ground of the words over an emote (`ReactionHoldHint`): one step above
    /// a dark sheet's own, which is this very grey (#3215).
    public static let platterFill = ScreenGroundRule.current.sheetSurface(UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 1) : .white
    })
    static let shadowOpacity: Float = 0.14
    static let shadowRadius: CGFloat = 10
    static let shadowOffset = CGSize(width: 0, height: 3)

    /// A tap on emote `index` (`items[index]`, already counted).
    public var onSelect: ((Int) -> Void)?
    /// What VoiceOver may do with an emote besides its tap (#3216).
    var repeatActions: ((Emote) -> [UIAccessibilityCustomAction])?
    public private(set) var items: [ReactionRailItem] = []
    public private(set) var layout = ReactionRailLayout(
        emoteCount: 0, showsExpand: false, countLineHeight: nil, availableWidth: 0
    )

    private let engine: EmoteEngine
    /// The emotes, clipped by the capsule.
    let content = UIView()
    /// The row of emotes, scrolling sideways under the capsule (#3086).
    let row = ReactionRailRow()
    private(set) var slots: [ReactionRailSlot] = []

    /// The count's caption: 11 pt semibold, the author line's, scaled with
    /// the app's text size up to 14 pt (a capsule's fixed chrome).
    static func countFont() -> UIFont {
        UIFont.scaledMonospacedDigitSystemFont(
            ofSize: 11, weight: .semibold, relativeTo: .caption2, maximumPointSize: 14
        )
    }

    /// The words over an emote, once (`ReactionHoldHint`), capped alike.
    static func hintFont() -> UIFont {
        UIFont.scaledSystemFont(ofSize: 13, weight: .semibold, relativeTo: .footnote, maximumPointSize: 17)
    }

    public init(engine: EmoteEngine) {
        self.engine = engine
        super.init(frame: .zero)
        accessibilityIdentifier = "reaction-rail"
        content.clipsToBounds = true
        content.layer.cornerCurve = .circular
        addSubview(content)
        content.addSubview(row)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Content

    /// The rail's emotes, all of them, in one row that scrolls sideways
    /// (#3086), a column kept for the arrow when `showsExpand`, the capsule
    /// `availableWidth` wide; the row back at its start. `keepsCountLine`: the
    /// line under the emotes even with no count yet, for a rail that stays open
    /// while its counts move (#3216).
    public func configure(
        items: [ReactionRailItem], showsExpand: Bool, availableWidth: CGFloat, keepsCountLine: Bool = false
    ) {
        self.items = items
        let font = Self.countFont()
        let hasCounts = keepsCountLine || self.items.contains { ($0.count ?? 0) > 0 }
        layout = ReactionRailLayout(
            emoteCount: self.items.count, showsExpand: showsExpand,
            countLineHeight: hasCounts ? ceil(font.lineHeight) : nil, availableWidth: availableWidth
        )
        reclaimFromPanel()
        slots.forEach { $0.removeFromSuperview() }
        slots = self.items.enumerated().map { index, item in
            let slot = ReactionRailSlot()
            slot.configure(item, engine: engine, font: font)
            slot.accessibilityIdentifier = "reaction-rail.emote.\(index)"
            // ⚠️ `.touchUpInside`: a plain control never sends
            // `.primaryActionTriggered` (see the type's doc).
            slot.addAction(UIAction { [weak self] _ in self?.select(index) }, for: ReactionRailSlot.tapEvent)
            slot.repeatActions = { [weak self] in self?.repeatActions?(item.emote) ?? [] }
            row.addSubview(slot)
            return slot
        }
        row.contentOffset = .zero
        row.alwaysBounceHorizontal = layout.scrolls
        accessibilityElements = slots
        setNeedsLayout()
    }

    /// The card has taken the rail's place (#3078): it draws the row now.
    func yieldToPanel() { setDrawsRow(false) }

    /// The rail whole again: for its next opening, or the library closed back
    /// into it (#3088).
    func reclaimFromPanel() { setDrawsRow(true) }

    private func setDrawsRow(_ draws: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.isHidden = !draws
        CATransaction.commit()
        accessibilityElementsHidden = !draws
    }

    /// The pixel side the rail's tiles draw their art at, for a host that
    /// warms it ahead of an opening (`EmotePrefetch`): the panel's own.
    public static var artPixelSide: Int { EmoteTileView.pixelSide }

    /// The rail's size, its counts' line at the text size now.
    public var railSize: CGSize { layout.size }

    /// How far the row is scrolled (#3086): the panel's first row takes it
    /// over as the rail grows into it (#3078).
    public var rowOffset: CGFloat { row.contentOffset.x }

    /// The row's window — the columns before the arrow.
    public var rowViewport: CGRect { layout.emoteViewport }

    /// The row scrolled to `offset`, within its range: the panel's first row
    /// handing it back (#3088).
    func setRowOffset(_ offset: CGFloat) {
        layoutIfNeeded()
        let end = max(0, row.contentSize.width - row.bounds.width)
        row.contentOffset = CGPoint(x: min(max(0, offset), end), y: 0)
    }

    private func select(_ index: Int) {
        onSelect?(index)
    }

    /// The tap's reaction on emote `index`: its count one more, the reacted
    /// tint, the pop (1 → 1.35 → 0.92 → 1 over 0.32 s, none under Reduce
    /// Motion) and a tick — on ❤️, the pop alone: the page's like plays its
    /// own haptic. When a reaction is one per viewer (`toggles`, #3084), a
    /// tap on the viewer's own takes it back: one fewer, the tint fading,
    /// the tick and no pop. Nil for a slot that is not there.
    @discardableResult
    public func react(at index: Int, reducesMotion: Bool, toggles: Bool = false) -> ReactionRailItem? {
        guard items.indices.contains(index), slots.indices.contains(index) else { return nil }
        let item = toggles ? items[index].toggled() : items[index].reacted()
        items[index] = item
        slots[index].apply(item, animated: !reducesMotion)
        if !item.isLike { Haptics.play(.tick) }
        guard !reducesMotion, item.isMine else { return item }
        slots[index].tile.layer.add(Self.reactPop(), forKey: "react")
        return item
    }

    /// A tap's pop (`ComposerReactionRail`'s): 1 → 1.35 → 0.92 → 1 over
    /// 0.32 s — on the rail and in the panel (#3078).
    static func reactPop() -> CAKeyframeAnimation {
        let pop = CAKeyframeAnimation(keyPath: "transform.scale")
        pop.values = [1, 1.35, 0.92, 1]
        pop.keyTimes = [0, 0.35, 0.7, 1]
        pop.duration = 0.32
        return pop
    }

    /// The viewer's reactions as they stand (#3216): each emote's tint, badge
    /// and count.
    func show(_ reactions: ViewerReactions, animated: Bool) {
        for (index, item) in items.enumerated() where slots.indices.contains(index) {
            let next = item.given(reactions.times(item.emote.id))
            guard next != item else { continue }
            items[index] = next
            slots[index].apply(next, animated: animated)
        }
    }

    /// The slot of ❤️, the page's like, if the rail shows it.
    public var likeIndex: Int? { items.firstIndex(where: \.isLike) }

    /// ❤️ as the page's like stands now (#3077): the post's like count and
    /// whether the viewer likes it, the tint faded in or out.
    public func setLike(count: Int?, times: Int) {
        guard let index = likeIndex, slots.indices.contains(index) else { return }
        let item = items[index].liked(count: count, times: times)
        guard item != items[index] else { return }
        items[index] = item
        slots[index].apply(item, animated: window != nil)
    }

    // MARK: - Layout

    override public func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutSlots()
        CATransaction.commit()
    }

    /// The row under the whole capsule, the slots on it.
    private func layoutSlots() {
        content.frame = bounds
        content.layer.cornerRadius = min(bounds.width, bounds.height) / 2
        row.frame = bounds
        row.contentSize = CGSize(width: layout.rowContentWidth, height: bounds.height)
        for (index, slot) in slots.enumerated() {
            let minX = layout.slotCentreX(index) - layout.pitch / 2
            slot.frame = CGRect(x: minX, y: 0, width: layout.pitch, height: layout.size.height)
            slot.place(layout, slot: index, dx: -minX)
        }
    }

    /// Touches: the capsule's, a little past its edge; the rest is the
    /// overlay's (a tap there closes).
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        !content.isHidden && bounds.insetBy(dx: -4, dy: -4).contains(point)
    }

    // MARK: - Debug

    #if DEBUG
    /// Scrolls the row to `offset`, as a finger would. Tests, the demo.
    public func debugScrollRow(to offset: CGFloat, animated: Bool = false) {
        let end = max(0, row.contentSize.width - row.bounds.width)
        row.setContentOffset(CGPoint(x: min(max(0, offset), end), y: 0), animated: animated)
    }
    /// Taps emote `index` as a finger lifted on it would: the event UIKit
    /// sends a plain control. Tests, the demo.
    public func debugTap(_ index: Int) {
        guard slots.indices.contains(index) else { return }
        slots[index].sendActions(for: .touchUpInside)
    }
    /// Slot `index`'s frame (in the rail's space, as the row is scrolled)
    /// and its count's text. Tests.
    public func debugSlotFrame(_ index: Int) -> CGRect { slots[index].convert(slots[index].bounds, to: self) }
    public func debugCountText(_ index: Int) -> String? { slots[index].countLabel.text }
    /// Slot `index`, as VoiceOver reads it. Tests.
    public func debugSlot(_ index: Int) -> UIView { slots[index] }
    public func debugEmoteFrame(_ index: Int) -> CGRect { slots[index].convert(slots[index].tile.frame, to: self) }
    /// Whether the rail still draws its row (not yet yielded to the card). Tests.
    public var debugDrawsRow: Bool { !content.isHidden }
    /// The view a finger at `point` (the rail's space) lands on. Tests.
    public func debugHit(at point: CGPoint) -> UIView? { hitTest(point, with: nil) }
    #endif
}

/// The rail's row (#3086): one line of emotes scrolling sideways, Telegram's
/// bar's. A sideways drag that starts on an emote scrolls it (the emote's
/// touch is cancelled, as a list's); a vertical one is never the row's but
/// the overlay's (#3088); a tap shows at once.
@MainActor
final class ReactionRailRow: UIScrollView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        showsVerticalScrollIndicator = false
        alwaysBounceVertical = false
        delaysContentTouches = false
        scrollsToTop = false
        contentInsetAdjustmentBehavior = .never
        accessibilityIdentifier = "reaction-rail.row"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// The row's own pan begins only sideways: a vertical drag on it goes
    /// to the overlay's.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        if gestureRecognizer === panGestureRecognizer {
            let velocity = panGestureRecognizer.velocity(in: self)
            guard abs(velocity.x) >= abs(velocity.y) else { return false }
        }
        return super.gestureRecognizerShouldBegin(gestureRecognizer)
    }
}
