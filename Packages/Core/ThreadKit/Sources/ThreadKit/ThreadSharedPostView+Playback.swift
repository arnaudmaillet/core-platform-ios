import MediaPlayback
import PostGrid
import UIKit

// A shared video's bubble plays muted, on a loop, while it is the one nearest
// the middle of the conversation (#2742). It is a playing cell like a grid's
// tile (`GridPlaybackCell`): the conversation's coordinator lends it a player
// from the app's one pool, and the zoom to the full-screen post carries that
// very player (#2721's flight, the tiles' contract).
extension ThreadSharedPostView: GridPlaybackCell {
    /// The media, never the whole bubble: half of the PICTURE must be on
    /// screen. Empty for a card or a tile, which never play.
    public var videoMediaRect: CGRect {
        guard !isHidden, !mediaBox.isHidden else { return .zero }
        return frameView.frame
    }

    /// The cover drawn: a bubble plays once its poster stands behind the
    /// first frame (the grids' rule: no black before it).
    public var renderedCover: UIImage? {
        guard !isHidden, !mediaBox.isHidden else { return nil }
        return media.renderedCover
    }

    public func applyCover(_ image: UIImage) { media.applyCover(image) }
    public func showReturnStill(_ image: UIImage) { media.showReturnStill(image) }
    public func makeVideoRenderViewIfNeeded() -> VideoRenderView { media.makeVideoRenderViewIfNeeded() }
    public var loadedVideoRenderView: VideoRenderView? { media.video }
    /// One piece of media: the surface is the one being looked at.
    public var isRenderingCurrentMedia: Bool { media.video != nil }
    public func adoptVideoRenderView(_ view: VideoRenderView) { media.adopt(view) }
    public func donateVideoRenderView() -> VideoRenderView? { media.donate() }
    public func beginVideoPreview() { media.beginPreview() }

    /// Back to the still: the surface fades off the cover, and the mark is
    /// the ▶ and the whole length again.
    public func endVideoPreview() {
        media.endPreview()
        showRemaining(nil)
    }

    /// The bubble draws another post (or none): the player goes back first.
    func endPlaybackForReuse() {
        let reuse = onReuse
        onReuse = nil
        reuse?()
        endVideoPreview()
    }
}
