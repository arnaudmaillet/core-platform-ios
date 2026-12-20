import CoreModels
import DesignSystem
import ThreadKit
import UIKit

/// The media page's bottom bar (#2779, the owner's default since 2026-12-07): four
/// icons, each with its count, then a fixed separator, then the emote strip.
///
/// ```
///   at rest   [ ↗   ☆   💬   ♥ ] │ 😆  🔥  👏  …→
///               87  1.2K  340  12K │ 340 210  96
///   notch 1   [ ☆   💬   ♥ ]     │ …
///   notch 2   [ 💬   ♥ ]         │ …
///   notch 3   [ 💬 ]             │ … free scroll …
/// ```
///
/// - **The order is the thumb's** (the owner, 2026-12-07): the bar sits
///   bottom left, where a right thumb reaches the slot by the separator best
///   and the screen's edge worst. The most used action stands by the
///   separator, the least used at the edge: ♥, then 💬, ↗, ☆.
/// - **The fold is the strip's scroll** (`SnapPageFooterView`): the first
///   `foldDistance` of the strip's offset folds the icons, one `pitch` each —
///   the least used first: share, then the star, then the heart; 💬 always
///   stays. The strip's
///   emotes move by the same distance, so they stay against the separator.
///   Past it, the emotes scroll freely. Coming back, the emotes return to
///   their start, then the icons unfold: one offset drives both.
/// - **One into the next, under the finger**: the icon leaving shrinks (to
///   `foldedScale`) and fades out, its count fading first; the others close
///   the gap. Left of 💬 (↗, ☆), an icon stays in place and the others come
///   over it (the owner, on the device, 2026-12-07); right of it, ♥ slides
///   under 💬. Reduce Motion: a crossfade in place, nothing slides or shrinks.
/// - **The notches** (`notches`): where the strip may rest inside the fold
///   (`SnapFooterEmoteStrip.snapTarget`), a tick at each one crossed.
/// - **The icons are controls on the black bar** (#2777, role 1): outline at
///   rest, filled when on — the like's pink, the saved gold.
/// - **VoiceOver** reads ↗ ☆ 💬 ♥, as shown, folded or not, before the emotes.
/// - **Beside Follow** (#3044, `-media-actions-beside-follow`): the same four
///   on the author line, no separator and no fold, in the RIGHT HALF of the
///   line, the slots sharing it equally (the owner, 2026-12-20: « réserver la
///   moitié de l'écran en largeur et répartir équitablement les icônes »):
///   24 pt icons (`Metrics.authorLine`), each slot a quarter of the group,
///   never under a 44 pt target. The host gives the width
///   (`SnapAuthorLineView.Metrics.actionsShare`).
final class SnapFooterActionGroup: UIView {
    /// The group's sizes: the bottom bar's (#2779) or the author line's
    /// (#3044).
    struct Metrics: Equatable {
        /// The icon's square, and the gap between two: a slot is one `pitch`.
        var iconSide: CGFloat
        var gap: CGFloat
        /// The glyph's point size in its square.
        var glyphPointSize: CGFloat
        /// The bar's separator and fold (#2779); none beside Follow.
        var folds: Bool
        /// The actions shown: all four in the bar; beside Follow ↗ ☆ ♥, no 💬
        /// (the owner's trial, 2026-12-20).
        var shown: [Action] = Action.allCases
        /// Each count on its icon's line, to its right (beside Follow,
        /// 2026-12-20), instead of under it.
        var inlineCounts = false
        var pitch: CGFloat { iconSide + gap }
        /// Icon, gap and count.
        var blockHeight: CGFloat { iconSide + SnapFooterEmoteStrip.countGap + SnapFooterEmoteStrip.countHeight }
        var glyphConfiguration: UIImage.SymbolConfiguration {
            UIImage.SymbolConfiguration(pointSize: glyphPointSize, weight: .semibold)
        }

