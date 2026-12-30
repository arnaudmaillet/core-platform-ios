import CoreModels
import DesignSystem
import EmoteKit
import PostGrid
import UIKit

/// The screen's side of the reaction rail (#3077): a long press on ♥ — the
/// media page's author line, the card's chip on a text page and in the
/// comments sheet — raises it over that ♥'s row (`SnapReactionRail`, #3215),
/// with the room it may take on that page. Its ❤️ is that ♥ (the owner,
/// 2026-12-21): its count and tint the page's like, its tap the ♥'s own.
extension SnapFeedViewController: SnapReactionRailHost {
    /// The media page's ♥ held: the rail over the author's row, which stays;
    /// the caption under it gives way and the rest of the post's interface dims
    /// (#3216). The hold's finger, still down, may drag
    /// the panel open (#3078).
    func openReactionRail(for id: PostID, from group: SnapAuthorLineActions) {
        let chrome = sequence(first: group as UIView, next: \.superview).lazy.compactMap { $0 as? SnapChromeView }.first
        let line = chrome?.actionColumn.authorLine
        let source = ReactionRailOverlay.Source(
            view: group, finger: group.likeHoldFinger,
            row: line.map { $0.convert($0.bounds, to: nil) },
            room: reactionRoom(floor: chrome.flatMap(Self.pageStripTop)),
            yielding: [chrome?.captionLabel].compactMap { $0 },
            dimming: { [weak chrome] in chrome?.dimBesideTheHeart($0) },
            heart: .init(
                in: group, rect: { [weak group] in group?.likeRect ?? .zero },
                show: { [weak group] in group?.likeOpacity = $0 }
            )
        )
        reactionRail.open(for: id, from: source) { [weak group] in group?.like() }
    }

    /// The card's ♥ held, on a text page or in the comments sheet: the rail
    /// over its row of actions, on the last lines of the text, which fade under
    /// it. The bubble takes the chip in, so it is hidden meanwhile.
    func openReactionRail(for id: PostID, from card: PostGridListRowCell) {
        let chip = card.likeHoldSource
        let row = card.actionRow.convert(card.actionRow.bounds, to: nil)
        // The sheet's own composer, else the page's toolbar.
        let composer = isTextPage(id) ? nil : commentsPanel(for: id)?.composeBar
        let floor = composer.flatMap { bar in bar.superview?.convert(CGPoint(x: 0, y: bar.occupiedMinY), to: nil).y }
        let source = ReactionRailOverlay.Source(
            view: chip, finger: card.likeHoldFinger, row: row,
            room: reactionRoom(floor: floor), covered: card.textAboveActions,
            heart: .init(
                in: chip, rect: { [weak chip] in
                    (chip as? AppIconButton).map { $0.bounds.union($0.glyphStandIn?.frame ?? $0.bounds) } ?? .zero
                },
                show: { [weak card] in card?.likeOpacity = $0 }
            )
        )
        reactionRail.open(for: id, from: source) { [weak card] in card?.like() }
    }

    /// The window's room for the rail and its library: from the safe area
    /// down to `floor`, the page's toolbar when nil.
    private func reactionRoom(floor: CGFloat?) -> CGRect? {
        guard let window = view.window else { return nil }
        let page = view.convert(view.bounds, to: nil)
        let foot = floor ?? page.maxY - view.safeAreaInsets.bottom
        let top = window.safeAreaInsets.top
        return CGRect(x: 0, y: top, width: window.bounds.width, height: max(0, foot - top))
    }

    /// The page strip's top, in the window; nil when the page has none.
    private static func pageStripTop(of chrome: SnapChromeView) -> CGFloat? {
        let strip = chrome.mediaPageBar
        guard !strip.isHidden, strip.alpha > 0, strip.bounds.height > 0 else { return nil }
        return strip.convert(strip.bounds, to: nil).minY
    }

    /// The post's like as both pages know it: the store's live count
    /// (`visibleLikeCount`, #896) and the viewer's stake on it.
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
