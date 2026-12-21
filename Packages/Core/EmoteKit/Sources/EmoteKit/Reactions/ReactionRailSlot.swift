import DesignSystem
import UIKit

/// One emote of the reaction rail (#3077): its art — the emote panel's own
/// tile (`EmoteTileView`), playing as in the keyboard — its count under it,
/// and the reacted tint behind both when the viewer gave it. The whole slot
/// is its tap (#2665's rule: the emote and its count).
@MainActor
final class ReactionRailSlot: UIControl {
    /// The reacted tint (#2665's capsule, the issue): the primary at 20 %
    /// behind the emote and its count, the count in the primary, semibold.
    static let mineGround = Palette.tint.withAlphaComponent(0.2)
    static let mineInset: CGFloat = 2
    static let mineCorner: CGFloat = 12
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
        mine.layer.cornerRadius = Self.mineCorner
        mine.layer.cornerCurve = .continuous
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

    /// Lays the emote out in `emoteFrame`, the count in `countFrame` (slot
    /// space), the tint round both.
    func place(emote emoteFrame: CGRect, count countFrame: CGRect?) {
        let art = ReactionRailLayout.artSide
        tile.bounds = CGRect(x: 0, y: 0, width: art, height: art)
        tile.center = CGPoint(x: emoteFrame.midX, y: emoteFrame.midY)
        countLabel.frame = countFrame ?? .zero
        countLabel.isHidden = countFrame == nil
        let bottom = countFrame?.maxY ?? emoteFrame.maxY
        mine.frame = CGRect(
            x: Self.mineInset, y: emoteFrame.minY - 4,
            width: bounds.width - 2 * Self.mineInset, height: bottom - emoteFrame.minY + 6
        )
    }
}
