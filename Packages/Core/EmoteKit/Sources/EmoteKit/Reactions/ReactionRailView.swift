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
///   horizontal scroll view (`row`) under the whole capsule; the chevron
///   stays at the end, and the emotes pass behind it (#3088). A sideways
///   drag on an emote scrolls the row; a vertical one is the overlay's (up
///   the pull, down the way back).
/// - **A tap is the slot's `.touchUpInside`** (#3088): ⚠️ A PLAIN `UIControl`
///   NEVER SENDS `.primaryActionTriggered` — only `UIButton` and the system
///   controls do — so a slot listening for it answered no finger on the
///   device, while the tests, sending the event themselves, passed.
/// - **The chevron** (⌃, `expandButton`) is the door to the full panel
///   (#3078, up since #3088): timed last; a pull stretches it into a pill
///   (`stretch`). It is UIKit's own Liquid Glass button (#3088, the owner:
///   no blur; then « part of the glass, not laid on top of it »): a
///   `UIButton` on `UIButton.Configuration.glass()`, the glyph its
///   configuration's image in the system's adaptive ink, so it moves and
///   scales with the glass's swell under the finger — the emotes scrolling
///   under it showing through, its whole column its touch (`hitTest`). The
///   capsule is a plain fill, never glass, so the button is the rail's one
///   glass and needs no container. The glass is never faded nor
///   transformed (`HoldRingDiscView`'s rules): it comes in by the system's
///   own materialising — the glass configuration set inside an animation
///   (#2948) — at the chevron's moment of the
///   unfurl and when the panel gives the row back
///   (`ReactionRailView+Unfurl`).
/// - **The pull** (#3078): `setStretch(_:)` grows the capsule by the
///   stretch (`ReactionRailLayout`'s stretched frames) — the overlay keeps
///   the rail's bottom, so its top rises with the finger; past the threshold
///   the panel's card takes over (`yieldToPanel()`).
/// - **❤️ is the page's like** (`ReactionRailItem.isLike`, the owner,
///   2026-12-21): its slot shows the post's like count and the viewer's like
///   (`setLike`), and its tap is the host's like, whose own feedback plays.
@MainActor
public final class ReactionRailView: UIView {
    /// The platter's fill.
    public static let platterFill = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(white: 0.17, alpha: 0.92) : UIColor(white: 1, alpha: 0.6)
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
    /// The glass button's plain holder, unclipped: what the panel's ghost
    /// snapshots — a snapshot of a glass view itself mirrors its content
    /// alone, never its material (filmed: the glyph without its glass).
    let expandBubble = UIView()
    /// The chevron's Liquid Glass button (#3088): plain and empty until its
    /// glass materialises on the window (`materialiseExpandGlass`), over the
    /// emotes passing under it; its tap and VoiceOver's "All emotes".
    let expandButton = UIButton(configuration: .plain())
    /// Whether the button wears its glass now.
    var expandWearsGlass = false
    /// The glass's materialising, waiting for the chevron's moment.
    var pendingGlassChange: DispatchWorkItem?
    /// The time the unfurl counts from. Tests stop it: on a slow machine the
    /// chevron's moment was over before they looked.
    var clock: () -> CFTimeInterval = CACurrentMediaTime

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

    /// The chevron over the row, outside the capsule's mask (glass under a
    /// masked ancestor renders wrong), in its unclipped holder: a clip
    /// shaves the glass, drawn a little past its bounds, and cuts its swell
    /// (`CapsuleGlassView`). Its glyph centred in the circle at rest; under
    /// a pull it leads the pill from its top (`leadExpandGlyph`).
    private func installExpandButton() {
        expandButton.contentVerticalAlignment = .center
        expandButton.contentHorizontalAlignment = .center
        expandButton.accessibilityLabel = "All emotes"
        // Said here: with Xcode 26, the button's own trait came back empty in tests.
        expandButton.accessibilityTraits = .button
        expandButton.accessibilityIdentifier = "reaction-rail.expand"
        expandButton.addAction(UIAction { [weak self] _ in self?.onExpand?() }, for: .primaryActionTriggered)
        expandButton.configuration = Self.expandFace(glass: false)
        expandBubble.addSubview(expandButton)
        addSubview(expandBubble)
    }