        /// The bottom bar's (#2779).
        @MainActor static let bar = Metrics(iconSide: SnapFooterEmoteStrip.iconSide, gap: Spacing.xl, glyphPointSize: 21, folds: true)
        /// Beside Follow (#3044): ↗ ☆ ♥, 24 pt icons, each count on its icon's
        /// line; the slots share the group's width equally, never under the
        /// widest count's (`inlineSlot`).
        static let authorLine = Metrics(
            iconSide: 24, gap: 14, glyphPointSize: 19, folds: false, shown: [.share, .save, .like], inlineCounts: true
        )
    }

    /// The smallest a tap's target is, each way (#3044: the slots beside
    /// Follow are narrower, their targets are not).
    static let minimumTarget: CGFloat = 44

    /// The sizes in use (`Metrics.bar` unless told).
    var metrics = Metrics.bar {
        didSet {
            guard metrics != oldValue else { return }
            if !metrics.folds { fold = 0 }
            separator.isHidden = !metrics.folds
            applyGlyphs()
            invalidateIntrinsicContentSize()
            setNeedsLayout()
        }
    }

    /// Beside Follow, the group is its four slots, as tall as a target; in
    /// the bar, the bar frames it.
    override var intrinsicContentSize: CGSize {
        guard !metrics.folds else { return super.intrinsicContentSize }
        // The host gives the width (half the line, #3044, at least
        // `minimumWidth`); the height is a target's.
        let block = metrics.inlineCounts ? metrics.iconSide : metrics.blockHeight
        return CGSize(width: UIView.noIntrinsicMetric, height: max(Self.minimumTarget, block))
    }

    /// Between an icon and its count on the icon's line.
    static let inlineCountGap: CGFloat = 6
    /// The least between a count and the next icon (seen at the worst case,
    /// 2026-12-20: "8888.8M" touched the next star).
    static let inlineSlotGap: CGFloat = 10

    /// ⚠️ THE WIDEST A COUNT CAN BE (the owner, 2026-12-20: « il faut que le
    /// nombre qui prend le plus de largeur passe, pire des cas »): what
    /// `CountFormatter.compactString` itself writes for every length up to a
    /// trillion, every digit repeated ("8.8K", "88.8M", "888B"…), measured in
    /// the count's font. Each slot keeps that room, so no count is ever cut
    /// and no icon moves when a count grows.
    static let worstCountWidth: CGFloat = {
        let font = SnapFooterEmoteStrip.countFont
        var widest: CGFloat = 0
        for length in 1...12 {
            for digit in 1...9 {
                let value = Int64(String(repeating: String(digit), count: length)) ?? 0
                let text = CountFormatter.compactString(for: value) as NSString
                widest = max(widest, ceil(text.size(withAttributes: [.font: font]).width))
            }
        }
        return widest
    }()

    /// An inline slot's content: the icon, the gap, the widest count.
    static func inlineContent(_ metrics: Metrics) -> CGFloat {
        metrics.iconSide + inlineCountGap + worstCountWidth
    }

    /// An inline slot's least width: its content and the room before the
    /// next icon.
    static func inlineSlot(_ metrics: Metrics) -> CGFloat {
        inlineContent(metrics) + inlineSlotGap
    }

    /// The least the group may be given beside Follow: its shown slots.
    var minimumWidth: CGFloat {
        metrics.inlineCounts ? CGFloat(metrics.shown.count) * Self.inlineSlot(metrics) : 0
    }

    /// A slot's width: the bar's pitch, or beside Follow a quarter of the
    /// group's width, never under the icons' own pitch.
    private var slotPitch: CGFloat {
        guard !metrics.folds, bounds.width > 0 else { return metrics.pitch }
        return max(metrics.pitch, bounds.width / CGFloat(Action.allCases.count))
    }

    enum Action: Int, CaseIterable {
        case share, save, comments, like
    }

    /// An icon's tap; the heart's long press is the stake menu (`likeMenu`).
    var onAction: ((Action) -> Void)?
    var likeMenu: (() -> [UIMenuElement])?

