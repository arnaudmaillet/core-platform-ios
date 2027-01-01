import UIKit

/// The app's button that is ONE SYMBOL (#1666): a 44pt bubble on a ground —
/// the profile's QR and "...", the place's star, a request's ✕ — or a bare
/// glyph with an optional count — a card's ♡ 1.2K, ☆, ↻, 💬, a row's ✕ — on
/// `AppControl`'s shared behaviour (the press, haptics, hit region, gating,
/// appear / go, menu). Words are `AppButton`'s.
///
/// ```
///   bubble (a 44pt circle on a ground)      glyph (content only)
///      ╭───╮  quiet · prominent              ♡ 1.2K   ☆   ↻
///      │ ⌗ │  tinted · material
///      ╰───╯                                 Button Shapes on → a quiet capsule
/// ```
///
/// Its motions are a symbol's: a symbol swapped for another is replaced
/// (UIKit's replace), a count rolls up or down, a selection cross-fades its
/// tint, a like bounces. Both styles swell under the finger as a system
/// Liquid Glass button does (the owner, 2026-10-24).
@MainActor
open class AppIconButton: AppControl {
    // MARK: - Look

    public enum Style: Equatable, Sendable {
        /// A 44pt circle holding the symbol (`HeroTray.bubbleSize`), on a
        /// ground.
        case bubble(Ground)
        /// The symbol alone, with its count when it has one. A press shows a
        /// dim (or a wash, `washesOnPress`); Button Shapes gives it a quiet
        /// ground.
        case glyph
    }

    /// What the button shows: a symbol, and a count beside it.
    public struct Content: Equatable, Sendable {
        public var symbol: String
        /// Drawn compact (1.2K) in monospaced digits; it is also the
        /// accessibility value.
        public var count: Int?

        public init(symbol: String, count: Int? = nil) {
            self.symbol = symbol
            self.count = count
        }

        public static func symbol(_ symbol: String) -> Content { Content(symbol: symbol) }

        /// The count drawn.
        var text: String? { count.map(CountFormatter.compactString(for:)) }
    }

    // MARK: - State

    public let style: Style
    public private(set) var content: Content

    /// A bubble's ground while selected. Nil swaps prominent and quiet and
    /// keeps the others.
    public var selectedGround: Ground? { didSet { refresh() } }
    /// The SYMBOL's ink while selected (a liked heart's red). The count keeps
    /// the ink: the heart says "yours", the number stays the post's (#934).
    /// Nil keeps the ink.
    public var selectedTint: UIColor? { didSet { refresh() } }
    /// Selected, the symbol is the POINTS HEART (#1128): the heart in the
    /// points gradient (`LikesHeartView`) drawn over the button's own glyph,
    /// which goes clear — the button still lays it out, so nothing moves. At
    /// rest the glyph is the button's own, in its ink. Off by default.
    public var drawsLikesHeart = false { didSet { refresh() } }
    /// The gradient heart, while it is shown.
    public private(set) var likesHeart: LikesHeartView?
    /// The symbol's own animation (#3179), made by the first tap: `animate(_:)`.
    var animatedIcon: AnimatedButtonIcon?
    var tapMotion: (symbol: AnimatedIcon.Symbol, role: SymbolRole)?
    /// What the button's state is of (a post): another one never sees the
    /// animation of the last. Set it before the state.
    public var iconSubject: AnyHashable?
    /// A tap also bounces the symbol (a like). Off by default. Not where the
    /// symbol's animation answers the tap: one motion per tap.
    public var bouncesSymbolOnTap = false
    /// Draws the symbol at this point size, medium weight, instead of the
    /// style's text-matched one — a card's actions stand level with its lone
    /// glyphs (`PostActionPillView.glyphPointSize`). Nil: the style's own.
    public var symbolPointSize: CGFloat? { didSet { refresh() } }
    /// How a symbol swapped for another is replaced: UIKit's replace by
    /// default; a toggle answering the tap at once takes a quicker one
    /// (a voice message's play button, `.replace.offUp` at twice the speed).
    public var symbolTransition = UISymbolContentTransition(.replace) { didSet { refresh() } }
    /// How a symbol swapped for another moves: the replace above, or the
    /// scale and fade a glyph in glass takes (`PlayPauseGlyph`, #2276). A
    /// play button takes its site's (`PlayPauseGlyph.swap(for:)`).
    public var symbolSwap: PlayPauseGlyph.Swap = .replace { didSet { refresh() } }
    /// A glyph's width follows its content, its neighbours with it, in a
    /// spring. Off for a button its host sizes: there is nothing to follow,
    /// and the replace's new symbol only showed once that spring had
    /// settled, 0.45 s after the tap (filmed, the owner's device check,
    /// 2026-11-06).
    public var followsContentSize = true

