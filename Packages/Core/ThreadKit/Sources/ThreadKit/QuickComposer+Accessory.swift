import DesignSystem
import EmoteKit
import UIKit

// MARK: - The accessory slot (#2913)

extension QuickComposer {
    /// What a host puts in the composer's ONE accessory slot, above the row
    /// (#2913, the owner 2026-12-13). The composer offers the slot; each host
    /// declares what goes in it.
    public enum Accessory: Equatable, Sendable {
        /// Nothing above the row.
        case none
        /// The reaction rail alone, full width: a text page, whose comments
        /// are the page already (#2844).
        case rail
        /// "View comments 12" — the owner's open-comments glyph and the count
        /// (#3008) — in its own small glass capsule, then the rail in a second
        /// one taking the rest of the width: the media page. Two capsules, two
        /// roles — one opens a screen, the other reacts.
        case viewCommentsAndRail
    }
}

// MARK: - The row

/// The accessory row over the quick composer's field (#2913): in glass, the
/// composer's own look, no tray.
///
/// ```
///   (💬→ 12) ( 👏 👑 👍 😆 🤣 → )             ← one line: the row
///   [◉][Add a comment…  🎙 hold for voice][☺]
///
///                                     (👏)   ← from line 2: the bubble
///   [◉][So good, the light at the  ][☺]
///      [end is unreal and I…     ↑]
/// ```
///
/// - **Folded** (`setFolded`), the rail shrinks into ONE small bubble at its
///   trailing end — above the emote capsule — wearing the post's most-given
///   emote, and "View comments" folds with it: the whole row goes together.
/// - A tap on the bubble is the host's (`onBubbleTap`): the rail unfolds back
///   to this same place.
/// - The row owns its capsules' touches, never the room left of a folded
///   bubble (the post under the composer, whose touch closes it).
final class ComposerAccessoryRow: UIView {
    /// The row's height: the composer's line.
    @MainActor static var height: CGFloat { CommentsInputBar.Metrics.controlSize }
    /// Between the two capsules, and between the row and the field.
    static let gap: CGFloat = Spacing.sm
    /// Room either side of "View comments"'s glyph and count.
    static let viewCommentsPadding: CGFloat = Spacing.md
    /// Between the glyph and the count.
    static let viewCommentsGap: CGFloat = Spacing.xs

    /// "View comments"'s glyph (#3008, the owner's `commentaire-ouvrir`, lot
    /// 12): the comment's bubble with → in a disc — → opens something in the
    /// app (the comments), where ↗ would read "elsewhere". A control that
    /// opens a sheet, not a state: the outline at rest (#2777, by role).
    static let viewCommentsSymbol = AppSymbol.commentOpen.shape(role: .control)

    var onViewComments: (() -> Void)?
    var onReact: ((Emote) -> Void)?
    var onBubbleTap: (() -> Void)?

    /// "View comments 12" — its glyph and the count (#3008) — a plain button
    /// inside a glass capsule of its own (`CapsuleGlassView`, the ⚡ bubble's
    /// construction).
    let viewComments = UIButton(configuration: .plain())
    let viewCommentsGlass = CapsuleGlassView()
    let rail = ComposerReactionRail()
    /// Whether "View comments" leads the row.
    var showsViewComments = true {
        didSet {
            viewCommentsGlass.isHidden = !showsViewComments
            setNeedsLayout()
        }
    }
    private(set) var isFolded = false
    /// Whether its capsules show: they come and go round the field (#3170).
    private(set) var isShown = true
    /// Its capsules' ground: the composer's, so the row and the field wear
    /// the same look (`CommentsInputBar.appearance(for:)`, #3008): dark over
    /// media, the folded bubble included.
    var ground: ComposerConfiguration.Ground = .page {
        didSet {
            guard ground != oldValue else { return }
            overrideUserInterfaceStyle = CommentsInputBar.appearance(for: ground)
        }
    }

    /// What "View comments" says to VoiceOver (or the failure it shows in
    /// its place) and the count it wears, for tests.
    private(set) var viewCommentsTitle = "View comments"
    private(set) var viewCommentsCount: Int?
    /// Whether it wears its glyph (or a failure's words in its place).
    private(set) var viewCommentsShowsGlyph = true
    /// VoiceOver keeps the words (#3008): "View comments, 2".
    static let viewCommentsLabel = "View comments"

