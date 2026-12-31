import DesignSystem
import UIKit

/// A collection view that goes sideways and leaves the screen's leading strip to
/// the way back, as `HorizontalPagerView` and the carousel do: one strip,
/// `PagedScreenDismissalPolicy.edgeZone`. Up and down is its own from anywhere.
public final class EdgeYieldingCollectionView: UICollectionView {
    /// Off for a list that only goes up and down: it has no drag to give up.
    public var yieldsLeadingEdge = false

    override public func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        if yieldsLeadingEdge, let window, recognizer === panGestureRecognizer {
            // The drag's start: the finger has left the strip by now.
            let x = panGestureRecognizer.location(in: window).x - panGestureRecognizer.translation(in: window).x
            if Self.yields(fromX: x - window.bounds.minX, velocity: panGestureRecognizer.velocity(in: window)) {
                return false
            }
        }
        return super.gestureRecognizerShouldBegin(recognizer)
    }

    static func yields(fromX x: CGFloat, velocity: CGPoint) -> Bool {
        x <= PagedScreenDismissalPolicy.edgeZone && velocity.x > abs(velocity.y)
    }
}
