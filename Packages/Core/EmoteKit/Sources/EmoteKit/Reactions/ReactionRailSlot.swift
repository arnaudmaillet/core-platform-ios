import DesignSystem
import UIKit

/// One emote of the reaction rail (#3077): its art — the emote panel's own
/// tile (`EmoteTileView`), playing as in the keyboard — its count under it,
/// and the reacted tint behind both when the viewer gave it. The whole slot
/// is its tap (#2665's rule: the emote and its count).
@MainActor
final class ReactionRailSlot: UIControl {
    /// ⚠️ THE EVENT A FINGER'S TAP SENDS IT: `.touchUpInside`. A plain
    /// `UIControl` never sends `.primaryActionTriggered` (only `UIButton`
    /// and the system controls do): listening for it, the rail answered no
    /// tap on the device (#3088).
    static let tapEvent: UIControl.Event = .touchUpInside

    /// The reacted tint (#2665's capsule, the issue): the primary at 20 %
    /// behind the emote and its count, the count in the primary, semibold;
    /// a vertical pill concentric with the rail's capsule (#3088, the owner:
    /// `ReactionRailLayout.mineFrame`), on the rail and in the panel alike.
    static let mineGround = Palette.tint.withAlphaComponent(0.2)
    /// What VoiceOver calls the like's slot (#3077), the page's ♥'s word.
    static let likeLabel = "Like"

    let tile = EmoteTileView()
    let countLabel = UILabel()
    /// The reacted tint.
    let mine = UIView()
    private(set) var item: ReactionRailItem?

    override init(frame: CGRect) {
        super.init(frame: frame)
        mine.backgroundColor = Self.mineGround
        mine.layer.cornerCurve = .circular
        mine.isUserInteractionEnabled = false
        mine.isHidden = true
        addSubview(mine)
        // The keyboard's motion: content, not decoration (#926).
        tile.playsAsContent = true
        addSubview(tile)
        countLabel.textAlignment = .center
        countLabel.adjustsFontForContentSizeCategory = false
        countLabel.isUserInteractionEnabled = false
        addSubview(countLabel)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Shows `item`, its art from `engine`; the count in `font`.
    func configure(_ item: ReactionRailItem, engine: EmoteEngine, font: UIFont) {
        let sameEmote = self.item?.emote == item.emote
        self.item = item
        if !sameEmote { tile.configure(item.emote, engine: engine, prefersAnimation: true) }
        countLabel.font = font
        apply(item)
    }

    /// The count and the tint as `item` has them, faded in when `animated`.
    func apply(_ item: ReactionRailItem, animated: Bool = false) {
        self.item = item
        countLabel.text = item.count.flatMap { $0 > 0 ? CountFormatter.compactString(for: $0) : nil }
        countLabel.textColor = item.isMine ? Palette.brandText : .secondaryLabel
        let showsMine = item.isMine
        if showsMine, mine.isHidden, animated {
            mine.isHidden = false
            mine.alpha = 0
            mine.transform = CGAffineTransform(scaleX: 0.9, y: 0.9)
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .allowUserInteraction]) {
                self.mine.alpha = 1
                self.mine.transform = .identity
            }
        } else {
            mine.isHidden = !showsMine
        }
        // ❤️ is the page's like (#3077): read as the page's ♥ is.
        accessibilityLabel = item.isLike ? Self.likeLabel : item.emote.name
        accessibilityValue = countLabel.text
        accessibilityTraits = item.isMine ? [.button, .selected] : .button
    }

    /// Lays out slot `index` of `layout` — its emote, its count and the
    /// tint pill round both — moved `dx` across (from the capsule's space to
    /// the slot's).
    func place(_ layout: ReactionRailLayout, slot index: Int, dx: CGFloat) {
        let emoteFrame = layout.emoteFrame(index).offsetBy(dx: dx, dy: 0)
        let countFrame = layout.countFrame(index)?.offsetBy(dx: dx, dy: 0)
        let art = ReactionRailLayout.artSide
        tile.bounds = CGRect(x: 0, y: 0, width: art, height: art)
        tile.center = CGPoint(x: emoteFrame.midX, y: emoteFrame.midY)
        countLabel.frame = countFrame ?? .zero
        countLabel.isHidden = countFrame == nil
        mine.frame = layout.mineFrame(index).offsetBy(dx: dx, dy: 0)
        mine.layer.cornerRadius = layout.mineCornerRadius
    }
}