    /// An icon's side, the emotes', and the gap between two icons: wider
    /// than the emotes' (the owner, on the device, 2026-12-07: 16 read
    /// cramped). An icon's slot is one `pitch`, a notch of the fold.
    static let iconSide = Metrics.bar.iconSide
    static let gap: CGFloat = Metrics.bar.gap
    static var pitch: CGFloat { iconSide + gap }
    /// From the separator to the first emote: room for the strip's leading
    /// fade (`SnapFooterEmoteStrip.fadeLength`) and the widest count's
    /// overhang past its emote, so a resting count is never dissolved (it
    /// was, 8 pt from the separator: the owner, 2026-12-07).
    static let emotesGap: CGFloat = Spacing.xl
    /// The glyph's size inside the icon's square.
    static let glyphConfiguration = Metrics.bar.glyphConfiguration
    /// What a leaving icon shrinks to before it is gone.
    static let foldedScale: CGFloat = 0.6
    /// The order the icons leave in: the heart, the star, then share.
    static let leaving: [Action] = [.share, .save, .like]
    /// How far the strip slides to fold every icon but 💬.
    static var foldDistance: CGFloat { CGFloat(leaving.count) * pitch }
    /// The strip's rest offsets inside the fold: each fold state.
    static var notches: [CGFloat] { (0...leaving.count).map { CGFloat($0) * pitch } }
    /// The separator: a hairline, as tall as an icon, between the icons and
    /// the emotes: a `gap` after the icons, `emotesGap` before the emotes.
    static let separatorWidth: CGFloat = 1

    private(set) var buttons: [Action: UIButton] = [:]
    private var countLabels: [Action: UILabel] = [:]
    private var counts: [Action: Int] = [:]
    private let separator = UIView()
    private var isLiked = false
    private var isSaved = false
    /// The fold, in icons: 0 at rest, `leaving.count` folded to 💬.
    private(set) var fold: CGFloat = 0
    /// Where the first icon starts (the caption's leading edge) and the row's
    /// centre line, in this view's coordinates.
    var leading: CGFloat = Spacing.lg { didSet { if leading != oldValue { setNeedsLayout() } } }
    var centerY: CGFloat = 0 { didSet { if centerY != oldValue { setNeedsLayout() } } }
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.footer-actions"
        for action in Action.allCases {
            let button = action == .like ? makeLikeButton() : UIButton(type: .custom)
            var face = UIButton.Configuration.plain()
            face.baseForegroundColor = .white
            face.contentInsets = .zero
            button.configuration = face
            button.accessibilityIdentifier = "feed.snap.footer-actions.\(action)"
            button.addAction(UIAction { [weak self] _ in self?.tapped(action) }, for: .primaryActionTriggered)
            buttons[action] = button
            let label = UILabel()
            label.font = SnapFooterEmoteStrip.countFont
            label.textColor = UIColor(white: 1, alpha: 0.7)
            label.textAlignment = .center
            label.isUserInteractionEnabled = false
            countLabels[action] = label
        }
        // 💬 over the others: a leaving icon slides under it.
        for action in [Action.share, .save, .like, .comments] {
            if let button = buttons[action] { addSubview(button) }
        }
        for action in Action.allCases { if let label = countLabels[action] { addSubview(label) } }
        separator.backgroundColor = UIColor(white: 1, alpha: 0.28)
        separator.isUserInteractionEnabled = false
        addSubview(separator)
        applyGlyphs()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - State

    func setLiked(_ liked: Bool) {
        guard liked != isLiked else { return }
        isLiked = liked
        applyGlyph(.like, animated: true)
    }

