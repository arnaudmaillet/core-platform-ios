import CoreModels
import DesignSystem
import EmoteKit
import PostGrid
import UIKit

/// The media page's actions, at the author line's end (#3044, the
/// default since #3060): ♥ ☆ ↗, each with its count under it.
///
/// ```
///   (◉)  Bruno Costa        ♥     ☆     ↗
///     ⊕  Follows you       309   40    716
/// ```
///
/// - **The screen's right half, with the sound's cover** (the owner,
///   2026-12-20 and 2026-12-24, #3157): the host gives the group its width
///   (`SnapAuthorLineView.setActions`), the three slots share it equally, and
///   **the same gap shows between ♥, ☆, ↗ and the cover**.
/// - **The order** (the owner, 2026-12-21): the heart first, by the name,
///   then the star, then share. 💬 is not here: it is the
///   toolbar's read item (#3090, `SnapPageToolbar`).
/// - **24 pt icons** in slots never narrower than a 44 pt target; two
///   targets may overlap, and the slot whose centre is nearer takes the touch.
/// - **The icons are over media** (#2777, #3282): filled at rest too, in one
///   white that lets a little of the picture through (`restInk`); on, the like's
///   pink and the saved gold.
/// - **The viewer's reactions stand in the ♥'s place** (#3216,
///   `ViewerReactionsView`), a line wider than it when there are two or three;
///   its count is everyone's.
/// - **VoiceOver** reads ♥ ☆ ↗, after the author and Follow; with one like
///   per viewer (#3084, `likeReadsAsToggle`), ♥ is "Like", a toggle,
///   selected when liked.
/// - **The ♥'s long press** is the reaction rail (#3077, `onLikeHold`): no
///   stake menu since #3076; VoiceOver offers it as "Choose a reaction". The rail's ❤️
///   is this ♥: its tap is this one's (`like()`).
final class SnapAuthorLineActions: UIView {
    enum Action: Int, CaseIterable {
        case like, save, share
    }

    /// The icon's square, and the least gap between two.
    static let iconSide: CGFloat = 24
    static let gap: CGFloat = 14
    /// The three slots at their narrowest (a 320 pt screen, #3157).
    static var leastWidth: CGFloat { CGFloat(Action.allCases.count) * (iconSide + gap) }
    /// The glyph's point size in its square.
    static let glyphConfiguration = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
    /// The icons at rest (the owner, 2026-12-31, #3282), still or moving.
    static let restInk = UIColor(white: 1, alpha: 0.85)
    /// A count under its icon: 11 pt semibold, 2 pt under the icon.
    static let countFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
    static let countGap: CGFloat = 2
    static var countHeight: CGFloat { ceil(countFont.lineHeight) }
    /// Icon, gap and count; what is seen of it is the author's face's height.
    static var blockHeight: CGFloat { iconSide + countGap + countHeight }
    /// The glyph's ink in its square: the heart's, 22 pt of the 24.
    static let iconInk: CGFloat = 22
    /// How wide an icon is seen: the heart's and the star's; share's is 24.
    static let iconInkWidth: CGFloat = 26
    /// THE BLOCK'S CENTRE BY WHAT IS SEEN (#3151), from its top: from the
    /// icon's ink down to the digits' foot — a digit has nothing under its
    /// baseline, so the block's own middle sits about 1 pt too low, and the
    /// icon read higher than the face.
    static var visibleCentre: CGFloat {
        let top = (iconSide - iconInk) / 2
        let baseline = (countHeight - countFont.lineHeight) / 2 + countFont.ascender
        return (top + iconSide + countGap + baseline) / 2
    }
    /// Between a line of reactions and the star, at least.
    static let reactionsClearance: CGFloat = 4
    /// The smallest a tap's target is, each way.
    static let minimumTarget: CGFloat = 44

