import UIKit

/// UIKit's own soft edge under a titled bar, for a screen whose content is no
/// scroll view: the map (#3240). The one every titled list wears
/// (`prefersSoftTopEdge`), drawn for an empty scroll view the screen declares
/// as its content (`InertEdgeScrollView`): it never scrolls, takes no touch
/// and says nothing to VoiceOver.
///
/// ⚠️ In the screen, never in the window: UIKit sizes the edge from the bar of
/// the stack the screen is in, and it leaves with the screen.
public final class SoftBarEdgeView: UIView {
    let edgeScrollView = InertEdgeScrollView()
    private weak var screen: UIViewController?

    /// Lays the edge over `screen`'s content, under `chrome`.
    @discardableResult
    public static func install(in screen: UIViewController, below chrome: UIView) -> SoftBarEdgeView {
        let edge = SoftBarEdgeView(frame: screen.view.bounds)
        edge.screen = screen
        edge.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        edge.isUserInteractionEnabled = false
        edge.accessibilityElementsHidden = true
        edge.addSubview(edge.edgeScrollView)
        screen.view.insertSubview(edge, belowSubview: chrome)
        screen.setContentScrollView(edge.edgeScrollView, for: .top)
        return edge
    }

    /// Takes it away: the bar stands on the bare content again.
    public func remove() {
        if screen?.contentScrollView(for: .top) === edgeScrollView { screen?.setContentScrollView(nil, for: .top) }
        removeFromSuperview()
    }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // On window attach: touching an edge effect is not free on a headless
        // runner (`prefersClearTopEdge`).
        guard window != nil else { return }
        edgeScrollView.prefersSoftTopEdge(keepsContentBelowFade: false)
        edgeScrollView.bottomEdgeEffect.isHidden = true
        edgeScrollView.leftEdgeEffect.isHidden = true
        edgeScrollView.rightEdgeEffect.isHidden = true
        setNeedsLayout()
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        edgeScrollView.standScrolled(in: bounds)
    }
}
