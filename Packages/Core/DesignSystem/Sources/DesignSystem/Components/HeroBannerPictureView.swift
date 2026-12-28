import UIKit

/// A banner's picture: aspect-filled, slid by a parallax, zoomed by a
/// pull-down. Pin it where the picture shows, and move the picture inside it
/// with `pictureOutset` / `pictureShift` — never by moving the view. A
/// `PageFadeView` pinned over it melts it into the page.
///
/// ⚠️ **A PULL-DOWN IS A ZOOM, NOT A NEW LAYOUT.** A banner stretched by an
/// overscroll grows taller at the top on every frame of the gesture. Told how
/// far (`stretch`), the view keeps the picture as it is AT REST and zooms it
/// about its foot: one transform on what is already drawn, and nothing the
/// fade or the type is measured from moves.
public final class HeroBannerPictureView: UIView {
    /// The picture. Setting the same instance again does nothing.
    public var image: UIImage? {
        get { imageView.image }
        set { if newValue !== imageView.image { imageView.image = newValue } }
    }

    /// How far the picture reaches past this view's bounds — room for a
    /// parallax to slide it without uncovering an edge.
    public var pictureOutset: UIEdgeInsets = .zero {
        didSet { if pictureOutset != oldValue { setNeedsLayout() } }
    }

    /// How far down the picture is slid inside the view — the parallax.
    public var pictureShift: CGFloat = 0 {
        didSet {
            guard pictureShift != oldValue else { return }
            imageView.transform = CGAffineTransform(translationX: 0, y: pictureShift)
            applyStretch()
        }
    }

    /// How far the view's top stands above where it rests: a pull-down
    /// stretching the banner, the view taller by this much at the top.
    /// NEGATIVE when its top stands below — a banner shortening as it holds
    /// its place: the resting layout runs on above the view, clipped by it.
    public var stretch: CGFloat = 0 {
        didSet { if stretch != oldValue { setNeedsLayout() } }
    }

    /// Where the picture stands, slid by the parallax, in this view's
    /// coordinates at rest.
    public var pictureFrame: CGRect {
        restBounds.inset(by: UIEdgeInsets(
            top: -pictureOutset.top, left: -pictureOutset.left,
            bottom: -pictureOutset.bottom, right: -pictureOutset.right
        )).offsetBy(dx: 0, dy: pictureShift)
    }

    /// The view as it rests: its bounds without the stretch, snapped to the
    /// pixel (the stretched height less the stretch is the resting one give
    /// or take a float's noise).
    private var restBounds: CGRect {
        guard stretch != 0 else { return CGRect(origin: .zero, size: bounds.size) }
        let scale = traitCollection.displayScale > 0 ? traitCollection.displayScale : 3
        let height = max(0, ((bounds.height - stretch) * scale).rounded() / scale)
        return CGRect(x: 0, y: 0, width: bounds.width, height: height)
    }

    /// The picture laid out at rest — the view's resting bounds, `stretch`
    /// below its top — and zoomed by a stretch.
    private let stage = UIView()
    private let imageView = FillImageView()

    override public init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        clipsToBounds = true
        stage.isUserInteractionEnabled = false
        addSubview(stage)
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        stage.addSubview(imageView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func layoutSubviews() {
        super.layoutSubviews()
        HeroBannerCost.measure(.layout) { layoutPicture() }
    }

    private func layoutPicture() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        let resting = restBounds
        stage.bounds = resting
        stage.center = CGPoint(x: resting.midX, y: stretch + resting.midY)
        applyStretch()
        // Bounds and centre, never the frame: the parallax's transform stays
        // on while layout moves the picture.
        let rest = pictureFrame.offsetBy(dx: 0, dy: -pictureShift)
        imageView.bounds = CGRect(origin: .zero, size: rest.size)
        imageView.center = CGPoint(x: rest.midX, y: rest.midY)
        imageView.transform = CGAffineTransform(translationX: 0, y: pictureShift)
    }

    /// Zooms the stage just enough for the picture to reach the stretched
    /// view's top, about its foot. Identity at rest.
    private func applyStretch() {
        let height = restBounds.height
        guard stretch > 0, height > 0 else {
            if stage.transform != .identity { stage.transform = .identity }
            return
        }
        // How far above the foot the picture reaches at rest; zoomed by
        // `scale`, it must reach the stretched view's top.
        let reach = height - pictureFrame.minY
        let scale = reach > 0 ? max(1, (height + stretch) / reach) : max(1, bounds.height / height)
        stage.transform = CGAffineTransform(translationX: 0, y: height / 2)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: 0, y: -height / 2)
    }

    #if DEBUG
    /// Where the picture covers, in this view's current space — the
    /// stretch's zoom included.
    public var debugPictureCover: CGRect { imageView.convert(imageView.bounds, to: self) }
    #endif
}

/// An image view sized by its frame only: a loaded bitmap's intrinsic size
/// must not vote (see the profile header's no-intrinsic-image rule).
private final class FillImageView: UIImageView {
    override var intrinsicContentSize: CGSize {
        CGSize(width: UIView.noIntrinsicMetric, height: UIView.noIntrinsicMetric)
    }
}
