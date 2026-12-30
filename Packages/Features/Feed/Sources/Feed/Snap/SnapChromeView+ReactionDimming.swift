import DesignSystem
import UIKit

/// What a media page's post draws, dimmed while its reaction rail is up (#3216,
/// the owner, 2026-12-30: « rendre l'interface du post moins opaque »): a finger
/// off the rail only closes it, so nothing else looks like it would answer.
///
/// - **What dims is the post's**: its author, ☆ and ↗, the sound's cover, the
///   page strip, the comments over the media.
/// - **What does not**: the picture; the ♥ and its total, where the viewer reads
///   what they give; the comment field and the bars, the reader's and not the
///   post's (the owner, the same day).
/// - ⚠️ The strip and the band own their `alpha` (they rest and wake), so the
///   strip is dimmed through a mask and the band through its owner.
extension SnapChromeView {
    /// 1 gives it all back whole.
    func dimBesideTheHeart(_ opacity: CGFloat) {
        actionColumn.authorLine.dimBesideTheHeart(opacity)
        soundBubble.alpha = opacity
        mediaPageBar.showPart(
            mediaPageBar.bounds.insetBy(dx: -mediaPageBar.bounds.width, dy: -mediaPageBar.bounds.width),
            opacity: opacity
        )
        subtitleView.alpha = opacity
        commentSurfaces.bandRest.dimming = opacity
    }
}