    /// The chevron's glyph: core.chevron.up, 15 pt semibold.
    static let expandSymbol = UIImage.symbol(
        named: "core.chevron.up", configuration: UIImage.SymbolConfiguration(pointSize: 15, weight: .semibold)
    )

    /// The chevron's face: the system's glass with the glyph — no ink of
    /// ours, the glass's own adaptive one — or, before its glass, plain and
    /// empty. Its glyph centred in the circle (#3088, the owner on the
    /// device: a glyph laid from the top sat high — the glass sizes the
    /// symbol its own way), `top` pt from the top instead under a pull.
    static func expandFace(glass: Bool, top: CGFloat? = nil) -> UIButton.Configuration {
        var face: UIButton.Configuration = glass ? .glass() : .plain()
        face.cornerStyle = .capsule
        face.image = glass ? expandSymbol : nil
        face.contentInsets = NSDirectionalEdgeInsets(
            top: top ?? 0, leading: 0, bottom: top == nil ? 2 * expandGlyphLift : 0, trailing: 0
        )
        return face
    }

    /// How far the glyph is lifted from the circle's centre (#3088, measured
    /// at 3×): centred by its box, the chevron's ink stood 0.7 pt under the
    /// centre; lifted by as much, its ink stands on the circle's centre
    /// (the owner asked for it centred, 2026-12-22).
    static let expandGlyphLift: CGFloat = 0.75

    /// The glyph's lead under a pull: centred in the circle at rest; once
    /// stretched, held where it stood at rest, at the pill's top, so the
    /// pill grows under it. Set when the stretch leaves or comes back to 0,
    /// never per frame; `restTop` is where the glyph stood, measured before
    /// the stretch.
    func leadExpandGlyph(restTop: CGFloat?) {
        let lead = stretch > 0 ? restTop : nil
        expandButton.contentVerticalAlignment = lead == nil ? .center : .top
        guard expandButton.configuration?.image != nil else { return }
        UIView.performWithoutAnimation {
            expandButton.configuration = Self.expandFace(glass: expandWearsGlass, top: lead)
            expandButton.layoutIfNeeded()
        }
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
        leadExpandGlyph(restTop: nil)
        reclaimFromPanel()
        slots.forEach { $0.removeFromSuperview() }
        slots = self.items.enumerated().map { index, item in
            let slot = ReactionRailSlot()
            slot.configure(item, engine: engine, font: font)
            slot.accessibilityIdentifier = "reaction-rail.emote.\(index)"
            // ⚠️ `.touchUpInside`: a plain control never sends
            // `.primaryActionTriggered` (see the type's doc).
            slot.addAction(UIAction { [weak self] _ in self?.select(index) }, for: ReactionRailSlot.tapEvent)
            row.addSubview(slot)
            return slot
        }
        row.contentOffset = .zero
        row.alwaysBounceHorizontal = layout.scrolls
        expandBubble.isHidden = !showsExpand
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
        let leaves = stretch == 0 && value > 0
        let returns = stretch > 0 && value == 0
        let restTop = leaves ? expandButton.imageView?.frame.minY : nil
        stretch = value
        if leaves || returns { leadExpandGlyph(restTop: restTop) }
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// The card has taken the rail's place (#3078): the capsule, its shadow,
    /// its emotes and the chevron go at once — the card draws them now —
    /// and only the tail is left, for its host to fade.
    public func yieldToPanel() {
        setDrawsCapsule(false)
    }

    /// The rail whole again: for its next opening, or the panel closed back
    /// into it (#3088), the chevron's glass materialising again when
    /// `animated`.
    func reclaimFromPanel(animated: Bool = false) {
        let yielded = content.isHidden
        setDrawsCapsule(true)
        alpha = 1
        guard animated, yielded else { return }
        materialiseExpandGlass(after: 0)
    }

    /// Off the window the glass goes (never built off screen), so the next
    /// opening materialises it again.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window == nil else { return }
        dematerialiseExpandGlass()
    }

