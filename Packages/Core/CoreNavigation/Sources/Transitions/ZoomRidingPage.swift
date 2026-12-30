import UIKit

/// AN ORDINARY SCREEN RIDING THE HERO'S WINDOW (#3229): the live page of a
/// destination whose page is its whole view, laid out once at full size and
/// drawn over the card at the card's frame, on every leg. The feed's own page
/// rides through `SnapPageGrab`, which also hands its picture to the card.
///
/// ⚠️ LAYER PROPERTIES, AND NO GEOMETRY. The contents are scaled by their
/// stage's `sublayerTransform`: their frames, their safe area, the keyboard
/// guide and every constraint stay as they are, so nothing reflows on the way.
/// UIKit animates it in an animation block on the block's own curve, as it
/// does a transform (measured 2026-12-30, iOS 27.2).
///
/// The window is the root view's mask; the root's background fills it at every
/// size. ⚠️ On the root, not on the stage: a `sublayerTransform` scales its own
/// layer's mask with the sublayers, and the page was cut twice (filmed).
@MainActor
public final class ZoomRidingPage {
    private unowned let view: ZoomStageView
    private var window: UIView?

    /// The page is riding: from the first pose to `end()`.
    public var isRiding: Bool { window != nil }

    public init(view: ZoomStageView) { self.view = view }

    /// The page at `state`, whose card is in the view's own coordinates.
    /// Interpolated by the caller's animation when it settles, else at once.
    public func ride(_ state: ZoomDismissState) {
        let bounds = view.bounds
        guard state.card.width > 0, state.card.height > 0, bounds.width > 0, bounds.height > 0 else { return }
        if state.isSettling {
            pose(state, in: bounds)
        } else {
            // Caught in flight: what a release left running would keep adding
            // itself to the held pose.
            strip(view.stage.layer, of: "sublayerTransform")
            window?.layer.removeAllAnimations()
            UIView.performWithoutAnimation { pose(state, in: bounds) }
        }
    }

    private func pose(_ state: ZoomDismissState, in bounds: CGRect) {
        let window = window ?? makeWindow()
        window.frame = state.card
        window.layer.cornerRadius = state.cornerRadius
        // It covers the window, its middle in the window's middle.
        let fill = max(state.card.width / bounds.width, state.card.height / bounds.height)
        view.stage.layer.sublayerTransform = CATransform3DConcat(
            CATransform3DMakeScale(fill, fill, 1),
            CATransform3DMakeTranslation(state.card.midX - bounds.midX, state.card.midY - bounds.midY, 0)
        )
    }

    private func makeWindow() -> UIView {
        let window = UIView()
        // Opaque: a mask reads its alpha.
        window.backgroundColor = .black
        window.layer.cornerCurve = .continuous
        view.wear(window)
        self.window = window
        return window
    }

    /// How much of the page shows. False while it is not riding.
    public func setOpacity(_ opacity: CGFloat) -> Bool {
        guard isRiding else { return false }
        view.alpha = opacity
        return true
    }

    /// The same over a whole present, on the render server; nil takes it off.
    public func animateOpacity(_ fade: CAKeyframeAnimation?) {
        view.layer.removeAnimation(forKey: Self.fadeKey)
        if isRiding, let fade { view.layer.add(fade, forKey: Self.fadeKey) }
    }

    /// The flight is over, on either outcome: the screen as it was.
    public func end() {
        guard isRiding else { return }
        window = nil
        view.wear(nil)
        strip(view.stage.layer, of: "sublayerTransform")
        view.layer.removeAnimation(forKey: Self.fadeKey)
        UIView.performWithoutAnimation {
            view.stage.layer.sublayerTransform = CATransform3DIdentity
            view.alpha = 1
        }
    }

    /// UIKit numbers the keys of the animations it stacks on one property.
    private func strip(_ layer: CALayer, of property: String) {
        for key in layer.animationKeys() ?? [] where key.hasPrefix(property) { layer.removeAnimation(forKey: key) }
    }

    private static let fadeKey = "words"
}

/// The root view of a screen that rides (`ZoomRidingPage`): what is added to
/// it stands on one full-size stage inside it, which is what the ride scales.
/// The screen goes on using it as any root view, its guides included.
public final class ZoomStageView: UIView {
    let stage = UIView()

    public override init(frame: CGRect) {
        super.init(frame: frame)
        stage.frame = bounds
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        keepsOwn { addSubview(stage) }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The mask the ride cuts the screen with; nil takes it off.
    func wear(_ window: UIView?) { keepsOwn { mask = window } }

    // ⚠️ UIKIT ADDS A MASK AS IT ADDS ANY SUBVIEW, through these same calls.
    // Redirected, the mask was left on the stage once the flight was over: it
    // drew nothing and took every touch, so no gesture closed the screen again
    // (filmed). What this view adds for itself stays its own.
    private var isKeepingOwn = false

    private func keepsOwn(_ add: () -> Void) {
        isKeepingOwn = true
        add()
        isKeepingOwn = false
    }

    public override func addSubview(_ view: UIView) {
        isKeepingOwn ? super.addSubview(view) : stage.addSubview(view)
    }

    public override func insertSubview(_ view: UIView, at index: Int) {
        isKeepingOwn ? super.insertSubview(view, at: index) : stage.insertSubview(view, at: index)
    }

    public override func insertSubview(_ view: UIView, aboveSubview sibling: UIView) {
        stage.insertSubview(view, aboveSubview: sibling)
    }

    public override func insertSubview(_ view: UIView, belowSubview sibling: UIView) {
        stage.insertSubview(view, belowSubview: sibling)
    }

    public override func bringSubviewToFront(_ view: UIView) { stage.bringSubviewToFront(view) }

    public override func sendSubviewToBack(_ view: UIView) { stage.sendSubviewToBack(view) }
}
