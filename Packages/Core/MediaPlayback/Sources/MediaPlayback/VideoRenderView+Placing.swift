import AVFoundation
import UIKit

// MARK: - The picture's place

/// Where the decoded picture sits inside the surface, and that it is there at
/// once.
extension VideoRenderView {
    /// ⚠️ THE PICTURE NEVER TRAVELS INSIDE ITS SURFACE (#3148). Given another
    /// gravity, `AVSampleBufferDisplayLayer` does not re-place its picture: it
    /// ANIMATES it there for 0.25 s, on its content sublayer, with explicit
    /// `sublayerTransform`, `position` and `bounds` animations of its own
    /// (`-[AVSampleBufferDisplayLayer _updateLayerTreeGeometryWithVideoGravity:
    /// presentationSize:videoGravityShouldTriggerAnimation:]`, read in a
    /// trace on iOS 26). Its first layout adds the same three. Seen on a
    /// phone: a clip's page landing with its picture sliding in from a corner,
    /// or growing out of one over black.
    ///
    /// So the surface takes them off, in the same turn, wherever the picture's
    /// place can change: a gravity, a frame of another shape, a size.
    ///
    /// Not while the surface itself is being resized by an animation of its
    /// host's: the picture then follows it.
    func placePicture() {
        guard let sampleBufferLayer, UIView.inheritedAnimationDuration == 0,
              Self.resizing.allSatisfy({ sampleBufferLayer.animation(forKey: $0) == nil }) else { return }
        for content in sampleBufferLayer.sublayers ?? [] where !(content.delegate is UIView) {
            Self.placing.forEach(content.removeAnimation(forKey:))
        }
    }

    /// A frame of another shape than the one before: placed at once too.
    func placePicture(of frame: CMSampleBuffer) {
        guard let format = CMSampleBufferGetFormatDescription(frame) else { return }
        let shape = CMVideoFormatDescriptionGetDimensions(format)
        guard shape.width != pictureShape.width || shape.height != pictureShape.height else { return }
        pictureShape = shape
        placePicture()
    }

    /// The layer's own animations of its picture.
    private static let placing = ["sublayerTransform", "position", "bounds"]
    /// The surface being resized by its host.
    private static let resizing = ["bounds", "bounds.size"]

    /// Applies `change` to this surface's geometry and lays the picture out
    /// NOW, with CoreAnimation's implicit actions off.
    ///
    /// ⚠️ FOR A SURFACE COMING BACK FROM A FLIGHT. A flight poses the surface
    /// at its own size (the clip's native aspect covering the page, by
    /// transform); the page then puts it back at the page's bounds. The
    /// backing layer follows without animating, but the sample-buffer layer
    /// re-lays its OWN content sublayer out — and ANIMATES it there.
    ///
    /// ⚠️ EXPLICIT ANIMATIONS, NOT IMPLICIT ACTIONS, so disabling actions does
    /// not stop them. Probed (`-landing-surface-probe`): right after the
    /// relayout, `AVSampleBufferDisplayLayerContentLayer` carries
    /// `sublayerTransform`, `position` and `bounds` animations that AVFoundation
    /// added itself, running ~0.3 s from the flight's rect to the page's.
    /// Filmed on a framed (landscape) post: at the hand-over the video appeared
    /// at its flight size pinned to the top and slid into the centre. Laid out
    /// now and stripped of those animations, it lands where it belongs in the
    /// same frame.
    public func settleGeometry(_ change: () -> Void) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        change()
        layoutIfNeeded()
        layer.layoutIfNeeded()
        layer.sublayers?.forEach { sublayer in
            sublayer.layoutIfNeeded()
            sublayer.removeAllAnimations()
        }
        CATransaction.commit()
    }
}
