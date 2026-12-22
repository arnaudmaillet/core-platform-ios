import DesignSystem
import UIKit

/// The media page's comment row, at the bottom of the page where the
/// bottom bar stood (#3056, the default since #3060): two drops of the same
/// native Liquid Glass in one `UIGlassContainerEffect`.
///
/// ```
///   ( Add a comment…                        ) ( 💬→ 2 )   40 pt
///   ↑ the caption's leading edge     the author line's end ↑
/// ```
///
/// - **The field** reads "Add a comment…" alone (the item beside it wears
///   the comments' glyph) and takes the width left; its tap
///   is 💬's — the quick composer over the post (`onCompose`). It never takes
///   the keyboard itself.
/// - **The comments item**, trailing, hugs the open-comments glyph and the
///   post's compact count (none at 0, the glyph alone in a circle); its tap
///   opens the comments sheet (`onOpenComments`), as the top comment does.
/// - **Native glass, no tint**: the platform's own, as Follow's on the author
///   line. ⚠️ MADE ONCE IN A WINDOW: a glass made off screen contacts the
///   render server and stalls headless CI simulators (`AuthorFollowGlassButton`).
/// - **Targets**: each drop takes touches 44 pt tall; the field leaves the
///   screen's left edge to the back swipe.
/// - **VoiceOver**: "Add a comment" (button), then "Comments" (button, the
///   count as its value).
final class SnapFooterCommentBar: UIView {
    /// The row's sizes, in one place.
    enum Metrics {
        /// Each drop's height.
        static let height: CGFloat = 40
        /// Between the two drops: close enough that the container's glass
        /// reads them as two drops of one.
        static let gap: CGFloat = Spacing.sm
        /// From a drop's ends to its content.
        static let inset: CGFloat = 14
        static let glyphSize: CGFloat = 17
        /// Between the item's glyph and its count.
        static let countGap: CGFloat = Spacing.xs
        static let font = UIFont.systemFont(ofSize: 15, weight: .regular)
        static let countFont = UIFont.systemFont(ofSize: 15, weight: .semibold)
        static let text = "Add a comment…"
    }

    /// The field's tap: the quick composer over the post.
    var onCompose: (() -> Void)?
    /// The comments item's tap: the comments sheet.
    var onOpenComments: (() -> Void)?

    /// ⚠️ THE OPEN-COMMENTS GLYPH IS #3008's (`core.comment.open`, the
    /// owner's `commentaire-ouvrir`, the quick composer's View comments),
    /// whose case lands with that change: the comment glyph stands in until
    /// it does. Swap for `AppSymbol.commentOpen` then.
    static let openCommentsSymbol = AppSymbol(rawValue: "core.comment.open") ?? .comment

    private let container = UIVisualEffectView(effect: nil)
    let field = SnapFooterGlassDrop(leavesBackSwipeEdge: true)
    let commentsItem = SnapFooterGlassDrop(leavesBackSwipeEdge: false)
    /// The post's comment count, as drawn.
    private(set) var count = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.comment-bar"
        container.isUserInteractionEnabled = true
        addSubview(container)
        container.contentView.addSubview(field)
        container.contentView.addSubview(commentsItem)
        field.accessibilityIdentifier = "feed.snap.comment-field"
        field.accessibilityLabel = "Add a comment"
        field.setContent(glyph: nil, text: Metrics.text, font: Metrics.font, ink: UIColor(white: 1, alpha: 0.7))
        field.onTap = { [weak self] in self?.onCompose?() }
        commentsItem.accessibilityIdentifier = "feed.snap.comments-item"
        commentsItem.accessibilityLabel = "Comments"
        commentsItem.onTap = { [weak self] in self?.onOpenComments?() }
        setCount(nil)
        accessibilityElements = [field, commentsItem]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private static var glyphConfiguration: UIImage.SymbolConfiguration {
        UIImage.SymbolConfiguration(pointSize: Metrics.glyphSize, weight: .regular)
    }

    /// The post's comment count on the item: compact, none at 0 or nil.
    func setCount(_ count: Int?) {
        let value = count.map { max(0, $0) } ?? 0
        self.count = value
        let text = value > 0 ? CountFormatter.compactString(for: value) : nil
        commentsItem.setContent(
            glyph: Self.openCommentsSymbol.image(role: .control, Self.glyphConfiguration), text: text,
            font: Metrics.countFont, ink: .white
        )
        commentsItem.accessibilityValue = text.map { value == 1 ? "\($0) comment" : "\($0) comments" }
        setNeedsLayout()
    }

    /// The count as drawn, nil at 0. Tests.
    var countText: String? { commentsItem.text }

    /// The item's width: its content between the insets, never under a
    /// target's 44 pt (the glyph alone: a circle of the row's height).
    var commentsItemWidth: CGFloat {
        let content = commentsItem.text == nil ? Metrics.glyphSize
            : commentsItem.contentWidth(gap: Metrics.countGap, glyphSide: Metrics.glyphSize)
        let padded = commentsItem.text == nil ? Metrics.height : ceil(content + 2 * Metrics.inset)
        return max(padded, AppControl.Metrics.minimumHitSide)
    }