    private func setDrawsCapsule(_ draws: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        capsuleMask.isHidden = !draws
        shadowCapsule.isHidden = !draws
        content.isHidden = !draws
        expandBubble.isHidden = !draws || !layout.showsExpand
        CATransaction.commit()
        // Yielded (its ghost already taken), the glass goes with the capsule,
        // to materialise again when the row comes back.
        if !draws { dematerialiseExpandGlass() }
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
    public var rowViewport: CGRect {
        let viewport = layout.emoteViewport
        let capsule = capsuleFrame
        return CGRect(x: viewport.minX, y: capsule.minY, width: viewport.width, height: capsule.height)
    }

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

    /// The row under the whole capsule, the slots on it at their rest
    /// frames, lowered by half a pull's stretch (centred in the taller
    /// capsule); the chevron's glass over its end, a pill growing from its
    /// top.
    private func layoutSlots() {
        let height = layout.size.height
        let capsule = capsuleFrame
        row.frame = capsule
        row.contentSize = CGSize(width: layout.rowContentWidth, height: capsule.height)
        for (index, slot) in slots.enumerated() {
            let minX = layout.slotCentreX(index) - layout.pitch / 2
            let frame = CGRect(x: minX, y: stretch / 2, width: layout.pitch, height: height)
            slot.frame = frame
            slot.place(layout, slot: index, dx: -frame.minX)
        }
        // The glass grows by its frame, never a transform: a circle, a pill
        // under a pull, concentric with the capsule's round end; the button
        // its whole content, the glyph at its top.
        let glass = layout.expandFrame(stretch: stretch).offsetBy(dx: 0, dy: capsule.minY)
        expandBubble.frame = glass
        expandButton.frame = expandBubble.bounds
    }

    /// The chevron's column, the button's touch: its whole height, from the
    /// row's window to the capsule's end, in the rail's space.
    private var expandColumnFrame: CGRect {
        layout.expandColumn(stretch: stretch).offsetBy(dx: 0, dy: capsuleFrame.minY)
    }

    /// Touches: the capsule's, a little past its edge; the rest is the
    /// overlay's (a tap there closes).
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        capsuleFrame.insetBy(dx: -4, dy: -4).contains(point)
    }

    /// A touch anywhere in the chevron's column is its button's, inside the
    /// glass, so the glass hears it and swells (#3088) — on the glass or
    /// beside it, over an emote passing under.
    override public func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit != nil, layout.showsExpand, !expandBubble.isHidden, expandButton.isUserInteractionEnabled,
              expandColumnFrame.insetBy(dx: 0, dy: -4).contains(point)
        else { return hit }
        return expandButton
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
    public var debugExpandShown: Bool { !expandBubble.isHidden }
    /// The chevron's glass button (a pill under a pull) and its glyph. Tests.
    public var debugExpandDiscFrame: CGRect { expandBubble.frame }
    /// Where the glyph is laid: the disc's square at the pill's top.
    public var debugExpandGlyphFrame: CGRect {
        layout.expandGlyphFrame(stretch: stretch).offsetBy(dx: 0, dy: capsuleFrame.minY)
    }
    /// Whether the capsule still draws (not yet yielded to the card). Tests.
    public var debugDrawsCapsule: Bool { !capsuleMask.isHidden && !content.isHidden }
    /// The view a finger at `point` (the rail's space) lands on. Tests.
    public func debugHit(at point: CGPoint) -> UIView? { hitTest(point, with: nil) }
    #endif
}

/// The rail's row (#3086): one line of emotes scrolling sideways, Telegram's
/// bar's. A sideways drag that starts on an emote scrolls it (the emote's
/// touch is cancelled, as a list's); a vertical one is never the row's but
/// the overlay's (#3088: up the pull, down the way back); a tap shows at
/// once.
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
