import UIKit

/// The corner a hero's outline has now (#2949): a quarter super-ellipse of
/// `radius` and `exponent` at each corner of the card, its sides straight —
/// `ZoomRestingOutline.pose` for where the flight stands. Size-free: the
/// card's own bounds place the corners.
public struct ZoomOutlineCorner: Equatable, Sendable {
    public let radius: CGFloat
    public let exponent: CGFloat

    public init(radius: CGFloat, exponent: CGFloat) {
        self.radius = max(radius, 0)
        self.exponent = max(exponent, 2)
    }

    /// The corner a drawing is reused for: a quarter of a point of radius and
    /// a hundredth of exponent, under what a screen shows.
    public nonisolated var drawingKey: ZoomOutlineCorner {
        ZoomOutlineCorner(radius: (radius * 4).rounded() / 4, exponent: (exponent * 100).rounded() / 100)
    }
}

/// The mask and the rim a card wears for its outline (#2949): one place for
/// the window, a source's own card, and the default.
///
/// ⚠️ THE OUTLINE RIDES THE CARD'S OWN BOUNDS, IN THE SAME ANIMATION. Its
/// sides are the card's edges and its corners a nine-slice drawing pinned to
/// them (`resizableImage`, the layer's `contentsCenter`), so the render server
/// stretches it with the card's bounds on every frame. Before, a display link
/// drew the whole outline at a size it read off the presentation layer and
/// carried a frame ahead (`ZoomFlightOutline`): a main-thread guess at where a
/// render-server animation would be a frame later. Anchored at the card's
/// top-left, every miss cut the card's RIGHT and BOTTOM edges: the owner's
/// 60 fps film of a map face's open (2026-12-18, 02:15) has the card's left
/// edge on the curve within a pixel while its right and bottom edges fall up
/// to 3 and 10 pt short of it, on the same frames, every other frame or so —
/// the window "trembles" (`captures-tremble`). On a shrink the guess was a
/// frame small the other way: the page stuck out of the card (8c0d43891).
///
/// How the mask follows: it is the card's `mask` view, anchored at its
/// top-left, and it takes the card's bounds the moment they are set — inside
/// the animation block that set them, so UIKit gives it the same animation
/// (`follow`). The rim is a subview resized with its host the same way
/// (autoresizing, which UIKit runs inside the animation block too). What the
/// display link still sets per frame is only the corner's drawing, whose
/// radius and exponent change by a fraction of a point a frame.
public enum ZoomOutlineLayers {
    /// Masks `view` to `corner` at its own bounds; nil takes the outline's
    /// mask off (a mask of anyone else's is left alone).
    @MainActor
    public static func mask(_ view: UIView, corner: ZoomOutlineCorner?) {
        guard let corner else {
            if let mask = view.mask as? ZoomOutlineMaskView {
                mask.stopFollowing()
                view.mask = nil
            }
            return
        }
        let mask: ZoomOutlineMaskView
        if let existing = view.mask as? ZoomOutlineMaskView {
            mask = existing
        } else {
            mask = ZoomOutlineMaskView(frame: .zero)
            mask.follow(view)
            view.mask = mask
        }
        mask.draw(corner, scale: scale(of: view), stroke: nil)
    }

    /// Draws a rim of `width` along `corner`'s outline, inside it, on `host`
    /// — the outline's own edge, where a border would follow a circular
    /// corner and leave the tile's diagonal bare; nil takes it off.
    @MainActor
    public static func stroke(_ host: UIView, corner: ZoomOutlineCorner?, width: CGFloat, color: CGColor?) {
        let existing = host.subviews.first { $0 is ZoomOutlineStrokeView } as? ZoomOutlineStrokeView
        guard let corner, width > 0, let color else {
            existing?.removeFromSuperview()
            return
        }
        let stroke = existing ?? ZoomOutlineStrokeView(frame: .zero)
        if stroke.superview !== host {
            UIView.performWithoutAnimation {
                stroke.frame = host.bounds
            }
            stroke.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            host.addSubview(stroke)
        }
        stroke.draw(corner, scale: scale(of: host), stroke: (width, color))
    }

    @MainActor
    private static func scale(of view: UIView) -> CGFloat {
        let scale = view.traitCollection.displayScale
        return scale > 0 ? scale : 3
    }

    /// The nine-slice drawing of `corner`: the outline of a box `2r + 2`
    /// across, its corners fixed at `r` and its 2-pt middle stretched to the
    /// card's size — filled for a mask, stroked `width` inside for a rim
    /// (twice it, centred on the edge; the box keeps the inner half).
    static func image(
        corner: ZoomOutlineCorner, scale: CGFloat, stroke: (width: CGFloat, color: CGColor)?
    ) -> UIImage {
        let radius = corner.radius
        let side = 2 * radius + 2
        let size = CGSize(width: side, height: side)
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        let path = ZoomRestingOutline.path(size: size, radius: radius, exponent: corner.exponent)
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let cg = context.cgContext
            cg.addPath(path)
            if let stroke {
                cg.setStrokeColor(stroke.color)
                cg.setLineWidth(stroke.width * 2)
                cg.strokePath()
            } else {
                cg.setFillColor(UIColor.black.cgColor)
                cg.fillPath()
            }
        }
        let caps = UIEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        return image.resizableImage(withCapInsets: caps, resizingMode: .stretch)
    }
}

/// A nine-slice outline drawing, redrawn only when its corner changes by more
/// than a screen shows (`ZoomOutlineCorner.drawingKey`).
@MainActor
public class ZoomOutlineSliceView: UIImageView {
    /// The corner drawn, at its drawing's precision.
    public private(set) var corner: ZoomOutlineCorner?
    private var drawnColor: CGColor?
    private var drawnWidth: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        // Its frame's origin never moves: only its bounds animate, with the
        // card's.
        layer.anchorPoint = .zero
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func draw(_ corner: ZoomOutlineCorner, scale: CGFloat, stroke: (width: CGFloat, color: CGColor)?) {
        let key = corner.drawingKey
        let sameStroke = stroke.map { $0.width == drawnWidth && $0.color == drawnColor } ?? (drawnColor == nil)
        guard key != self.corner || !sameStroke || image == nil else { return }
        self.corner = key
        drawnWidth = stroke?.width ?? 0
        drawnColor = stroke?.color
        image = ZoomOutlineLayers.image(corner: key, scale: scale, stroke: stroke)
    }
}

/// The outline's mask: the card's `mask` view, at the card's bounds in every
/// frame (see `ZoomOutlineLayers`).
@MainActor
public final class ZoomOutlineMaskView: ZoomOutlineSliceView {
    private var observation: NSKeyValueObservation?

    /// Takes `host`'s bounds now and every time they are set: a set inside an
    /// animation block reaches this observer inside the same block, so the
    /// mask's bounds get the very animation the card's got — same curve, same
    /// start, scrubbed and reversed with it.
    func follow(_ host: UIView) {
        stopFollowing()
        UIView.performWithoutAnimation { take(host.layer.bounds) }
        observation = host.layer.observe(\.bounds, options: [.new]) { [weak self] layer, _ in
            let bounds = layer.bounds
            MainActor.assumeIsolated { self?.take(bounds) }
        }
    }

    func stopFollowing() {
        observation?.invalidate()
        observation = nil
    }

    private func take(_ bounds: CGRect) {
        let frame = CGRect(origin: bounds.origin, size: bounds.size)
        if self.frame != frame { self.frame = frame }
    }
}

/// The outline's rim, resized with its host.
@MainActor
public final class ZoomOutlineStrokeView: ZoomOutlineSliceView {}
