import DesignSystem
import MediaPlayback
import UIKit

// The card's parts a post may never need (#3238). A globe trip builds sixty
// markers' cards; a video view and a text face each, whatever the post, were
// half of that work. A flight's card builds its video view at the tap, before
// its first frame.

extension PinCardView {
    /// The video view, over the departure's still and under all the rest.
    func buildVideoView() -> VideoRenderView {
        let view = VideoRenderView()
        view.suppressesCatchUpIndicator = true
        // ⚠️ NO OPAQUE GROUND: the card's cover sits right under it, and is
        // what shows until the layer draws (#2610: black take-off frames).
        view.paintsOpaqueGround = false
        view.clipsToBounds = true
        view.isHidden = true
        builtVideoView = view
        stand(view) { contentView.insertSubview(view, aboveSubview: departureCoverView) }
        // The blend it joins midway: it is the half the still is (`applyBlend`).
        view.alpha = departureCoverView.alpha
        return view
    }

    /// A text post's disc, over every picture and under the icon's face.
    func buildTextFace() -> PinTextFaceView {
        let view = PinTextFaceView()
        view.isHidden = true
        builtTextFace = view
        stand(view) { contentView.insertSubview(view, belowSubview: iconFaceView) }
        return view
    }

    /// Full-bleed and top-left anchored, as every such part of the card is (its
    /// `init` says why), and placed at once inside whatever animates.
    private func stand(_ view: UIView, _ insert: () -> Void) {
        UIView.performWithoutAnimation {
            view.layer.anchorPoint = .zero
            view.frame = contentView.bounds
            view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            insert()
        }
    }
}
