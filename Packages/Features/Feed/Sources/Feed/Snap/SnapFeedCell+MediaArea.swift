import UIKit

/// The page's side of the picture area (#2748): its
/// card stops at the page strip's line on a media page, from the screen's
/// frozen insets (`applyChromeInsets`), and whatever frames itself against
/// the card — the picture's framing, its blurred extension, a collection's
/// pages, the person occlusion's mask, the comments sheet's pose — is
/// measured against the area with it. Under it, the picture's mirror.
extension SnapFeedCell {
    /// The card's area for the page as it is configured now: the area on a
    /// media page with the flag on, the whole page otherwise. In one settled
    /// layout: a live sample-buffer surface animates its content to a new
    /// size on its own otherwise (`VideoRenderView.settleGeometry`).
    func applyMediaArea() {
        mediaArea.apply(safeAreaBottom: frozenInsets.bottom, hasMedia: mediaURL != nil) { [mediaCard] change in
            mediaCard.renderView.settleGeometry(change)
        }
        // The bar stands on the picture's blurred mirror (#3012), fed by the
        // card's band, wherever the picture stops at the strip.
        let area = CGSize(width: bounds.width, height: max(0, bounds.height - mediaArea.bottomInset))
        mediaCard.setBarMirror(mediaArea.isOn ? SnapBarGround.mirrorPicture(in: chrome) : nil, area: area)
    }

    /// How far above the page's bottom the card stops: 0 when it is the
    /// page. The comments sheet's spread adds to it (`SnapCommentsSheetPose`).
    var mediaAreaBottomInset: CGFloat { mediaArea.bottomInset }
}