    func setSaved(_ saved: Bool) {
        guard saved != isSaved else { return }
        isSaved = saved
        applyGlyph(.save, animated: true)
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

    /// The fold for the strip's `offset`: 0…`leaving.count` icons.
    static func fold(forOffset offset: CGFloat) -> CGFloat {
        min(max(offset / pitch, 0), CGFloat(leaving.count))
    }

    /// The icons shown at `fold` once at rest on a notch.
    static func shown(atFold fold: CGFloat) -> [Action] {
        let gone = Int(fold.rounded(.down))
        return Action.allCases.filter { action in
            guard let index = leaving.firstIndex(of: action) else { return true }
            return index >= gone
        }
    }

    /// Follows the strip's offset (every frame it moves); beside Follow,
    /// nothing folds.
    func setFold(forOffset offset: CGFloat) {
        let fold = metrics.folds ? Self.fold(forOffset: offset) : 0
        guard fold != self.fold else { return }
        self.fold = fold
        setNeedsLayout()
        layoutIfNeeded()
    }

    /// How far the `index`th leaving icon has gone: 0 there, 1 gone.
    private func progress(of action: Action) -> CGFloat {
        guard let index = Self.leaving.firstIndex(of: action) else { return 0 }
        return min(max(fold - CGFloat(index), 0), 1)
    }

    /// The group's width at the current fold: its icons' slots.
    var currentWidth: CGFloat { CGFloat(Action.allCases.count) * metrics.pitch - fold * metrics.pitch }

    /// How far the separator has closed in on the icons: none at rest (a
    /// `gap` after ♥), `gap − leading` folded, so 💬 alone stands centred
    /// between the screen's edge and the separator (the owner, on the
    /// device, 2026-12-07). Grows with the fold, as the finger moves.
    var separatorShift: CGFloat {
        max(0, metrics.gap - leading) * fold / CGFloat(Self.leaving.count)
    }

    /// The separator's centre at the current fold, in this view: a `gap`
    /// after the last icon shown at rest, `leading` once folded.
    var separatorX: CGFloat { leading + currentWidth - separatorShift }

    /// Where the first emote starts, `emotesGap` past the separator at every
    /// fold: the strip's leading inset (`SnapFooterEmoteStrip.leadingInset`),
    /// which follows the separator's shift.
    var emotesLeadingInset: CGFloat {
        leading + CGFloat(Action.allCases.count) * metrics.pitch + Self.emotesGap - separatorShift
    }

    // MARK: - Layout

    /// Where the first slot's icon starts and the row's centre line: the
    /// host's in the bar, the group's own beside Follow.
    private var layoutLeading: CGFloat { metrics.folds ? leading : metrics.gap / 2 }
    /// Where the first slot starts: the bar's, or beside Follow the group's
    /// leading edge.
    private var slotOrigin: CGFloat { metrics.folds ? layoutLeading - metrics.gap / 2 : 0 }
    private var layoutCenterY: CGFloat { metrics.folds ? centerY : bounds.midY }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !metrics.inlineCounts else { return layoutInline() }
        for button in buttons.values where button.contentHorizontalAlignment != .center {
            button.contentHorizontalAlignment = .center
            button.configuration?.contentInsets = .zero
        }
        for (action, label) in countLabels {
            label.textAlignment = .center
            label.isHidden = false
            buttons[action]?.isHidden = false
        }
        let side = metrics.iconSide
        let pitch = slotPitch
        let block = metrics.blockHeight
        let iconY = (layoutCenterY - block / 2).rounded()
        var x = slotOrigin
        var slots: [Action: CGFloat] = [:]
        for action in Action.allCases {
            slots[action] = x
            x += pitch * (1 - progress(of: action))
        }
        let commentCentre = (slots[.comments] ?? 0) + pitch / 2
        let still = reducesMotion()
        for action in Action.allCases {
            guard let button = buttons[action], let label = countLabels[action] else { continue }
            let t = progress(of: action)
            let ownCentre = (slots[action] ?? 0) + pitch / 2
            // Reduce Motion: the icon fades where it stood at rest. Left of
            // 💬, an icon shrinks and fades where its slot stands while the
            // others come over it (the owner, on the device, 2026-12-07);
            // right of 💬, ♥ slides under it.
            let restCentre = restCentre(of: action)
            let leftOfComments = action.rawValue < Action.comments.rawValue
            let centre = still ? restCentre
                : leftOfComments ? ownCentre : ownCentre + (commentCentre - ownCentre) * t
            let scale = still ? 1 : 1 - (1 - Self.foldedScale) * t
            // The slot's width, tall enough to take a tap on the count too,
            // and never under a target's 44 pt (#3044).
            button.bounds = CGRect(
                x: 0, y: 0, width: max(pitch, Self.minimumTarget), height: max(block + metrics.gap, Self.minimumTarget)
            )
            button.center = CGPoint(x: centre, y: iconY + side / 2)
            button.transform = CGAffineTransform(scaleX: scale, y: scale)
            button.alpha = 1 - t
            button.isUserInteractionEnabled = t < 0.5
            label.frame = CGRect(
                x: centre - pitch / 2, y: iconY + side + SnapFooterEmoteStrip.countGap,
                width: pitch, height: SnapFooterEmoteStrip.countHeight
            )
            label.alpha = max(0, 1 - 2 * t)
        }
        separator.frame = CGRect(
            x: (separatorX - Self.separatorWidth / 2).rounded(), y: iconY,
            width: Self.separatorWidth, height: side
        )
        updateAccessibility()
    }

