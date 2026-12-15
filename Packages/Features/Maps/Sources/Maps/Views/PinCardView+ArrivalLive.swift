import Transitions
import UIKit

// The face's own moving picture on a close's card (#2926,
// `ZoomArrivalLiveMediaProviding`): a reader closing home to the face it was
// opened from fades from the page's moving picture into the face's.

extension PinCardView {
    /// The landing face's live picture, as the card's OWN content: over its
    /// still and its sheet (the same picture, so it covers them as it comes
    /// up), and under the departure stack — the departing page's picture and
    /// video fade off it on the blend (`applyBlend`), so the fade goes from a
    /// moving picture into a moving picture.
    ///
    /// ⚠️ IN THE STILL'S HOST, which the flight lays out once at the
    /// picture's native aspect and poses by transform (#539): the surface is
    /// never resized by an animation, so its video rect cannot snap, and it
    /// crops exactly as the still beside it.
    ///
    /// ⚠️ ITS ALPHA IS ITS OWN (`ZoomFlightCard.setZoomLandingLiveMedia`):
    /// it fades in on its first frame, the still showing until then.
    func setZoomLandingLiveMedia(_ view: UIView) {
        guard view.superview !== stillMediaHost else { return }
        view.transform = .identity
        view.frame = stillMediaHost.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.clipsToBounds = true
        stillMediaHost.addSubview(view)
    }

    /// The blend as drawn: the page end's operand is the departure stack,
    /// whose host fades as `1 - blend` on every leg (`applyBlend`).
    var zoomPresentedContentBlend: CGFloat? {
        let layer = donatedMediaHost.layer
        return 1 - CGFloat((layer.presentation() ?? layer).opacity)
    }
}