    /// The row's frame in its host: as tall as a target, the drops centred.
    static var frameHeight: CGFloat { max(Metrics.height, AppControl.Metrics.minimumHitSide) }

    override func layoutSubviews() {
        super.layoutSubviews()
        container.frame = bounds
        let y = ((bounds.height - Metrics.height) / 2).rounded()
        let itemWidth = commentsItemWidth
        commentsItem.frame = CGRect(x: bounds.width - itemWidth, y: y, width: itemWidth, height: Metrics.height)
        let fieldWidth = max(0, commentsItem.frame.minX - Metrics.gap)
        field.frame = CGRect(x: 0, y: y, width: fieldWidth, height: Metrics.height)
        field.layoutContent(alignment: .leading, inset: Metrics.inset, gap: 0, glyphSide: 0)
        commentsItem.layoutContent(
            alignment: .centred, inset: Metrics.inset, gap: Metrics.countGap, glyphSide: Metrics.glyphSize
        )
    }

    /// The glass, once in a window.
    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, container.effect == nil else { return }
        let containerEffect = UIGlassContainerEffect()
        containerEffect.spacing = Metrics.gap
        container.effect = containerEffect
        field.wearGlass()
        commentsItem.wearGlass()
    }

    /// Only the drops take touches; the gap and the rest fall through.
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self || hit === container || hit === container.contentView ? nil : hit
    }

    #if DEBUG
    /// Whether the glass is on (once in a window). Tests.
    var wearsGlass: Bool { container.effect != nil }
    #endif
}

/// One drop of the comment row's glass (`SnapFooterCommentBar`): a native
/// glass capsule, its glyph and words, its tap and its VoiceOver button.
final class SnapFooterGlassDrop: UIVisualEffectView {
    enum Alignment { case leading, centred }

    var onTap: (() -> Void)?
    private let glyph = UIImageView()
    private let label = UILabel()
    /// Touches leave the screen's left edge to the back swipe.
    private let leavesBackSwipeEdge: Bool

    init(leavesBackSwipeEdge: Bool) {
        self.leavesBackSwipeEdge = leavesBackSwipeEdge
        super.init(effect: nil)
        cornerConfiguration = .capsule()
        glyph.contentMode = .scaleAspectFit
        label.lineBreakMode = .byTruncatingTail
        for view in [glyph, label] as [UIView] {
            view.isUserInteractionEnabled = false
            view.isAccessibilityElement = false
            contentView.addSubview(view)
        }
        isAccessibilityElement = true
        accessibilityTraits = .button
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The platform's interactive glass, no tint.
    func wearGlass() {
        let glass = UIGlassEffect()
        glass.isInteractive = true
        effect = glass
    }

    /// The words it draws, nil for the glyph alone.
    var text: String? { label.text }

    func setContent(glyph image: UIImage?, text: String?, font: UIFont, ink: UIColor) {
        glyph.image = image
        glyph.tintColor = ink
        label.text = text
        label.font = font
        label.textColor = ink
        setNeedsLayout()
    }

    /// The glyph, the gap and the words (no gap without both).
    func contentWidth(gap: CGFloat, glyphSide: CGFloat) -> CGFloat {
        let side = glyph.image == nil ? 0 : glyphSide
        guard let text = label.text, let font = label.font else { return side }
        let words = ceil((text as NSString).size(withAttributes: [.font: font]).width)
        return side + (side > 0 ? gap : 0) + words
    }

    /// The glyph and the words on the drop's centre line: from the leading
    /// inset (the field), or centred together (the item).
    func layoutContent(alignment: Alignment, inset: CGFloat, gap: CGFloat, glyphSide: CGFloat) {
        let side = glyph.image == nil ? 0 : glyphSide
        let gap = side > 0 ? gap : 0
        let width = contentWidth(gap: gap, glyphSide: side)
        let start = alignment == .leading ? inset : ((bounds.width - width) / 2).rounded()
        glyph.frame = CGRect(x: start, y: (bounds.midY - side / 2).rounded(), width: side, height: side)
        guard let font = label.font, label.text != nil else { return label.frame = .zero }
        // The words' capitals centred on the line, as the glyph is.
        let x = glyph.frame.maxX + gap
        let top = bounds.midY + font.capHeight / 2 - font.ascender
        let end = alignment == .leading ? bounds.width - inset : x + width - side - gap
        label.frame = CGRect(x: x, y: top, width: max(0, end - x), height: ceil(font.lineHeight))
    }

    /// Touches start this far in from the screen's left edge: the field
    /// there is the stack's back swipe's.
    static let backSwipeEdge: CGFloat = 24

    /// A target's 44 pt tall; never the screen's left edge, for the field.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let dy = max(0, (AppControl.Metrics.minimumHitSide - bounds.height) / 2)
        guard bounds.insetBy(dx: 0, dy: -dy).contains(point) else { return false }
        return !leavesBackSwipeEdge || convert(point, to: nil).x >= Self.backSwipeEdge
    }

    @objc private func tapped() {
        onTap?()
    }

    override func accessibilityActivate() -> Bool {
        onTap?()
        return true
    }

    #if DEBUG
    /// A tap, as the recogniser delivers it. Tests.
    func debugTap() { onTap?() }
    #endif
}
