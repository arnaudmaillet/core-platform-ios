import DesignSystem
import UIKit

/// The rail's marks on a tile of the library that has no count (#3216): the
/// tint behind an emote the viewer gave, and how many times on its corner
/// (`ReactionTimesBadge`).
@MainActor
final class EmoteGivenMark {
    private let ground = UIView()
    private let badge = ReactionTimesBadge()

    var times: Int { ground.isHidden ? 0 : max(1, badge.times) }

    init() {
        ground.backgroundColor = ReactionRailSlot.mineGround
        ground.isUserInteractionEnabled = false
        ground.isHidden = true
    }

    func show(_ times: Int, on cell: EmoteTileCell, animated: Bool) {
        let content = cell.contentView
        if ground.superview == nil {
            content.insertSubview(ground, at: 0)
            content.addSubview(badge)
        }
        ground.frame = content.bounds.insetBy(dx: ReactionRailLayout.mineInset, dy: ReactionRailLayout.mineInset)
        ground.layer.cornerRadius = min(ground.bounds.width, ground.bounds.height) / 2
        let comesIn = times > 0 && ground.isHidden && animated
        ground.isHidden = times == 0
        if comesIn {
            ground.alpha = 0
            UIView.animate(
                withDuration: MotionPace.duration(of: .element, .arriving), delay: 0,
                options: [.curveEaseOut, .allowUserInteraction]
            ) { self.ground.alpha = 1 }
        }
        badge.show(times)
        let side = ReactionRailLayout.emoteSide
        badge.place(
            on: CGRect(
                x: content.bounds.midX - side / 2, y: content.bounds.midY - side / 2, width: side, height: side
            ),
            mirrored: content.effectiveUserInterfaceLayoutDirection == .rightToLeft
        )
        cell.accessibilityTraits = times > 0 ? [.button, .selected] : .button
        cell.accessibilityValue = times > 1 ? "given \(ViewerReactions.timesSpoken(times))" : nil
    }
}