    /// An icon's tap. The heart's long press opens no stake menu since
    /// #3076 (the like-points leave it, for now).
    var onAction: ((Action) -> Void)?
    /// The heart's long press (#3077): the reaction rail, nil for none —
    /// recognised after `AppControl.Metrics.holdDuration`, with `held`; it
    /// takes the finger, so the lift is no like.
    var onLikeHold: (() -> Void)? {
        didSet {
            likeHold.isEnabled = onLikeHold != nil
            updateAccessibility()
        }
    }
    private lazy var likeHold: UILongPressGestureRecognizer = {
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(likeHeld(_:)))
        hold.minimumPressDuration = AppControl.Metrics.holdDuration
        hold.isEnabled = false
        return hold
    }()

    private(set) var buttons: [Action: UIButton] = [:]
    private var countLabels: [Action: UILabel] = [:]
    private var counts: [Action: Int] = [:]
    private var isLiked = false
    private var isSaved = false
    private var othersSaves = 0
    /// What the viewer has given the post (#3216). Nil: a like is a like.
    private var given: ViewerReactions?
    /// Their emotes, over the ♥'s square. Nil for the ♥ itself.
    private(set) var reactionsView: ViewerReactionsView?
    /// ♥ and ☆ play their passage when tapped (#3179): each made by its first tap.
    private(set) var icons: [Action: AnimatedButtonIcon] = [:]
    /// The post the actions are of: another one never sees the last's motion.
    var subject: PostID? {
        didSet {
            guard subject != oldValue else { return }
            icons[.like]?.show(isOn: isLiked, of: subject)
            icons[.save]?.show(isOn: isSaved, of: subject)
        }
    }
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    /// ♥ is the viewer's one like, given and taken back by its tap (#3084):
    /// VoiceOver reads it as a toggle, and its tap plays no tick of its own —
    /// the stake session plays the like's haptic, or the take-back's lighter
    /// one (the owner, 2026-12-22).
    var likeReadsAsToggle = ReactionToggle.isOn {
        didSet { updateAccessibility() }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.author-actions"
        for action in Action.allCases {
            let button = UIButton(type: .custom)
            var face = UIButton.Configuration.plain()
            face.baseForegroundColor = Self.restInk
            face.contentInsets = .zero
            button.configuration = face
            button.accessibilityIdentifier = "feed.snap.author-actions.\(action)"
            button.addAction(UIAction { [weak self] _ in self?.tapped(action) }, for: .primaryActionTriggered)
            if action == .like {
                button.addGestureRecognizer(likeHold)
                // The hold's haptic, warm ahead of it.
                button.addAction(UIAction { [weak self] _ in
                    if self?.onLikeHold != nil { Haptics.prepare(.held) }
                }, for: .touchDown)
            }
            buttons[action] = button
            addSubview(button)
            let label = UILabel()
            label.font = Self.countFont
            label.textColor = UIColor(white: 1, alpha: 0.7)
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            countLabels[action] = label
            addSubview(label)
        }
        applyGlyphs()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The host gives the width; the height is a
    /// target's.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: max(Self.minimumTarget, Self.blockHeight))
    }

    // MARK: - State

    func setLiked(_ liked: Bool) {
        guard liked != isLiked else { return }
        isLiked = liked
        guard reactionsView == nil else { return applyGlyph(.like, animated: false) }
        let moves = icons[.like]?.show(isOn: liked, of: subject) == true
        applyGlyph(.like, animated: !moves)
    }

    /// What the viewer has given the post, in the ♥'s place: their emotes, or
    /// its own two faces for nothing and for ❤️ once.
    func setReactions(_ given: ViewerReactions?, animated: Bool) {
        guard given != self.given else { return }
        self.given = given
        if let given, ViewerReactionsView.standsIn(for: given) {
            let view = reactionsView ?? ViewerReactionsView(layout: .mediaPage)
            if reactionsView == nil {
                icons[.like]?.stop()
                buttons[.like]?.addSubview(view)
                reactionsView = view
            }
            view.reducesMotion = reducesMotion
            view.room = reactionsRoom
            view.show(given, animated: animated && window != nil)
            isLiked = true
            placeReactions()
            applyGlyph(.like, animated: false)
        } else if let view = reactionsView {
            view.removeFromSuperview()
            reactionsView = nil
            isLiked = given?.isEmpty == false
            applyGlyph(.like, animated: false)
        } else {
            updateAccessibility()
        }
    }

    private func placeReactions() {
        guard let view = reactionsView, let button = buttons[.like] else { return }
        view.room = reactionsRoom
        view.center = CGPoint(x: button.bounds.midX, y: button.bounds.midY)
    }

    /// What the reactions may take across, centred on the ♥: up to the star.
    private var reactionsRoom: CGFloat {
        2 * (slotPitch - Self.iconInkWidth / 2 - Self.reactionsClearance)
    }

    /// ☆ and ↗ as far as they show while the reaction rail is up (#3216); the ♥
    /// and its total stay whole, they show what is given.
    func dimBesideTheHeart(_ opacity: CGFloat) {
        for action in Action.allCases where action != .like {
            buttons[action]?.alpha = opacity
            countLabels[action]?.alpha = opacity
        }
    }

    func setSaved(_ saved: Bool) {
        guard saved != isSaved else { return }
        isSaved = saved
        setCount(othersSaves + (saved ? 1 : 0), for: .save)
        let moves = icons[.save]?.show(isOn: saved, of: subject) == true
        applyGlyph(.save, animated: !moves)
    }

    /// ☆'s count without the viewer's save, which `setSaved` adds (#3253).
    func setOthersSaves(_ count: Int) {
        othersSaves = count
        setCount(count + (isSaved ? 1 : 0), for: .save)
    }

    /// `action`'s count, compact (12, 340, 1.2K), none at 0 or nil.
    func setCount(_ count: Int?, for action: Action) {
        counts[action] = count.map { max(0, $0) }
        guard let label = countLabels[action] else { return }
        let value = counts[action] ?? 0
        label.text = value > 0 ? CountFormatter.compactString(for: value) : nil
        updateAccessibility()
    }

    func count(for action: Action) -> Int? { counts[action] }

    // MARK: - Layout

    /// A slot's width: the group's width shared by the three, never under an
    /// icon's own pitch.
    private var slotPitch: CGFloat {
        max(Self.iconSide + Self.gap, bounds.width / CGFloat(Action.allCases.count))
    }

    /// An icon's centre: the middle of its third.
    func restCentre(of action: Action) -> CGFloat {
        CGFloat(action.rawValue) * slotPitch + slotPitch / 2
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let pitch = slotPitch
        let iconY = (bounds.midY - Self.visibleCentre).rounded()
        for action in Action.allCases {
            guard let button = buttons[action], let label = countLabels[action] else { continue }
            let centre = restCentre(of: action)
            // The slot's width, tall enough to take a tap on the count too,
            // and never under a target's 44 pt.
            button.bounds = CGRect(
                x: 0, y: 0, width: max(pitch, Self.minimumTarget),
                height: max(Self.blockHeight + Self.gap, Self.minimumTarget)
            )
            button.center = CGPoint(x: centre, y: iconY + Self.iconSide / 2)
            label.frame = CGRect(
                x: centre - pitch / 2, y: iconY + Self.iconSide + Self.countGap, width: pitch, height: Self.countHeight
            )
        }
        placeReactions()
        updateAccessibility()
    }

    /// Only the icons take touches: two 44 pt targets may overlap, and the
    /// slot whose centre is nearer takes the touch.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit is UIButton else { return hit === self ? nil : hit }
        let nearest = buttons.values
            .filter { $0.frame.contains(point) }
            .min { abs($0.center.x - point.x) < abs($1.center.x - point.x) }
        return nearest ?? hit
    }

    /// A target reaches past the group's height.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event) || buttons.values.contains { $0.frame.contains(point) }
    }

    // MARK: - Glyphs

    private func applyGlyphs() {
        for action in Action.allCases { applyGlyph(action, animated: false) }
    }

    /// An icon's two faces: one shape (`SymbolRole.overMedia`), the state in its
    /// colour.
    private func applyGlyph(_ action: Action, animated: Bool) {
        guard let button = buttons[action], var face = button.configuration else { return }
        // ⚠️ NO REPLACE INTO A COLOURED FACE (the rail's rule, #1182): the
        // replace draws the incoming symbol in the ink, so the liked pink and
        // the saved gold swap in at once; going back to the outline replaces.
        let coloured = (action == .like && isLiked) || (action == .save && isSaved)
        face.symbolContentTransition = animated && !coloured && !reducesMotion()
            ? UISymbolContentTransition(.replace) : nil
        face.image = action == .like && reactionsView != nil
            ? nil : Self.image(for: action, liked: isLiked, saved: isSaved)
        button.configuration = face
        updateAccessibility()
    }

    /// The viewer's tap.
    private func playIcon(of action: Action) {
        let (symbol, colour, isOn): (AnimatedIcon.Symbol, UIColor, Bool)
        switch action {
        // The viewer's emotes are no ♥ to animate (#3216).
        case .like where reactionsView != nil: return
        case .like: (symbol, colour, isOn) = (.heart, LikesSymbol.tint, isLiked)
        case .save: (symbol, colour, isOn) = (.star, SaveStar.tint, isSaved)
        default: return
        }
        guard let button = buttons[action] else { return }
        let icon = icons[action] ?? AnimatedButtonIcon(
            symbol, role: .overMedia, on: button, configuration: Self.glyphConfiguration,
            restInk: Self.restInk, onInk: colour
        )
        icons[action] = icon
        // What it shows now, still: the tap starts from there.
        icon.show(isOn: isOn, of: subject)
        icon.tapped()
    }

    static func image(
        for action: Action, liked: Bool, saved: Bool, _ configuration: UIImage.SymbolConfiguration = glyphConfiguration
    ) -> UIImage? {
        switch action {
        case .like: LikesSymbol.likeImage(staked: liked, overMedia: true, configuration)
        case .save: SaveStar.image(saved: saved, overMedia: true, configuration)
        case .share: AppSymbol.send.image(role: .overMedia, configuration)
        }
    }

    private func tapped(_ action: Action) {
        if !(action == .like && likeReadsAsToggle) { Haptics.play(.tick) }
        playIcon(of: action)
        onAction?(action)
    }

    /// The ♥'s tap, as a finger's: the page's like with its tick — the
    /// reaction rail's ❤️ (#3077, the owner: the same heart).
    func like() {
        buttons[.like]?.sendActions(for: .primaryActionTriggered)
    }

    @objc private func likeHeld(_ hold: UILongPressGestureRecognizer) {
        guard hold.state == .began, let onLikeHold else { return }
        // The finger is taken: no pressed face left under the rail.
        buttons[.like]?.isHighlighted = false
        Haptics.play(.held)
        onLikeHold()
    }

    /// The heart's square, what the reaction rail opens on (#3215).
    var likeGlyphRect: CGRect {
        let top = (bounds.midY - Self.visibleCentre).rounded()
        return CGRect(
            x: restCentre(of: .like) - Self.iconSide / 2, y: top, width: Self.iconSide, height: Self.iconSide
        )
    }

    /// The heart, or the viewer's reactions in its place, and its count: what the
    /// rail's bubble comes out of (#3216).
    var likeRect: CGRect {
        let square = likeGlyphRect
        let label = countLabels[.like]
        let icon = reactionsView.map { $0.convert($0.bounds, to: self) } ?? square.insetBy(dx: -2, dy: 0)
        let width = max(icon.width, label?.intrinsicContentSize.width ?? 0).rounded(.up)
        let foot = label?.text == nil ? square.maxY : label?.frame.maxY ?? square.maxY
        let top = min(square.minY, icon.minY)
        return CGRect(x: square.midX - width / 2, y: top, width: width, height: foot - top)
    }

    /// How much of them shows.
    var likeOpacity: CGFloat {
        get { buttons[.like]?.alpha ?? 1 }
        set {
            buttons[.like]?.alpha = newValue
            countLabels[.like]?.alpha = newValue
        }
    }

    /// The heart's hold: its finger, still down once the rail opened, drags
    /// the full panel open (#3078).
    var likeHoldFinger: UIGestureRecognizer { likeHold }

    // MARK: - Accessibility

    /// ♥ ☆ ↗, each read with its count.
    private(set) lazy var actionElements: [ActionElement] = Action.allCases.map { action in
        ActionElement(accessibilityContainer: self, action: action) { [weak self] in self?.tapped(action) }
    }

    private func updateAccessibility() {
        let target = max(Self.iconSide + Self.gap, Self.minimumTarget)
        let height = max(Self.blockHeight, Self.minimumTarget)
        for element in actionElements {
            let action = element.action
            let toggles = action == .like && likeReadsAsToggle
            let reacts = action == .like ? given : nil
            element.accessibilityLabel = reacts != nil
                ? "React" : toggles ? "Like" : Self.label(for: action, liked: isLiked, saved: isSaved)
            element.accessibilityTraits = toggles && isLiked ? [.button, .selected] : .button
            element.accessibilityValue = reacts.map { $0.spoken(total: counts[action]) }
                ?? counts[action].flatMap { $0 > 0 ? CountFormatter.compactString(for: $0) : nil }
            element.accessibilityFrameInContainerSpace = CGRect(
                x: restCentre(of: action) - target / 2, y: (bounds.midY - height / 2).rounded(),
                width: target, height: height
            )
            // The long press, for VoiceOver (#3077).
            element.accessibilityCustomActions = action == .like ? onLikeHold.map { hold in
                [UIAccessibilityCustomAction(name: ViewerReactions.railActionName) { _ in
                    hold()
                    return true
                }]
            } : nil
        }
        accessibilityElements = actionElements
    }

    static func label(for action: Action, liked: Bool, saved: Bool) -> String {
        switch action {
        case .like: liked ? "Liked" : "Like"
        case .save: saved ? "Saved" : "Save"
        case .share: "Share"
        }
    }

    final class ActionElement: UIAccessibilityElement {
        let action: Action
        private let activate: () -> Void

        init(accessibilityContainer container: Any, action: Action, activate: @escaping () -> Void) {
            self.action = action
            self.activate = activate
            super.init(accessibilityContainer: container)
            accessibilityTraits = .button
        }

        override func accessibilityActivate() -> Bool {
            activate()
            return true
        }
    }

    #if DEBUG
    func debugButton(_ action: Action) -> UIButton? { buttons[action] }
    /// The heart's hold. Tests.
    var debugLikeHold: UILongPressGestureRecognizer { likeHold }
    #endif
}