    override init(frame: CGRect) {
        super.init(frame: frame)
        viewComments.accessibilityIdentifier = "quick-composer.view-comments"
        viewComments.addAction(UIAction { [weak self] _ in self?.onViewComments?() }, for: .primaryActionTriggered)
        rail.strip.onEmote = { [weak self] emote in self?.onReact?(emote) }
        rail.bubbleButton.addAction(UIAction { [weak self] _ in self?.onBubbleTap?() }, for: .primaryActionTriggered)
        viewCommentsGlass.contentView.addSubview(viewComments)
        addSubview(viewCommentsGlass)
        addSubview(rail)
        setViewComments(count: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Glass once in a window, as every glass surface.
        guard window != nil, isShown, !isFolded, viewCommentsGlass.effect == nil else { return }
        viewCommentsGlass.effect = CapsuleGlassView.glass()
    }

    /// Its capsules in or out, their glass materialising round what they
    /// hold (an effect view takes no partial alpha). In the caller's
    /// animation.
    func setShown(_ shown: Bool) {
        isShown = shown
        isUserInteractionEnabled = shown
        let small = MotionPreference.reducesMotion ? CGAffineTransform.identity : .init(scaleX: 0.9, y: 0.9)
        transform = shown ? .identity : small
        viewCommentsGlass.contentView.alpha = shown ? 1 : 0
        viewCommentsGlass.effect = shown && !isFolded && window != nil ? CapsuleGlassView.glass() : nil
        rail.setShown(shown)
    }

    /// "View comments" as its glyph and its count (#3008): `[💬→] 12`, the
    /// count compact and monospaced; the glyph alone, a circle, with none.
    /// VoiceOver keeps the words.
    func setViewComments(count: Int?) {
        viewCommentsTitle = Self.viewCommentsLabel
        viewCommentsCount = count
        viewCommentsShowsGlyph = true
        var face = viewComments.configuration ?? .plain()
        face.image = Self.viewCommentsSymbol.image(CommentsInputBar.emoteToggleConfiguration)
        face.imagePlacement = .leading
        face.imagePadding = count == nil ? 0 : Self.viewCommentsGap
        face.baseForegroundColor = .label
        face.attributedTitle = count.map { count in
            var figure = AttributedString(CountFormatter.compactString(for: count))
            figure.font = UIFont.appMonospacedDigitFont(forTextStyle: .subheadline)
            figure.foregroundColor = UIColor.label
            return figure
        }
        // The glyph alone stands centred in its circle.
        let padding = count == nil ? 0 : Self.viewCommentsPadding
        face.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: padding, bottom: 0, trailing: padding)
        viewComments.configuration = face
        viewComments.accessibilityLabel = Self.viewCommentsLabel
        viewComments.accessibilityValue = count.map { "\($0)" }
        viewComments.isEnabled = true
        setNeedsLayout()
    }

    /// A failure in "View comments"'s place, in words, until the next try:
    /// no glyph, no count, not a way to the sheet meanwhile.
    func setViewCommentsFailure(_ text: String) {
        viewCommentsTitle = text
        viewCommentsCount = nil
        viewCommentsShowsGlyph = false
        var face = viewComments.configuration ?? .plain()
        face.image = nil
        face.imagePadding = 0
        var words = AttributedString(text)
        words.font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        words.foregroundColor = UIColor.label
        face.attributedTitle = words
        face.contentInsets = NSDirectionalEdgeInsets(
            top: 0, leading: Self.viewCommentsPadding, bottom: 0, trailing: Self.viewCommentsPadding
        )
        viewComments.configuration = face
        viewComments.accessibilityLabel = text
        viewComments.accessibilityValue = nil
        viewComments.isEnabled = false
        setNeedsLayout()
    }

    /// The post's emotes, its order (most given first): the rail's, and the
    /// first one the bubble's.
    func setEmotes(_ emotes: [Emote]) {
        rail.setEmotes(emotes)
    }

    /// The row, or the bubble. Animated, in the caller's animation: the
    /// rail's glass is sized by its frame on every step, so it shrinks into
    /// the bubble (or grows out of it) as one movement, its emotes fading
    /// out as its bubble's face fades in.
    func setFolded(_ folded: Bool) {
        guard folded != isFolded else { return }
        isFolded = folded
        rail.setFolded(folded)
        // Its glass dematerialises (or materialises) in the caller's
        // animation — an effect view takes no partial alpha — its words fade.
        viewComments.alpha = folded ? 0 : 1
        viewComments.isUserInteractionEnabled = !folded
        if window != nil, isShown { viewCommentsGlass.effect = folded ? nil : CapsuleGlassView.glass() }
        let shrink = CGAffineTransform(scaleX: 0.8, y: 0.8)
        viewCommentsGlass.transform = folded ? shrink : .identity
        setNeedsLayout()
    }

