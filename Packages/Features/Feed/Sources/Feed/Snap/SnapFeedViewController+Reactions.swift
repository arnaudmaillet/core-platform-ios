import CoreModels
import EmoteKit
import PostGrid
import UIKit

/// The screen's side of the reaction rail (#3077): a long press on ♥ — the
/// media page's author line, the text page's card chip — raises it for the
/// page's post (`SnapReactionRail`). Its ❤️ is that ♥ (the owner,
/// 2026-12-21): its count and tint the page's like, its tap the ♥'s own.
extension SnapFeedViewController: SnapReactionRailHost {
    /// The media page's ♥ held: the rail over the author line's ♥ and its
    /// count; the hold's finger, still down, may pull the panel (#3078).
    func openReactionRail(for id: PostID, from group: SnapAuthorLineActions) {
        let rects = group.likeHoldRects
        let pressed = ReactionRailOverlay.Source(
            view: group, lift: rects.lift, anchor: rects.anchor, finger: group.likeHoldFinger
        )
        reactionRail.open(for: id, from: pressed) { [weak group] in group?.like() }
    }

    /// The text page's card ♥ held: the rail over the chip.
    func openReactionRail(for id: PostID, from card: PostGridListRowCell) {
        let chip = card.likeHoldSource
        let pressed = ReactionRailOverlay.Source(
            view: chip.view, lift: chip.view.bounds, anchor: chip.anchor, finger: card.likeHoldFinger
        )
        reactionRail.open(for: id, from: pressed) { [weak card] in card?.like() }
    }

    /// The post's like as both pages' ♥ draw it: the store's live count
    /// (`visibleLikeCount`, #896) and the viewer's stake on it, which fills
    /// the heart.
    func likeState(for id: PostID) -> SnapReactionRail.LikeState {
        let count = modelsByID[id].flatMap { viewModel.visibleLikeCount(for: $0) }.map { Int(clamping: $0) }
        return SnapReactionRail.LikeState(count: count, liked: (stakes?.total(on: id) ?? 0) > 0)
    }

    #if DEBUG
    /// `id`'s ♥ held, as a finger's long press would (`-reaction-rail-demo`):
    /// the media page's author line, or the text page's card.
    func debugOpenReactionRail(for id: PostID) {
        if let panel = textPagePanel(for: id), let card = Self.captionCard(in: panel.view) {
            card.onLikeHold?()
        } else if let cell = snapCell(for: id), let footer = SnapPageFooter.installed(in: cell.chrome) {
            footer.actionGroup.onLikeHold?()
        }
    }

    /// The text page's card, wherever its panel draws it.
    private static func captionCard(in view: UIView) -> PostGridListRowCell? {
        if let cell = view as? TextPageCardCell { return cell.card }
        for subview in view.subviews {
            if let card = captionCard(in: subview) { return card }
        }
        return nil
    }
    #endif
}
