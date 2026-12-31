import DesignSystem
import EmoteKit
import UIKit

// MARK: - The row

/// The row over the quick composer's field (#2913): the reaction rail, in glass,
/// the composer's width.
///
/// ```
///   ( 👏 👑 👍 😆 🤣 😮 😍 → )
///   ╭ Add a comment…            ╮
///   ╰ (◉)                  ☺  🎙 ╯
/// ```
///
/// - It stays while the comment is written and sent, on the field's top as the
///   lines come (the owner, 2026-12-26), and leaves only while a voice is
///   recorded (`QuickComposer.wantsAccessoryRow`).
/// - A send that failed says so in its place (`failure`), until the next try.
final class ComposerAccessoryRow: UIView {
    /// The row's height: the composer's line.
    @MainActor static var height: CGFloat { CommentsInputBar.Metrics.controlSize }
    /// Between the row and the field.
    static let gap: CGFloat = Spacing.sm

    var onReact: ((Emote) -> Void)?

    let rail = ComposerReactionRail()
    private let notice = CapsuleGlassView()
    private let noticeWords = UILabel()
    /// What a failed send says, in the rail's place; nil, the rail.
    var failure: String? {
        didSet {
            noticeWords.text = failure
            rail.isHidden = failure != nil
            notice.isHidden = failure == nil
            applyGlass()
            setNeedsLayout()
        }
    }
    /// Whether it shows: it comes and goes round the field (#3170).
    private(set) var isShown = true
    /// Its ground: the composer's, so the row and the field wear the same look
    /// (`CommentsInputBar.appearance(for:)`, #3008): dark over media.
    var ground: ComposerConfiguration.Ground = .page {
        didSet {
            guard ground != oldValue else { return }
            overrideUserInterfaceStyle = CommentsInputBar.appearance(for: ground)
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        rail.strip.onEmote = { [weak self] emote in self?.onReact?(emote) }
        noticeWords.font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        noticeWords.adjustsFontForContentSizeCategory = true
        noticeWords.textColor = .label
        notice.contentView.addSubview(noticeWords)
        notice.isHidden = true
        addSubview(notice)
        addSubview(rail)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyGlass()
    }

    /// The notice's glass, once in a window, as every glass surface.
    private func applyGlass() {
        notice.effect = isShown && failure != nil && window != nil ? CapsuleGlassView.glass() : nil
    }

    /// In or out, its glass materialising round what it holds (an effect view
    /// takes no partial alpha). In the caller's animation.
    func setShown(_ shown: Bool) {
        isShown = shown
        isUserInteractionEnabled = shown
        let small = MotionPreference.reducesMotion ? CGAffineTransform.identity : .init(scaleX: 0.9, y: 0.9)
        transform = shown ? .identity : small
        notice.contentView.alpha = shown ? 1 : 0
        applyGlass()
        rail.setShown(shown)
    }

    /// The post's emotes, in its order (most given first).
    func setEmotes(_ emotes: [Emote]) {
        rail.setEmotes(emotes)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        rail.frame = bounds
        let words = noticeWords.sizeThatFits(bounds.size).width
        let width = min(bounds.width, ceil(words) + 2 * Spacing.md)
        let start = effectiveUserInterfaceLayoutDirection == .rightToLeft ? bounds.width - width : 0
        notice.frame = CGRect(x: start, y: 0, width: width, height: bounds.height)
        noticeWords.frame = notice.bounds.insetBy(dx: Spacing.md, dy: 0)
    }

    /// The capsules' touches only, a finger's width round them.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        ComposerPlace.reach(of: failure == nil ? rail.frame : notice.frame).contains(point)
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let shown = failure == nil ? rail.frame : notice.frame
        guard ComposerPlace.reach(of: shown).contains(point) else { return nil }
        return super.hitTest(ComposerPlace.pull(point, into: shown), with: event)
    }

    /// A touch on a capsule's glass is the composer's: kept, never passed on
    /// to the host, whose touches close.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {}
}

// MARK: - The rail

/// The reaction rail (#2913): the post's emotes in a glass capsule, scrolling
/// inside it with soft edges (`StripEdgeFade`).
final class ComposerReactionRail: CapsuleGlassView {
    let strip = ComposerReactionStrip()
    override init() {
        super.init()
        clipsToBounds = true
        accessibilityIdentifier = "quick-composer.rail"
        contentView.addSubview(strip)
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
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        strip.frame = bounds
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
