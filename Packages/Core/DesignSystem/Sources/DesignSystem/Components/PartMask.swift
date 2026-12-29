import UIKit

public extension UIView {
    /// Shows `part` of the view (its own space) at `opacity`, the rest as it
    /// is; 1 gives the view back whole. For a part something else stands on or
    /// draws meanwhile (#3215: the lines of a post under the reaction rail, a
    /// button's symbol without its count).
    ///
    /// ⚠️ It takes the layer's mask: not for a view that wears one already.
    func showPart(_ part: CGRect, opacity: CGFloat) {
        guard opacity < 1 else {
            if layer.mask is PartMaskLayer { layer.mask = nil }
            return
        }
        let mask = layer.mask as? PartMaskLayer ?? PartMaskLayer()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        // Past the view's edges, which may clip nothing.
        mask.show(part, opacity: opacity, in: bounds.insetBy(dx: -bounds.width, dy: -bounds.height))
        if layer.mask !== mask { layer.mask = mask }
        CATransaction.commit()
    }
}

/// Everything but a part, and that part as far as it shows.
private final class PartMaskLayer: CALayer {
    private let rest = CAShapeLayer()
    private let part = CALayer()

    override init() {
        super.init()
        rest.fillRule = .evenOdd
        part.backgroundColor = UIColor.black.cgColor
        sublayers = [rest, part]
    }

    /// Core Animation's copies, for the presentation.
    override init(layer: Any) { super.init(layer: layer) }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ rect: CGRect, opacity: CGFloat, in whole: CGRect) {
        let path = UIBezierPath(rect: whole)
        path.append(UIBezierPath(rect: rect))
        rest.path = path.cgPath
        part.frame = rect
        part.opacity = Float(max(0, opacity))
    }
}
