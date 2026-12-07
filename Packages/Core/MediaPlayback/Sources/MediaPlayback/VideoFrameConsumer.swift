import CoreMedia
import CoreVideo
import ObjectiveC

/// A surface that is not a layer (#2769): something that draws a player's
/// decoded frames itself — the map's faces, which put the heard face's clip
/// in a disc of their Metal pass.
///
/// It rides a `VideoRenderView` (`VideoRenderView.frameConsumer`), the
/// pool's unit of loan, sound and handoff: the view need not be on screen.
/// Its renderer hands the consumer the SAME buffer every layer it feeds gets,
/// on the same tick — one decoder, N surfaces (#83), one of them a texture.
/// A layer outside a window is skipped; a consumer never is: it draws
/// wherever its owner does.
///
/// ⚠️ BORROWED FROM THE PLAYER'S POOL, as `VideoFrameCompanion`'s buffers
/// are: keep the latest frame and no other — a buffer kept is one the
/// decoder has to allocate around (`VideoFrameRenderer`'s ownership rule).
@MainActor
public protocol VideoFrameConsumer: AnyObject {
    /// `buffer` is the frame on the player's surfaces from this refresh, at
    /// `itemTime` into its clip.
    func consume(_ buffer: CVPixelBuffer, at itemTime: CMTime)
}

extension VideoRenderView {
    /// Draws this surface's frames itself (#2769) — see `VideoFrameConsumer`.
    /// Fed whether or not this view is in a window, and handed the frame on
    /// screen at once when set. Weak, as `frameCompanion` is.
    ///
    /// Kept beside the view rather than in it: `VideoRenderView.swift` is at
    /// its size baseline (`FileSizeGuardTests`).
    public var frameConsumer: (any VideoFrameConsumer)? {
        get { (objc_getAssociatedObject(self, &frameConsumerKey) as? WeakFrameConsumer)?.consumer }
        set {
            let old = frameConsumer
            objc_setAssociatedObject(
                self, &frameConsumerKey, newValue.map(WeakFrameConsumer.init), .OBJC_ASSOCIATION_RETAIN_NONATOMIC
            )
            guard let newValue, newValue !== old, let buffer = currentFrameBuffer else { return }
            let time = displayedClipTime.map { CMTime(seconds: $0, preferredTimescale: 600) } ?? .invalid
            newValue.consume(buffer, at: time)
        }
    }
}

@MainActor private var frameConsumerKey: UInt8 = 0

/// The consumer, held weakly by the view it rides.
private final class WeakFrameConsumer {
    weak var consumer: (any VideoFrameConsumer)?
    init(_ consumer: any VideoFrameConsumer) { self.consumer = consumer }
}
