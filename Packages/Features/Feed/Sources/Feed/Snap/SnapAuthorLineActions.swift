import CoreModels
import DesignSystem
import ThreadKit
import UIKit

/// The media page's actions, on the author line after Follow (#3044, the
/// default since #3060): ♥ ☆ ↗, each with its count under it.
///
/// ```
///   (◉) Bruno Co…  ( Follow )   ♥     ☆     ↗
///       Follows y…              309   40    716
/// ```
///
/// - **The screen's right half** (the owner, 2026-12-20 and 2026-12-21):
///   the host gives the group that half, edge to edge
///   (`SnapAuthorLineView.setActions`); the three slots share it equally, so
///   the icons are evenly spread and the star stands on the half's axis.
/// - **The order** (the owner, 2026-12-21): the heart first, by the name,
///   then the star, then share. 💬 is not here: the page's comment row is
///   (#3056, `SnapFooterCommentBar`).
/// - **24 pt icons** in slots never narrower than a 44 pt target; two
///   targets may overlap, and the slot whose centre is nearer takes the touch.
/// - **The icons are controls** (#2777, role 1): outline at rest, filled when
///   on — the like's pink, the saved gold.
/// - **VoiceOver** reads ♥ ☆ ↗, after the author and Follow.
final class SnapAuthorLineActions: UIView {
    enum Action: Int, CaseIterable {
        case like, save, share
    }

    /// The icon's square, and the least gap between two.
    static let iconSide: CGFloat = 24
    static let gap: CGFloat = 14
    /// The glyph's point size in its square.
    static let glyphConfiguration = UIImage.SymbolConfiguration(pointSize: 19, weight: .semibold)
    /// A count under its icon: 11 pt semibold, 2 pt under the icon.
    static let countFont = UIFont.systemFont(ofSize: 11, weight: .semibold)
    static let countGap: CGFloat = 2
    static var countHeight: CGFloat { ceil(countFont.lineHeight) }
    /// Icon, gap and count.
    static var blockHeight: CGFloat { iconSide + countGap + countHeight }
    /// The smallest a tap's target is, each way.
    static let minimumTarget: CGFloat = 44

    /// An icon's tap; the heart's long press is the stake menu (`likeMenu`).
    var onAction: ((Action) -> Void)?
    var likeMenu: (() -> [UIMenuElement])?

    private(set) var buttons: [Action: UIButton] = [:]
    private var countLabels: [Action: UILabel] = [:]
    private var counts: [Action: Int] = [:]
    private var isLiked = false
    private var isSaved = false
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.author-actions"
        for action in Action.allCases {
            let button = action == .like ? makeLikeButton() : UIButton(type: .custom)
            var face = UIButton.Configuration.plain()
            face.baseForegroundColor = .white
            face.contentInsets = .zero
            button.configuration = face
            button.accessibilityIdentifier = "feed.snap.author-actions.\(action)"
            button.addAction(UIAction { [weak self] _ in self?.tapped(action) }, for: .primaryActionTriggered)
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

    /// The host gives the width (the screen's right half); the height is a
    /// target's.
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: max(Self.minimumTarget, Self.blockHeight))
    }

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
        let iconY = (bounds.midY - Self.blockHeight / 2).rounded()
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

    private func makeLikeButton() -> UIButton {
        // The like pill's own long press (`StakeMenuButton`: a member's
        // stake menu, a guest's nothing), its tap the page's like.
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
        face.image = Self.image(for: action, liked: isLiked, saved: isSaved)
        button.configuration = face
        updateAccessibility()
    }

    static func image(
        for action: Action, liked: Bool, saved: Bool, _ configuration: UIImage.SymbolConfiguration = glyphConfiguration
    ) -> UIImage? {
        switch action {
        case .like: LikesSymbol.likeImage(staked: liked, configuration)
        case .save: SaveStar.image(saved: saved, configuration)
        case .share: UIImage.symbol(named: PostActionSymbol.share, configuration: configuration)
        }
    }

    private func tapped(_ action: Action) {
        Haptics.play(.tick)
        onAction?(action)
    }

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
            element.accessibilityLabel = Self.label(for: action, liked: isLiked, saved: isSaved)
            element.accessibilityValue = counts[action].flatMap { $0 > 0 ? CountFormatter.compactString(for: $0) : nil }
            element.accessibilityFrameInContainerSpace = CGRect(
                x: restCentre(of: action) - target / 2, y: (bounds.midY - height / 2).rounded(),
                width: target, height: height
            )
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
    #endif
}