    /// Where the rail stands, folded or not, in the row's bounds. Pure, for
    /// tests: unfolded, after "View comments" (`leadingWidth`, 0 for none)
    /// and its gap, to the row's end; folded, one bubble at the row's end.
    static func railFrame(folded: Bool, width: CGFloat, height: CGFloat, leadingWidth: CGFloat) -> CGRect {
        if folded { return CGRect(x: width - height, y: 0, width: height, height: height) }
        let start = leadingWidth > 0 ? leadingWidth + gap : 0
        return CGRect(x: start, y: 0, width: max(height, width - start), height: height)
    }

    /// "View comments"'s width: its glyph, count and padding — never less
    /// than a circle, and a circle for the glyph alone (`GlassRound`).
    private var viewCommentsWidth: CGFloat {
        guard showsViewComments else { return 0 }
        if viewCommentsShowsGlyph, viewCommentsCount == nil { return bounds.height }
        let fitting = viewComments.sizeThatFits(CGSize(width: bounds.width, height: bounds.height))
        return max(bounds.height, ceil(fitting.width))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height
        let leading = viewCommentsWidth
        // The transform stays as set: the frame goes through the identity.
        let transform = viewCommentsGlass.transform
        viewCommentsGlass.transform = .identity
        viewCommentsGlass.frame = CGRect(x: 0, y: 0, width: leading, height: height)
        viewCommentsGlass.transform = transform
        viewComments.frame = viewCommentsGlass.bounds
        rail.frame = Self.railFrame(folded: isFolded, width: bounds.width, height: height, leadingWidth: leading)
        // The rail a true capsule, folded a true circle (`GlassRound`: the ⚡
        // bubble the owner approved, 2026-12-13).
        GlassRound.round(rail)
        // The strip keeps its unfolded width while the rail shrinks round it:
        // its emotes never squeeze, they fade.
        let open = Self.railFrame(folded: false, width: bounds.width, height: height, leadingWidth: leading)
        rail.stripWidth = open.width
    }

    /// The capsules' touches only: a folded row's room is the post's.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if !viewCommentsGlass.isHidden, !isFolded, viewCommentsGlass.frame.contains(point) { return true }
        return rail.frame.contains(point)
    }

    /// A touch on a capsule's glass is the composer's: kept, never passed on
    /// to the host, whose touches close.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
}

// MARK: - The rail

/// The reaction rail (#2913): the post's emotes in a glass capsule, scrolling
/// inside it with soft edges (`StripEdgeFade`); folded, the same glass as one
/// small bubble wearing the most-given emote.
final class ComposerReactionRail: CapsuleGlassView {
    let strip = ComposerReactionStrip()
    /// The bubble's face: the post's most-given emote.
    let face = EmoteTileView()
    /// The bubble's tap, while folded.
    let bubbleButton = UIButton(type: .custom)
    /// The strip's width, the unfolded rail's.
    var stripWidth: CGFloat = 0 { didSet { if stripWidth != oldValue { setNeedsLayout() } } }
    private(set) var isFolded = false
    var engine: EmoteEngine = .shared

