import UIKit

/// A page's picture as a still (#2987): a media page's departing operand on
/// a close whose landing is words (`ZoomTransitionDestination
/// .makeZoomDepartureContent`), drawn as the page draws it — the picture the
/// viewer is looking at, the decoded frame of a playing clip included — and
/// set in the page's own composition by the flight (`ZoomMixedEndsCard`).
///
/// Also the page of words that cannot draw its words yet (a post not loaded):
/// no picture and `drawsWords`, so the window flies the page's ground and
/// never a black frame.
///
/// ⚠️ THE PICTURE IS THE VIEW'S OWN LAYER, never a subview: the flight
/// resizes this view inside its animation block, and a subview laid out by
/// autoresizing from the zero frame it is born with stays at zero, while one
/// laid out in `layoutSubviews` lands after the animation, unanimated. The
/// layer's contents fill it aspect-fill on the flight's own curve.
public final class ZoomStillContent: UIView, ZoomFlightCard {
    private let drawsWords: Bool

    /// The picture it shows, nil for a page that has none to give.
    public let picture: UIImage?

    public init(picture: UIImage?, drawsWords: Bool = false) {
        self.picture = picture
        self.drawsWords = drawsWords
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        layer.masksToBounds = true
        layer.contentsGravity = .resizeAspectFill
        layer.contents = picture?.cgImage
        layer.contentsScale = picture?.scale ?? 1
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - ZoomFlightContent

    public var zoomContentDrawsWords: Bool? { drawsWords }

    // MARK: - ZoomFlightCard

    public var zoomRestingCornerRadius: CGFloat { 0 }
    public var zoomRestingChrome: UIView? { nil }
    public func setZoomCornerRadius(_ radius: CGFloat) {}
}
