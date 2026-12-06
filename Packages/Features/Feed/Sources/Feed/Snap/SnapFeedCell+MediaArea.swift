import UIKit

/// The page's side of the picture area (#2748, `-snap-media-above-bar`): its
/// card stops at the page strip's line on a media page, from the screen's
/// frozen insets (`applyChromeInsets`), and whatever frames itself against
/// the card — the picture's framing, its blurred extension, a collection's
/// pages, the person occlusion's mask, the comments sheet's pose — is
/// measured against the area with it. Under it, the page's black ground.
extension SnapFeedCell {
    /// The card's area for the page as it is configured now: the area on a
    /// media page with the flag on, the whole page otherwise. In one settled
    /// layout: a live sample-buffer surface animates its content to a new
    /// size on its own otherwise (`VideoRenderView.settleGeometry`).
    func applyMediaArea() {
        mediaArea.apply(safeAreaBottom: frozenInsets.bottom, hasMedia: mediaURL != nil) { [mediaCard] change in
            mediaCard.renderView.settleGeometry(change)
        }
    }

    /// How far above the page's bottom the card stops: 0 when it is the
    /// page. The comments sheet's spread adds to it (`SnapCommentsSheetPose`).
    var mediaAreaBottomInset: CGFloat { mediaArea.bottomInset }
}