    /// An icon's centre at rest, in this group's sizes (inline: its slot's).
    func restCentre(of action: Action) -> CGFloat {
        if metrics.inlineCounts, let index = metrics.shown.firstIndex(of: action) {
            return CGFloat(index) * inlinePitch + inlinePitch / 2
        }
        return slotOrigin + CGFloat(action.rawValue) * slotPitch + slotPitch / 2
    }

    /// An inline slot: the group's width shared by its shown actions, never
    /// under the widest count's room.
    private var inlinePitch: CGFloat {
        max(bounds.width / CGFloat(max(metrics.shown.count, 1)), Self.inlineSlot(metrics))
    }

    /// Beside Follow: each shown action a slot of the group's width, its icon
    /// then its count on one line, the pair where the widest count would
    /// centre it — so the icons stand still whatever the counts say. The
    /// whole slot is the target. An action not shown is hidden.
    private func layoutInline() {
        let pitch = inlinePitch
        let content = Self.inlineContent(metrics)
        let side = metrics.iconSide
        let height = max(Self.minimumTarget, side)
        for action in Action.allCases {
            guard let button = buttons[action], let label = countLabels[action] else { continue }
            guard let index = metrics.shown.firstIndex(of: action) else {
                button.isHidden = true
                label.isHidden = true
                continue
            }
            button.isHidden = false
            label.isHidden = false
            let slotX = CGFloat(index) * pitch
            let lead = ((pitch - content) / 2).rounded()
            button.transform = .identity
            button.alpha = 1
            button.isUserInteractionEnabled = true
            button.frame = CGRect(x: slotX, y: (bounds.midY - height / 2).rounded(), width: pitch, height: height)
            if button.contentHorizontalAlignment != .leading || button.configuration?.contentInsets.leading != lead {
                button.contentHorizontalAlignment = .leading
                button.configuration?.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: lead, bottom: 0, trailing: 0)
            }
            label.textAlignment = .left
            label.alpha = 1
            label.frame = CGRect(
                x: slotX + lead + side + Self.inlineCountGap, y: (bounds.midY - SnapFooterEmoteStrip.countHeight / 2).rounded(),
                width: Self.worstCountWidth, height: SnapFooterEmoteStrip.countHeight
            )
        }
        separator.isHidden = true
        updateAccessibility()
    }

    /// An icon's centre at rest.
    static func restCentre(of action: Action, leading: CGFloat) -> CGFloat {
        leading - gap / 2 + CGFloat(action.rawValue) * pitch + pitch / 2
    }

    /// Only the icons take touches: beside Follow, two 44 pt targets
    /// overlap, and the slot whose centre is nearer takes the touch.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        guard hit is UIButton, !metrics.folds else { return hit === self || hit === separator ? nil : hit }
        let nearest = buttons.values
            .filter { $0.isUserInteractionEnabled && !$0.isHidden && $0.frame.contains(point) }
            .min { abs($0.center.x - point.x) < abs($1.center.x - point.x) }
        return nearest ?? hit
    }

    /// Beside Follow, a target reaches past the group's height.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        super.point(inside: point, with: event)
            || (!metrics.folds && buttons.values.contains { $0.isUserInteractionEnabled && $0.frame.contains(point) })
    }

    // MARK: - Glyphs

    private func makeLikeButton() -> UIButton {
        // The like pill's own long press (`StakeMenuButton`: a member's
        // stake menu, a guest's nothing), its tap the strip's like.
        let button = StakeMenuButton(type: .custom)
        button.showsMenuAsPrimaryAction = false
        button.menu = UIMenu(title: StakeMenu.title, children: [
            UIDeferredMenuElement.uncached { [weak self] completion in completion(self?.likeMenu?() ?? []) },
        ])
        return button
    }

    private func applyGlyphs() {
        for action in Action.allCases { applyGlyph(action, animated: false) }
    }

    /// The control's two faces (#2777, role 1): outline at rest, filled when
    /// on, with the symbol's replace between the two.
    private func applyGlyph(_ action: Action, animated: Bool) {
        guard let button = buttons[action], var face = button.configuration else { return }
        // ⚠️ NO REPLACE INTO A COLOURED FACE (the rail's rule, #1182): the
        // replace draws the incoming symbol in the ink, so the liked pink and
        // the saved gold swap in at once; going back to the outline replaces.
        let coloured = (action == .like && isLiked) || (action == .save && isSaved)
        face.symbolContentTransition = animated && !coloured && !reducesMotion()
            ? UISymbolContentTransition(.replace) : nil
        face.image = Self.image(for: action, liked: isLiked, saved: isSaved, metrics.glyphConfiguration)
        button.configuration = face
        updateAccessibility()
    }

    static func image(
        for action: Action, liked: Bool, saved: Bool, _ configuration: UIImage.SymbolConfiguration = glyphConfiguration
    ) -> UIImage? {
        switch action {
        case .like: LikesSymbol.likeImage(staked: liked, configuration)
        case .comments: AppSymbol.comment.image(configuration)
        case .save: SaveStar.image(saved: saved, configuration)
        case .share: UIImage.symbol(named: PostActionSymbol.share, configuration: configuration)
        }
    }

    private func tapped(_ action: Action) {
        Haptics.play(.tick)
        onAction?(action)
    }

    // MARK: - Accessibility

    /// ↗ ☆ 💬 ♥, folded or not: a folded icon stays an element, read in
    /// its place and activated as at rest.
    private(set) lazy var actionElements: [ActionElement] = Action.allCases.map { action in
        ActionElement(accessibilityContainer: self, action: action) { [weak self] in self?.tapped(action) }
    }

    /// The elements of the actions shown (beside Follow, no 💬).
    var shownActionElements: [ActionElement] { actionElements.filter { metrics.shown.contains($0.action) } }

    private func updateAccessibility() {
        for element in actionElements {
            let action = element.action
            element.accessibilityLabel = Self.label(for: action, liked: isLiked, saved: isSaved)
            element.accessibilityValue = counts[action].flatMap { $0 > 0 ? CountFormatter.compactString(for: $0) : nil }
            let target = metrics.inlineCounts ? inlinePitch : max(metrics.pitch, Self.minimumTarget)
            element.accessibilityFrameInContainerSpace = CGRect(
                x: restCentre(of: action) - target / 2,
                y: (layoutCenterY - max(metrics.blockHeight, Self.minimumTarget) / 2).rounded(),
                width: target, height: max(metrics.blockHeight, Self.minimumTarget)
            )
        }
        accessibilityElements = shownActionElements
    }

    static func label(for action: Action, liked: Bool, saved: Bool) -> String {
        switch action {
        case .like: liked ? "Liked" : "Like"
        case .comments: "Comments"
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
    /// The icons drawn now, at rest-visible alpha. Tests.
    var debugVisibleActions: [Action] {
        Action.allCases.filter { (buttons[$0]?.alpha ?? 0) > 0.5 }
    }

    func debugButton(_ action: Action) -> UIButton? { buttons[action] }
    /// An action's count label. Tests.
    func debugCountLabel(_ action: Action) -> UILabel? { countLabels[action] }
    #endif
}
