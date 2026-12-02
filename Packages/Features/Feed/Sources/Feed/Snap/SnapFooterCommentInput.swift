import DesignSystem
import UIKit

/// The footer's "Add a comment…" field (#2651, the owner): `[input][emotes]` in the page footer. At rest a field
/// about `expandedShare` of the footer's width; as the emote strip slides,
/// it narrows WITH the scroll, frame by frame, down to a circle holding only
/// 💬, sticky at the caption's leading edge, the emotes passing behind it;
/// scrolled back, it widens again the same way.
///
/// ```
///   rest       ( 💬 Add a comment…     )  😆  😳  🤣  ❤️ …
///   sliding    ( 💬 Add a co )  🤣  ❤️  🔥  👏 …
///   collapsed  (💬)  ❤️  🔥  👏  😊  ⚡ …      the emotes behind it
/// ```
///
/// - **Its own capsule** (`fill`), never the system's glass: it cannot turn
///   light. White at 13 % over the 0.70 band reads as a field.
/// - **Driven by the offset**, not animated (`width(expanded:height:offset:)`):
///   momentum, bounces and a scroll back are continuous by construction.
/// - **The words** are the placeholder's (`SnapCommentPlaceholderView`), at a
///   fixed width, clipped by the capsule and faded out as it closes over
///   them (`wordsAlpha`); 💬 glides from its inset to the circle's centre.
///   Wider than at rest (the strip's overscroll, #2665), the capsule alone
///   grows: 💬 and the words keep their rest place, left-aligned.
/// - A tap in any state opens the composer (`onTap`).
/// - It owns the drags that begin on it (`HorizontalDragOwning`), as the
///   strip behind it does: no pager or back swipe takes them.
final class SnapFooterCommentInput: UIView, HorizontalDragOwning {
    /// A tap anywhere on it: the composer over the keyboard.
    var onTap: (() -> Void)?

    /// The field's height, and its collapsed side: a 40 pt circle.
    static let height: CGFloat = 40
    /// Its width at rest, as a share of the footer's.
    static let expandedShare: CGFloat = 0.45
    /// 💬's inset from the field's leading end at rest.
    static let glyphInset: CGFloat = 14
    /// The capsule: white at 13 % over the dark band.
    static let fill = UIColor(white: 1, alpha: 0.13)

    /// The width the strip's offset leaves it: its rest width less the
    /// distance slid, never under its height (the circle). Pulled past the
    /// start (the rubber band, a negative offset) it widens with no limit,
    /// glued to the first emote's leading edge, and follows the bounce back
    /// (#2665, the owner).
    static func width(expanded: CGFloat, height: CGFloat = SnapFooterCommentInput.height, offset: CGFloat) -> CGFloat {
        max(height, expanded - offset)
    }

    /// The placeholder's drawing, at the rest width.
    let content = SnapCommentPlaceholderView()
    /// The rest width the content is laid out at (`SnapPageFooterView`).
    var expandedWidth: CGFloat = 180 {
        didSet { if expandedWidth != oldValue { setNeedsLayout() } }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "feed.snap.comment-input"
        backgroundColor = Self.fill
        clipsToBounds = true
        layer.cornerCurve = .continuous
        // The drawing only: the capsule takes the tap, whatever its width.
        content.isUserInteractionEnabled = false
        content.isAccessibilityElement = false
        addSubview(content)
        // The whole capsule is the field's tap and VoiceOver's element.
        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "Add a comment"
        accessibilityHint = "Opens the keyboard to comment on this post."
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(tapped)))
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// How open it is: 1 at rest (and wider), 0 as a circle.
    var openness: CGFloat {
        let range = expandedWidth - bounds.height
        guard range > 0 else { return 0 }
        return min(1, max(0, (bounds.width - bounds.height) / range))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        layer.cornerRadius = bounds.height / 2
        // 💬 glides from its inset to the circle's centre.
        let centred = (bounds.height - SnapCommentPlaceholderView.Style.glyphSize) / 2
        let glyphX = centred + (Self.glyphInset - centred) * openness
        content.frame = CGRect(x: glyphX, y: 0, width: max(0, expandedWidth - Self.glyphInset), height: bounds.height)
        // The words go as the capsule closes over them: whole until their end
        // is 20 pt inside it, gone 20 pt past it — clipped only under the fade.
        let wordsEnd = glyphX + content.drawingWidth
        content.wordsAlpha = min(1, max(0, (bounds.width - wordsEnd + 20) / 40))
    }

    /// Touches start clear of the screen's left edge: the back swipe wins
    /// there, the rest of the field takes the tap.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard super.point(inside: point, with: event) else { return false }
        return convert(point, to: nil).x >= SnapFooterEmoteStrip.backSwipeEdge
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
