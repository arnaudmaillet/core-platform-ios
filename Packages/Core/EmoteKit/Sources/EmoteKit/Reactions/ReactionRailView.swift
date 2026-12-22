import DesignSystem
import UIKit

/// The reaction rail (#3077, epic #3075): Telegram's frosted capsule of
/// emotes under a "thought bubble" tail, with our one difference, a count
/// under each emote. Its numbers and its timeline are `ReactionRailLayout`
/// and `ReactionRailUnfurl`; where it stands, `ReactionPreviewLayout`
/// (#3086: under the lifted preview, the screen's width).
///
/// - **Over a blurred page**: the overlay blurs and dims what is behind
///   (`ReactionRailOverlay`), so the platter is a plain fill — white at 60 %
///   in the light (measured: 223 over the dimmed 178), a dark grey in the
///   dark — and never a second blur: its fade on close is a plain fade.
/// - **One shape**: the capsule, the large tail circle merged into its
///   bottom edge and the small circle are one mask over one fill, so they
///   never show a seam; a soft shadow under each.
/// - **The emotes** are the emote panel's own tiles (`EmoteTileView`,
///   playing as in the keyboard), so #3078 can grow the rail into the panel
///   with the same art in place.
/// - **One row that scrolls sideways** (#3086): every emote handed, in a
///   horizontal scroll view (`row`) whose window is the columns before the
///   chevron; the chevron stays at the end. A drag on an emote scrolls the
///   row; a downward one is the overlay's pull.
/// - **The chevron** (⌄, `expandButton`) is the door to the full panel
///   (#3078): timed last; a pull stretches it into a pill (`stretch`).
/// - **The pull** (#3078): `setStretch(_:)` grows the capsule down, its top
///   kept, as Telegram's does (`ReactionRailLayout`'s stretched frames);
///   past the threshold the panel's card takes over (`yieldToPanel()`).
/// - **❤️ is the page's like** (`ReactionRailItem.isLike`, the owner,
///   2026-12-21): its slot shows the post's like count and the viewer's like
///   (`setLike`), and its tap is the host's like, whose own feedback plays.
@MainActor
public final class ReactionRailView: UIView {
    /// The platter's fill.
    public static let platterFill = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 0.92) : UIColor(white: 1, alpha: 0.6)
    }
    /// The chevron's disc and glyph (measured: 186 on the 245 platter).
    static let expandDisc = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.14) : UIColor(white: 0, alpha: 0.24)
    }
    static let expandInk = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 1, alpha: 0.85) : .white
    }
    static let shadowOpacity: Float = 0.14
    static let shadowRadius: CGFloat = 10
    static let shadowOffset = CGSize(width: 0, height: 3)

    /// A tap on emote `index` (`items[index]`, already counted).
    public var onSelect: ((Int) -> Void)?
    /// The chevron's tap: #3078's full panel.
    public var onExpand: (() -> Void)?
    public private(set) var items: [ReactionRailItem] = []
    public private(set) var layout = ReactionRailLayout(
        emoteCount: 0, showsExpand: false, countLineHeight: nil, availableWidth: 0
    )
    /// The large tail circle's centre, along the rail.
    public private(set) var tailX: CGFloat = 0
    /// How far a pull has stretched the capsule down (#3078), 0 at rest.
    public private(set) var stretch: CGFloat = 0
    public private(set) var extendsLeading = true

    private let engine: EmoteEngine
    let shadowCapsule = CALayer()
    let shadowWeb = CALayer()
    let shadowDot = CALayer()
    private let platter = UIView()
    private let platterMask = CALayer()
    let capsuleMask = CALayer()
    let webMask = CAShapeLayer()
    let dotMask = CAShapeLayer()
    /// The emotes and the chevron, clipped by the capsule alone.
    private let content = UIView()
    let contentMask = CALayer()
    /// The row of emotes, scrolling sideways under the capsule (#3086).
    let row = ReactionRailRow()
    private(set) var slots: [ReactionRailSlot] = []
    let expandButton = UIButton(type: .custom)
    private let expandDiscView = UIView()
    private let expandGlyph = UIImageView()

    /// The count's caption: 11 pt semibold, the author line's, scaled with
    /// the app's text size up to 14 pt (a capsule's fixed chrome).
    static func countFont() -> UIFont {
        UIFont.scaledMonospacedDigitSystemFont(
            ofSize: 11, weight: .semibold, relativeTo: .caption2, maximumPointSize: 14
        )
    }

    public init(engine: EmoteEngine) {
        self.engine = engine
        super.init(frame: .zero)
        accessibilityIdentifier = "reaction-rail"
        for shadow in [shadowCapsule, shadowWeb, shadowDot] {
            shadow.shadowColor = UIColor.black.cgColor
            shadow.shadowOpacity = Self.shadowOpacity
            shadow.shadowRadius = Self.shadowRadius
            shadow.shadowOffset = Self.shadowOffset
            layer.addSublayer(shadow)
        }
        platter.backgroundColor = Self.platterFill
        platter.isUserInteractionEnabled = false
        capsuleMask.backgroundColor = UIColor.black.cgColor
        webMask.fillColor = UIColor.black.cgColor
        dotMask.fillColor = UIColor.black.cgColor
        [capsuleMask, webMask, dotMask].forEach(platterMask.addSublayer)
        platter.layer.mask = platterMask
        addSubview(platter)
        contentMask.backgroundColor = UIColor.black.cgColor
        content.layer.mask = contentMask
        addSubview(content)
        content.addSubview(row)
        installExpandButton()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func installExpandButton() {
        expandDiscView.backgroundColor = Self.expandDisc
        expandDiscView.isUserInteractionEnabled = false
        expandGlyph.image = UIImage.symbol(
            named: "core.chevron.down", configuration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
        )?.withRenderingMode(.alwaysTemplate)
        expandGlyph.tintColor = Self.expandInk
        expandGlyph.contentMode = .center
        expandGlyph.isUserInteractionEnabled = false
        expandButton.addSubview(expandDiscView)
        expandButton.addSubview(expandGlyph)
        expandButton.accessibilityLabel = "All emotes"
        expandButton.accessibilityIdentifier = "reaction-rail.expand"
        expandButton.addAction(UIAction { [weak self] _ in self?.onExpand?() }, for: .primaryActionTriggered)
        content.addSubview(expandButton)
    }

    // MARK: - Content

    /// The rail's emotes, all of them, in one row that scrolls sideways
    /// (#3086), the chevron when `showsExpand`, the capsule `availableWidth`
    /// wide; the row back at its start.
    public func configure(items: [ReactionRailItem], showsExpand: Bool, availableWidth: CGFloat) {
        self.items = items
        let font = Self.countFont()
        let hasCounts = self.items.contains { ($0.count ?? 0) > 0 }
        layout = ReactionRailLayout(
            emoteCount: self.items.count, showsExpand: showsExpand,
            countLineHeight: hasCounts ? ceil(font.lineHeight) : nil, availableWidth: availableWidth
        )
        stretch = 0
        reclaimFromPanel()
        slots.forEach { $0.removeFromSuperview() }
        slots = self.items.enumerated().map { index, item in
            let slot = ReactionRailSlot()
            slot.configure(item, engine: engine, font: font)
            slot.accessibilityIdentifier = "reaction-rail.emote.\(index)"
            slot.addAction(UIAction { [weak self] _ in self?.select(index) }, for: .primaryActionTriggered)
            row.addSubview(slot)
            return slot
        }
        row.contentOffset = .zero
        row.alwaysBounceHorizontal = layout.scrolls
        expandButton.isHidden = !showsExpand
        accessibilityElements = slots + (showsExpand ? [expandButton] : [])
        setNeedsLayout()
    }

    /// Where the tail stands along the rail, and which side the small
    /// circle takes (`ReactionPreviewLayout.tailX`).
    public func setTail(x: CGFloat, extendsLeading: Bool) {
        tailX = x
        self.extendsLeading = extendsLeading
        setNeedsLayout()
    }

    /// Stretches the capsule `value` points down (a pull, #3078): its top,
    /// its ends and its corners kept, the emotes centred, the chevron a pill.
    public func setStretch(_ value: CGFloat) {
        let value = max(0, value)
        guard value != stretch else { return }
        stretch = value
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// The card has taken the rail's place (#3078): the capsule, its shadow,
    /// its emotes and the chevron go at once — the card draws them now —
    /// and only the tail is left, for its host to fade.
    public func yieldToPanel() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsuleMask.isHidden = true
        shadowCapsule.isHidden = true
        content.isHidden = true
        CATransaction.commit()
    }

    /// The rail whole again, for its next opening.
    private func reclaimFromPanel() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsuleMask.isHidden = false
        shadowCapsule.isHidden = false
        content.isHidden = false
        CATransaction.commit()
        alpha = 1
    }

    /// The pixel side the rail's tiles draw their art at, for a host that
    /// warms it ahead of an opening (`EmotePrefetch`): the panel's own.
    public static var artPixelSide: Int { EmoteTileView.pixelSide }

    /// The rail's whole size: the tail, and the capsule under it,
    /// stretched by a pull.
    public var railSize: CGSize {
        let capsule = layout.capsuleSize(stretch: stretch)
        return CGSize(width: capsule.width, height: capsule.height + ReactionRailLayout.tailDepth)
    }

    /// The capsule, stretched by a pull, in the rail's space: under the
    /// tail.
    public var capsuleFrame: CGRect {
        CGRect(origin: CGPoint(x: 0, y: ReactionRailLayout.tailDepth), size: layout.capsuleSize(stretch: stretch))
    }

    /// How far the row is scrolled (#3086): the panel's first row takes it
    /// over as the rail grows into it (#3078).
    public var rowOffset: CGFloat { row.contentOffset.x }

    /// The row's window — the columns before the chevron — in the rail's
    /// space.
    public var rowViewport: CGRect { row.frame }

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

    /// The slot of ❤️, the page's like, if the rail shows it.
    public var likeIndex: Int? { items.firstIndex(where: \.isLike) }

    /// ❤️ as the page's like stands now (#3077): the post's like count and
    /// whether the viewer likes it, the tint faded in or out.
    public func setLike(count: Int?, isMine: Bool) {
        guard let index = likeIndex, slots.indices.contains(index) else { return }
        let item = items[index].liked(count: count, isMine: isMine)
        guard item != items[index] else { return }
        items[index] = item
        slots[index].apply(item, animated: window != nil)
    }

    // MARK: - Layout

    override public func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        layoutShapes()
        layoutSlots()
        CATransaction.commit()
    }

    private func layoutShapes() {
        let capsule = capsuleFrame
        let web = CGPoint(x: tailX, y: capsule.minY)
        let dot = dotCentre
        let webPath = ReactionRailShape.tailWeb(centreX: tailX, edgeY: capsule.minY)
        let dotPath = ReactionRailShape.dot(at: dot)
        platter.frame = bounds
        content.frame = bounds
        platterMask.frame = bounds
        for shape in [capsuleMask, contentMask] {
            shape.frame = capsule
            shape.cornerRadius = layout.cornerRadius
            shape.cornerCurve = .circular
        }
        shadowCapsule.frame = bounds
        shadowCapsule.shadowPath = ReactionRailShape.rounded(capsule, radius: layout.cornerRadius)
        place(webMask, centredOn: web)
        webMask.path = webPath
        place(shadowWeb, centredOn: web)
        shadowWeb.shadowPath = webPath
        place(dotMask, centredOn: dot)
        dotMask.path = dotPath
        place(shadowDot, centredOn: dot)
        shadowDot.shadowPath = dotPath
    }

    /// `shape` covers the rail with its anchor on `centre`, so a scale
    /// grows it from there and its path stays in the rail's space.
    private func place(_ shape: CALayer, centredOn centre: CGPoint) {
        shape.bounds = bounds
        guard bounds.width > 0, bounds.height > 0 else { return }
        shape.anchorPoint = CGPoint(x: centre.x / bounds.width, y: centre.y / bounds.height)
        shape.position = centre
    }

    private var dotCentre: CGPoint {
        let offset = ReactionRailLayout.smallTailOffset
        return CGPoint(
            x: tailX + (extendsLeading ? -offset.width : offset.width), y: capsuleFrame.minY - offset.height
        )
    }

    /// The row's window under the capsule, the slots on it at their rest
    /// frames, lowered by half a pull's stretch (centred in the taller
    /// capsule); the chevron's pill grows from its top.
    private func layoutSlots() {
        let height = layout.size.height
        let capsule = capsuleFrame
        let viewport = layout.emoteViewport
        row.frame = CGRect(x: viewport.minX, y: capsule.minY, width: viewport.width, height: capsule.height)
        row.contentSize = CGSize(width: layout.contentWidth, height: capsule.height)
        for (index, slot) in slots.enumerated() {
            let minX = layout.slotCentreX(index) - layout.pitch / 2
            let frame = CGRect(x: minX, y: stretch / 2, width: layout.pitch, height: height)
            slot.frame = frame
            let emote = layout.emoteFrame(index).offsetBy(dx: -frame.minX, dy: 0)
            slot.place(emote: emote, count: layout.countFrame(index)?.offsetBy(dx: -frame.minX, dy: 0))
        }
        let disc = layout.expandFrame(stretch: stretch)
        let button = CGRect(
            x: disc.midX - layout.pitch / 2, y: capsule.minY, width: layout.pitch, height: capsule.height
        )
        expandButton.frame = button
        expandDiscView.frame = disc.offsetBy(dx: -button.minX, dy: 0)
        expandDiscView.layer.cornerRadius = disc.width / 2
        expandGlyph.frame = layout.expandGlyphFrame(stretch: stretch).offsetBy(dx: -button.minX, dy: 0)
    }

    /// Touches: the capsule's, a little past its edge; the rest is the
    /// overlay's (a tap there closes).
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        capsuleFrame.insetBy(dx: -4, dy: -4).contains(point)
    }

    // MARK: - Debug

    #if DEBUG
    /// Scrolls the row to `offset`, as a finger would. Tests, the demo.
    public func debugScrollRow(to offset: CGFloat, animated: Bool = false) {
        let end = max(0, row.contentSize.width - row.bounds.width)
        row.setContentOffset(CGPoint(x: min(max(0, offset), end), y: 0), animated: animated)
    }
    /// Taps emote `index` as a finger would. Tests, the demo.
    public func debugTap(_ index: Int) {
        guard slots.indices.contains(index) else { return }
        slots[index].sendActions(for: .primaryActionTriggered)
    }
    /// Slot `index`'s frame (in the rail's space, as the row is scrolled)
    /// and its count's text. Tests.
    public func debugSlotFrame(_ index: Int) -> CGRect { slots[index].convert(slots[index].bounds, to: self) }
    public func debugCountText(_ index: Int) -> String? { slots[index].countLabel.text }
    /// Slot `index`, as VoiceOver reads it. Tests.
    public func debugSlot(_ index: Int) -> UIView { slots[index] }
    public func debugEmoteFrame(_ index: Int) -> CGRect { slots[index].convert(slots[index].tile.frame, to: self) }
    public var debugExpandShown: Bool { !expandButton.isHidden }
    /// The chevron's disc (a pill under a pull) and its glyph. Tests.
    public var debugExpandDiscFrame: CGRect { expandButton.convert(expandDiscView.frame, to: self) }
    public var debugExpandGlyphFrame: CGRect { expandButton.convert(expandGlyph.frame, to: self) }
    /// Whether the capsule still draws (not yet yielded to the card). Tests.
    public var debugDrawsCapsule: Bool { !capsuleMask.isHidden && !content.isHidden }
    #endif
}

/// The rail's row (#3086): one line of emotes scrolling sideways, Telegram's
/// bar's. A drag that starts on an emote scrolls it (the emote's touch is
/// cancelled, as a list's); a tap shows at once.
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
}