    /// The count in words, for VoiceOver ("74 thousand reactions"). Nil: its
    /// digits.
    public var spokenCount: ((Int?) -> String?)? { didSet { refresh() } }

    /// A view in the symbol's place, its count left as it is: the viewer's
    /// reactions in a post's ♥ (#3216). The symbol is still laid out, clear, and
    /// its own animation does not play; the view stands on its centre at its own
    /// size, held off the count (`standInGap`).
    public var glyphStandIn: UIView? {
        didSet {
            guard glyphStandIn !== oldValue else { return }
            oldValue?.removeFromSuperview()
            if let glyphStandIn {
                stopIcon()
                addSubview(glyphStandIn)
            }
            refresh()
            setNeedsLayout()
            standInWidth = 0
            superview?.setNeedsLayout()
        }
    }
    /// The stand-in's width as last placed.
    private var standInWidth: CGFloat = 0

    // MARK: - Init

    /// - Parameters:
    ///   - sound: the tick a tap plays (`UISound.tap`). Nil by default.
    ///   - dims: the press also fades the button a little. A glyph defaults
    ///     to it, having no ground to highlight; a bubble does not.
    public init(style: Style, content: Content, sound: UISound? = nil, dims: Bool? = nil) {
        self.style = style
        self.content = content
        super.init(pressStyle: .swell, sound: sound, dims: dims ?? (style == .glyph))
        // A fixed-size symbol does not grow with the text size: a long press
        // shows it large.
        showsLargeContentViewer = true
        scalesLargeContentImage = true
        addInteraction(UILargeContentViewerInteraction())
        refresh()
        // The symbol follows the text size; the bubble's centring is in
        // points, so it is worked out again.
        if style != .glyph {
            registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (button: Self, _) in button.refresh() }
        }
    }

    /// ⚠️ The host's hold replaces the large content viewer: at the
    /// accessibility text sizes the viewer sends the button's action when the
    /// finger lifts, so holding a ♥ opened the reaction rail and liked the
    /// post (filmed, #3215).
    override public var onHold: (() -> Void)? {
        didSet { showsLargeContentViewer = onHold == nil }
    }

    // MARK: - Layout

    override open var intrinsicContentSize: CGSize {
        if case .bubble = style {
            return CGSize(width: HeroTray.bubbleSize, height: HeroTray.bubbleSize)
        }
        return super.intrinsicContentSize
    }

    override open func layoutSubviews() {
        super.layoutSubviews()
        if let likesHeart, let imageView {
            likesHeart.frame = imageView.convert(imageView.bounds, to: self)
            bringSubviewToFront(likesHeart)
        }
        placeStandIn()
    }

    /// Centred on the symbol, but never nearer the count than the gap.
    private func placeStandIn() {
        guard let glyphStandIn, let imageView else { return }
        let glyph = imageView.convert(imageView.bounds, to: self)
        let width = glyphStandIn.intrinsicContentSize.width, half = width / 2
        if width != standInWidth {
            standInWidth = width
            // It may pass the button: what holds the button sizes itself to it.
            superview?.setNeedsLayout()
        }
        var x = glyph.midX
        if content.count != nil, let titleLabel, !titleLabel.bounds.isEmpty {
            let count = titleLabel.convert(titleLabel.bounds, to: self)
            x = count.midX > glyph.midX
                ? min(x, count.minX - Self.standInGap - half) : max(x, count.maxX + Self.standInGap + half)
        }
        glyphStandIn.center = CGPoint(x: x, y: glyph.midY)
    }

    /// The size the button takes for `content`, resolved now — not at the
    /// next update pass.
    public func fittingSize(for content: Content) -> CGSize {
        if case .bubble = style { return CGSize(width: HeroTray.bubbleSize, height: HeroTray.bubbleSize) }
        let scratch = UIButton(configuration: configuration(for: content))
        scratch.updateConfiguration()
        let fitted = scratch.sizeThatFits(UIView.layoutFittingCompressedSize)
        return CGSize(width: ceil(fitted.width), height: ceil(fitted.height))
    }

    // MARK: - Content

    /// Shows `content`. Animated: a count rolls up or down, a symbol is
    /// replaced; the width follows in the same beat.
    public func setContent(_ content: Content, animated: Bool) {
        guard content != self.content else { return }
        let old = self.content
        self.content = content
        guard animated, window != nil else {
            refresh()
            invalidateIntrinsicContentSize()
            superview?.setNeedsLayout()
            return
        }
        let reduced = reducesMotion()
        if old.count != content.count {
            // A symbol changing with it is replaced by the same refresh.
            rollCount(from: old.count ?? 0, to: content.count ?? 0, reduced: reduced)
        } else if hasOwnMotion {
            showStill { self.refresh() }
            resize()
        } else {
            replaceSymbol(reduced: reduced)
        }
    }

    /// Shows `content` and the selection together — a like is both a filled
    /// heart and a count — in one beat.
    public func setContent(_ content: Content, selected: Bool, animated: Bool) {
        setSelected(selected, animated: animated)
        setContent(content, animated: animated)
    }

    /// The count's own transition: the digits are pushed up when it grows,
    /// down when it shrinks.
    private func rollCount(from old: Int, to new: Int, reduced: Bool) {
        let transition = CATransition()
        transition.duration = Metrics.fadeDuration
        transition.timingFunction = CAMediaTimingFunction(name: .easeOut)
        if reduced {
            transition.type = .fade
            record(.countFade)
        } else {
            transition.type = .push
            transition.subtype = new >= old ? .fromTop : .fromBottom
            record(.countRoll(up: new >= old))
        }
        refresh()
        updateConfiguration()
        layoutIfNeeded()
        titleLabel?.layer.add(transition, forKey: "appButton.count")
        resize()
    }

    /// A symbol swapped for another: UIKit's replace transition, or the
    /// scale and fade (`symbolSwap`).
    private func replaceSymbol(reduced: Bool) {
        if reduced {
            record(.symbolFade)
            UIView.transition(with: self, duration: Metrics.fadeDuration, options: [.transitionCrossDissolve, .allowUserInteraction]) {
                self.refresh()
                self.layoutIfNeeded()
            }
        } else if symbolSwap == .scaleAndFade {
            record(.symbolScaleAndFade)
            PlayPauseGlyph.scaleAndFade(self) {
                self.refresh()
            }
        } else {
            record(.symbolReplace)
            refresh()
        }
        resize()
    }

    /// The width follows the content, the neighbours with it.
    private func resize() {
        guard case .glyph = style, followsContentSize else { return }
        invalidateIntrinsicContentSize()
        superview?.setNeedsLayout()
        let root = layoutRoot ?? self
        UIView.animate(
            springDuration: Metrics.resizeDuration, bounce: Metrics.resizeBounce,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            root.layoutIfNeeded()
        }
    }

    // MARK: - Selected

    /// Selected (liked, saved, followed): the ground and the symbol's tint
    /// cross-fade.
    public func setSelected(_ selected: Bool, animated: Bool) {
        let plays = animatedIcon?.show(isOn: selected, of: iconSubject) == true
        guard selected != isSelected else { return }
        guard animated || plays, window != nil else {
            isSelected = selected
            return
        }
        if hasOwnMotion { return showStill { self.isSelected = selected } }
        record(.stateTint)
        UIView.transition(with: self, duration: Metrics.fadeDuration, options: [.transitionCrossDissolve, .allowUserInteraction]) {
            self.isSelected = selected
            self.updateConfiguration()
            self.layoutIfNeeded()
        }
    }

    // MARK: - Motion

    override open func didTap() {
        playIcon()
        if bouncesSymbolOnTap, animatedIcon?.answersTap != true { playSymbolEffect() }
    }

    /// The symbol's own effect on an action (a like): a bounce (a flash of
    /// the ink for a test asking for the fallback).
    public func playSymbolEffect() {
        guard let imageView else { return }
        if reducesMotion() {
            record(.symbolFlash)
            imageView.alpha = 0.35
            UIView.animate(withDuration: Metrics.fadeDuration, delay: 0, options: [.allowUserInteraction]) {
                imageView.alpha = 1
            }
        } else {
            record(.symbolBounce)
            if let likesHeart { likesHeart.bounce() } else { imageView.addSymbolEffect(.bounce) }
        }
    }

    /// An action that came back fine: optionally the symbol changes (a
    /// checkmark), and the success notification plays if asked.
    public func succeed(showing symbol: String? = nil) {
        if notifiesCompletion { notify(.success) }
        guard let symbol else { return }
        setContent(Content(symbol: symbol, count: content.count), animated: true)
    }

    // MARK: - Accessibility

    /// The label a caller gave ("Like"), which a refresh never overwrites.
    private var explicitAccessibilityLabel: String?

    override open var accessibilityLabel: String? {
        get { explicitAccessibilityLabel ?? super.accessibilityLabel }
        set { explicitAccessibilityLabel = newValue }
    }

    override open func refreshAccessibility() {
        super.refreshAccessibility()
        isAccessibilityElement = true
        accessibilityValue = spokenCount?(content.count) ?? content.count.map(String.init)
        largeContentTitle = content.text ?? accessibilityLabel
        largeContentImage = UIImage.symbol(named: content.symbol)
    }

    // MARK: - Configuration

    /// Whether the gradient heart stands for the glyph now.
    private var showsLikesHeart: Bool {
        drawsLikesHeart && isSelected && isEnabled
    }

    override open func refresh() {
        configuration = configuration(for: content)
        refreshLikesHeart()
        refreshAnimatedIcon()
        refreshGrounds()
        refreshAccessibility()
    }

    /// The ground drawn now: a bubble's (the selected one when selected); a
    /// glyph's only under Button Shapes.
    override open var currentGround: Ground? {
        switch style {
        case .glyph:
            return buttonShapes() ? .quiet : nil
        case .bubble(let ground):
            guard isSelected else { return ground }
            if let selectedGround { return selectedGround }
            switch ground {
            case .prominent: return .quiet
            case .quiet: return .prominent
            case .tinted, .material, .monochrome: return ground
            }
        }
    }

    /// The configuration for `content`, at the button's style and state.
    func configuration(for content: Content) -> UIButton.Configuration {
        var config: UIButton.Configuration
        switch currentGround {
        case .prominent?:
            config = .filled()
            // The prominent view is the ground; the configuration's fill
            // stays clear over it.
            config.baseBackgroundColor = .clear
            config.baseForegroundColor = .white
        case .quiet?:
            config = .filled()
            config.baseBackgroundColor = HeroTray.fill
            config.baseForegroundColor = .label
        case .tinted?: config = .tinted()
        case .material?:
            config = .plain()
            config.baseForegroundColor = .label
            config.background.backgroundColor = .clear
        case .monochrome?:
            config = .filled()
            // Black and white by appearance, never the semantic background:
            // inside a sheet that resolves to its elevated grey, and the
            // words vanished on the dark white (seen on the simulator).
            config.baseBackgroundColor = AppControl.monochromeFill
            config.baseForegroundColor = AppControl.monochromeInk
        case nil:
            config = .plain()
            config.baseForegroundColor = .label
            // ⚠️ `.plain()` GROWS A TINTED GROUND WHEN SELECTED (a liked heart
            // came out on a blue pill). A glyph has no ground in any state;
            // the press is the dim.
            config.background.backgroundColorTransformer = UIConfigurationColorTransformer { _ in .clear }
        }
        if let inkColor { config.baseForegroundColor = inkColor }
        if isSelected, style == .glyph, let selectedTint {
            config.imageColorTransformer = UIConfigurationColorTransformer { _ in selectedTint }
        }
        if showsLikesHeart || glyphStandIn != nil {
            // The gradient heart draws it (`likesHeart`), or the view in its
            // place; the button's own glyph only holds the place.
            config.imageColorTransformer = UIConfigurationColorTransformer { _ in .clear }
        }
        config.cornerStyle = .capsule

        let font = Self.font(for: style)
        config.contentInsets = Self.insets(for: style)
        config.imagePadding = Spacing.xs
        config.preferredSymbolConfigurationForImage = symbolPointSize.map {
            UIImage.SymbolConfiguration(pointSize: $0, weight: .medium, scale: .medium)
        } ?? UIImage.SymbolConfiguration(font: font, scale: style == .glyph ? .small : .medium)
        // Alone in its bubble, the glyph is centred for the eye, at the size
        // drawn; bare, or beside its count, it keeps its edge (#3165).
        if style == .glyph {
            config.image = UIImage.symbol(named: content.symbol)
        } else {
            config.setGlyphAlone(UIImage.symbol(named: content.symbol), insets: config.contentInsets, in: effectiveUserInterfaceLayoutDirection)
        }
        // A symbol swapped for another is replaced — the one symbol motion
        // UIKit does here.
        // None for an icon with its own animation (#3179): a second tap that
        // cut it short uncovered the system's, still running, and a state from
        // elsewhere is shown still.
        config.symbolContentTransition =
            reducesMotion() || symbolSwap == .scaleAndFade || hasOwnMotion ? nil : symbolTransition
        // On its slot's leading edge, a glyph stands where it does beside a
        // count: UIKit narrows the insets of a button with no title at all,
        // and moved it 3 pt (#3253).
        let holdsEdge = contentHorizontalAlignment == .leading
        if let text = content.text ?? (holdsEdge ? "\u{200B}" : nil) {
            config.attributedTitle = AttributedString(text, attributes: AttributeContainer([.font: font]))
        }

        if !isEnabled {
            // Greyed ground and ink, whatever the style.
            config.baseForegroundColor = .tertiaryLabel
            if currentGround != nil {
                config.background.backgroundColor = .tertiarySystemFill
            }
        }
        return config
    }

    static func font(for style: Style) -> UIFont {
        switch style {
        case .bubble:
            UIFont.scaledSystemFont(ofSize: 17, weight: .regular, relativeTo: .body, maximumPointSize: 22)
        case .glyph:
            UIFont.scaledMonospacedDigitSystemFont(ofSize: 13, weight: .semibold, relativeTo: .footnote, maximumPointSize: 17)
        }
    }

    static func insets(for style: Style) -> NSDirectionalEdgeInsets {
        switch style {
        case .bubble: .zero
        case .glyph: NSDirectionalEdgeInsets(top: Spacing.xs, leading: Spacing.sm, bottom: Spacing.xs, trailing: Spacing.sm)
        }
    }

    /// Mounts or removes the gradient heart for the current state, sized as
    /// the button sizes its glyph.
    private func refreshLikesHeart() {
        guard showsLikesHeart else {
            likesHeart?.removeFromSuperview()
            likesHeart = nil
            return
        }
        let heart = likesHeart ?? {
            let view = LikesHeartView()
            addSubview(view)
            likesHeart = view
            return view
        }()
        heart.configuration = configuration?.preferredSymbolConfigurationForImage ?? AppSymbol.fixed(15)
        heart.setLiked(content.symbol == LikesSymbol.glyph || content.symbol == AppSymbol.liked.rawValue, animated: false)
        heart.ink = configuration?.baseForegroundColor ?? .label
        setNeedsLayout()
    }
}

private extension AppIconButton {
    /// The least air between the view in the symbol's place and the count.
    static var standInGap: CGFloat { 1 }
}