    override init() {
        super.init()
        clipsToBounds = true
        accessibilityIdentifier = "quick-composer.rail"
        face.isUserInteractionEnabled = false
        face.alpha = 0
        bubbleButton.isHidden = true
        bubbleButton.accessibilityLabel = "Reactions"
        bubbleButton.accessibilityHint = "Shows the post's reactions"
        bubbleButton.accessibilityIdentifier = "quick-composer.reaction-bubble"
        contentView.addSubview(strip)
        contentView.addSubview(face)
        contentView.addSubview(bubbleButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Glass once in a window, as every glass surface (headless CI stalls
        // on one made in `init`). Interactive: a control's press response.
        guard window != nil, isShown, effect == nil else { return }
        effect = Self.glass()
    }

    /// Its glass and its emotes in or out (`ComposerAccessoryRow.setShown`).
    private var isShown = true
    func setShown(_ shown: Bool) {
        isShown = shown
        contentView.alpha = shown ? 1 : 0
        effect = shown && window != nil ? Self.glass() : nil
    }

    func setEmotes(_ emotes: [Emote]) {
        strip.setEmotes(emotes)
        if let first = emotes.first {
            face.configure(first, engine: engine, prefersAnimation: false)
            bubbleButton.accessibilityValue = first.name
        }
    }

    /// Its emotes or its bubble's face: the one fades out as the other
    /// fades in, in the caller's animation.
    func setFolded(_ folded: Bool) {
        isFolded = folded
        strip.alpha = folded ? 0 : 1
        strip.isUserInteractionEnabled = !folded
        strip.accessibilityElementsHidden = folded
        face.alpha = folded ? 1 : 0
        bubbleButton.isHidden = !folded
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let height = bounds.height
        let width = max(stripWidth, bounds.width)
        // Pinned to the rail's trailing end, as the bubble is: the emotes
        // slide under the shrinking glass toward it.
        strip.frame = CGRect(x: bounds.width - width, y: 0, width: width, height: height)
        let side = ComposerReactionStrip.glyphSide
        face.frame = CGRect(
            x: ((bounds.width - side) / 2).rounded(), y: ((height - side) / 2).rounded(), width: side, height: side
        )
        bubbleButton.frame = bounds
        GlassRound.round(self)
    }
}

// MARK: - The strip

/// The rail's emotes (#2913; #2783's row): the host's order, each once, no
/// counts; free scroll, soft edges where emotes are cut. A tap REACTS to the
/// post (the owner 2026-12-13: « Il réagit »), with a pop and a tick — it
/// never writes in the field (that is the emote button's), and the keys
/// stay up. Each target is 44 pt.
///
/// ⚠️ A DRAG ON AN EMOTE SCROLLS (the owner, 2026-12-08): a scroll view keeps
/// a touch that began on a control unless told it may take it back
/// (`touchesShouldCancel`).
final class ComposerReactionStrip: UIScrollView {
    static let glyphSide: CGFloat = 28
    static let pitch: CGFloat = 44
    /// Room at either end, inside the capsule.
    static let endInset: CGFloat = Spacing.xs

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
        contentInset = UIEdgeInsets(top: 0, left: Self.endInset, bottom: 0, right: Self.endInset)
        accessibilityIdentifier = "quick-composer.emotes"
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func touchesShouldCancel(in view: UIView) -> Bool { true }

    /// The emotes it offers; an unchanged list keeps it where it is.
    func setEmotes(_ emotes: [Emote]) {
        guard emotes != self.emotes else { return }
        self.emotes = emotes
        buttons.forEach { $0.removeFromSuperview() }
        tiles = emotes.map { _ in EmoteTileView() }
        buttons = zip(emotes, tiles).map { emote, tile in
            let button = UIButton(type: .custom)
            button.accessibilityLabel = emote.name
            button.accessibilityHint = "Reacts to the post"
            tile.isUserInteractionEnabled = false
            button.addSubview(tile)
            button.addAction(UIAction { [weak self, weak tile] _ in self?.react(with: emote, tile: tile) },
                             for: .primaryActionTriggered)
            addSubview(button)
            return button
        }
        for (emote, tile) in zip(emotes, tiles) {
            tile.configure(emote, engine: engine, prefersAnimation: false)
        }
        contentOffset = CGPoint(x: -contentInset.left, y: 0)
        setNeedsLayout()
    }

    /// The reaction: the tile pops where it stands, a tick, then the host
    /// sends it (the footer strip's, #2651).
    private func react(with emote: Emote, tile: UIView?) {
        Haptics.play(.tick)
        if let tile, !MotionPreference.reducesMotion {
            let pop = CAKeyframeAnimation(keyPath: "transform.scale")
            pop.values = [1, 1.35, 0.92, 1]
            pop.keyTimes = [0, 0.35, 0.7, 1]
            pop.duration = 0.32
            tile.layer.add(pop, forKey: "react")
        }
        onEmote?(emote)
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
        StripEdgeFade.fadeCutEdges(of: self)
    }

    #if DEBUG
    /// Taps the `index`th emote. Tests.
    func debugTap(_ index: Int) { buttons[index].sendActions(for: .primaryActionTriggered) }
    /// The `index`th target's frame. Tests.
    func debugTargetFrame(_ index: Int) -> CGRect { buttons[index].frame }
    #endif
}
