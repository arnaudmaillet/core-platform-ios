import UIKit

/// What a long press on ♥ lifts into the reaction preview (#3086): a COPY of
/// the post's picture, drawn by the host, and where the page shows it.
///
/// The page stays where it is under the blur, its media included (the
/// owner: « il faut garder aussi en blur le media par derriere »), so what
/// flies is a copy, and the host keeps it the page's at every frame: a
/// second surface on the page's own player for a clip — the same frame, the
/// same pause, the same loop — the page's image for a photo or a carousel's
/// page, a still of the card for a text post.
public struct ReactionPreviewContent {
    /// The copy, drawing the whole picture edge to edge at any size (the
    /// overlay lays it out at the picture's shape and scales it).
    public let view: UIView
    /// Where the page shows the picture, window space: the window it is
    /// seen through — a filling clip's whole page, a fitted one's picture.
    public let visibleFrame: CGRect
    /// The whole picture as the page draws it, window space: past
    /// `visibleFrame` on two sides for a picture that fills its page, the
    /// same rect for one shown whole. Its shape is the preview's.
    public let pictureFrame: CGRect
    /// The corner the page shows it with.
    public let cornerRadius: CGFloat
    /// The preview's corner at rest: the media cards' (`Surface
    /// .mediaCornerRadius`), for a media and for a card alike.
    public let restCornerRadius: CGFloat
    /// Whether the preview may be larger than the page shows it: a media
    /// may, a card of text keeps its type's size.
    public let growsPastPage: Bool

    public init(
        view: UIView, visibleFrame: CGRect, pictureFrame: CGRect, cornerRadius: CGFloat = 0,
        restCornerRadius: CGFloat, growsPastPage: Bool = true
    ) {
        self.view = view
        self.visibleFrame = visibleFrame
        self.pictureFrame = pictureFrame
        self.cornerRadius = cornerRadius
        self.restCornerRadius = restCornerRadius
        self.growsPastPage = growsPastPage
    }
}

/// The lifted preview (#3086): a clipped, rounded window, and in it the
/// host's copy of the picture — the hero's "crop that opens"
/// (`ZoomPageWindowCard`), small enough to fly inside the overlay rather than
/// in a push.
///
/// - **The window is what flies**: its frame runs from where the page shows
///   the picture to the preview's rect, its corner from the page's to the
///   media cards'.
/// - **The picture keeps one size** — its rest size, the picture's shape —
///   and only its centre and its scale move with the window, so a playback
///   surface is never re-laid out mid-flight (an `AVPlayerLayer`'s video
///   rect snaps instead of following a bounds animation).
/// - **Linear in one progress**: the window and the picture move on the
///   same spring, so the picture, which covers the window at both ends,
///   covers it all the way.
/// - ⚠️ NO LAYOUT PASS PLACES THE PICTURE (`ZoomPageWindowCard`'s lesson):
///   only `pose` writes it, inside the caller's animation, so a running
///   spring's additive animations are never replaced mid-flight.
@MainActor
final class ReactionPreviewView: UIView {
    /// The picture's container: the copy, edge to edge, at the rest size.
    let picture = UIView()
    /// The picture's size at rest, fixed for the flight.
    private(set) var restSize: CGSize = .zero
    private weak var copy: UIView?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        picture.isUserInteractionEnabled = false
        addSubview(picture)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Holds `view`, the host's copy, drawn at `restSize`; the last one let go.
    func hold(_ view: UIView, restSize: CGSize) {
        release()
        self.restSize = restSize
        picture.transform = .identity
        picture.bounds = CGRect(origin: .zero, size: restSize)
        view.frame = picture.bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        picture.addSubview(view)
        copy = view
        #if DEBUG
        debugPoses = []
        #endif
    }

    /// The copy off the window.
    func release() {
        copy?.removeFromSuperview()
        copy = nil
    }

    /// Whether a copy is held.
    var holdsCopy: Bool { copy != nil }

    /// The window at `visible`, the whole picture at `whole` (both in the
    /// superview's space), the corner `corner`: written as one pose, so an
    /// animation around it moves all three on one curve.
    func pose(visible: CGRect, whole: CGRect, corner: CGFloat) {
        #if DEBUG
        debugPoses.append(Pose(visible: visible, whole: whole, corner: corner))
        #endif
        frame = visible
        layer.cornerRadius = corner
        guard restSize.width > 0, restSize.height > 0 else { return }
        picture.center = CGPoint(x: whole.midX - visible.minX, y: whole.midY - visible.minY)
        picture.transform = CGAffineTransform(
            scaleX: whole.width / restSize.width, y: whole.height / restSize.height
        )
    }

    #if DEBUG
    /// A pose as written: the window, the whole picture, the corner.
    struct Pose: Equatable {
        let visible: CGRect
        let whole: CGRect
        let corner: CGFloat
    }

    /// Every pose written since the copy was held, in order: each leg's
    /// target (the first, the lift's start). Tests.
    private(set) var debugPoses: [Pose] = []
    #endif
}
