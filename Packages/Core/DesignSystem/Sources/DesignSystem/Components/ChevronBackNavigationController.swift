import UIKit

/// A navigation stack whose back buttons are the chevron alone (#727).
///
/// iOS labels the back button with the previous screen's title, or "Back"
/// when that title does not fit; the app shows neither, anywhere. Rather than
/// count on every pushed screen to set `backButtonDisplayMode`, the stack
/// sets it on every screen it holds — the mode is read from the screen BELOW
/// the one showing, so each screen is marked as it joins the stack.
///
/// No delegate: a navigation delegate costs bar-hiding screens their
/// full-surface back swipe (see `NativePopGestureEnabler`), so the marking
/// rides the push and set calls instead — through `screenJoins(_:)`, which a
/// subclass extends (CoreNavigation's `ArbitratedNavigationController` gives
/// each screen's back button to the stack's arbiter, #1144).
open class ChevronBackNavigationController: UINavigationController {
    override public init(rootViewController: UIViewController) {
        super.init(rootViewController: rootViewController)
        screenJoins(rootViewController)
    }

    override public init(nibName nibNameOrNil: String?, bundle nibBundleOrNil: Bundle?) {
        super.init(nibName: nibNameOrNil, bundle: nibBundleOrNil)
    }

    public convenience init() {
        self.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    public required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) is not supported") }

    override open func pushViewController(_ viewController: UIViewController, animated: Bool) {
        topViewController.map(screenJoins)
        screenJoins(viewController)
        super.pushViewController(viewController, animated: animated)
        followScreenEdges()
    }

    override open func popViewController(animated: Bool) -> UIViewController? {
        let popped = super.popViewController(animated: animated)
        followScreenEdges()
        return popped
    }

    override open func popToRootViewController(animated: Bool) -> [UIViewController]? {
        let popped = super.popToRootViewController(animated: animated)
        followScreenEdges()
        return popped
    }

    override open func popToViewController(_ viewController: UIViewController, animated: Bool) -> [UIViewController]? {
        let popped = super.popToViewController(viewController, animated: animated)
        followScreenEdges()
        return popped
    }

    override open func viewIsAppearing(_ animated: Bool) {
        super.viewIsAppearing(animated)
        followScreenEdges()
    }

    override open func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        // A screen whose declared view was not laid in yet when the stack
        // appeared gets its band now (#2947).
        followBottomEdge()
    }

    override open func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        handBackStatusBand()
    }

    // MARK: - The status bar's ink (#3129)

    /// The status bar's ink while a screen of this stack lends the bars its
    /// look; nil leaves it to UIKit.
    ///
    /// ⚠️ SAID HERE, NOT BY THE SCREEN. A navigation controller whose bar
    /// shows answers for the status bar itself and never asks its top screen:
    /// a `preferredStatusBarStyle` on the screen changed nothing (traced on
    /// iOS 27.2).
    public var lentStatusBarStyle: UIStatusBarStyle? {
        didSet {
            guard lentStatusBarStyle != oldValue else { return }
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    override open var preferredStatusBarStyle: UIStatusBarStyle {
        lentStatusBarStyle ?? super.preferredStatusBarStyle
    }

    override open var childForStatusBarStyle: UIViewController? {
        lentStatusBarStyle == nil ? statusBarAnswerer ?? super.childForStatusBarStyle : nil
    }

    /// The look UIKit starts from when the ink is its own to pick, while a
    /// screen lends one; nil: this stack's.
    ///
    /// ⚠️ UIKIT STARTS FROM THE APPEARANCE, THEN READS THE PICTURE (#3154).
    /// Handed a white clock over a dark picture, on a light device, it went
    /// to black first: the clock was out for 0.4 to 0.7 s, then came back
    /// (filmed on iOS 27.2).
    public var statusBarStartingLook: UIUserInterfaceStyle? {
        didSet {
            guard statusBarStartingLook != oldValue else { return }
            statusBarAnswerer?.view.removeFromSuperview()
            statusBarAnswerer = statusBarStartingLook.map(StatusBarAnswerer.init)
            if let answerer = statusBarAnswerer {
                view.addSubview(answerer.view)
                answerer.view.updateTraitsIfNeeded()
            }
            setNeedsStatusBarAppearanceUpdate()
        }
    }

    private var statusBarAnswerer: StatusBarAnswerer?

    // MARK: - The screen's edges (#2827, #2947)

    /// The window's status band and this stack's bottom band follow the
    /// screen on top, alongside the transition that brings it.
    private func followScreenEdges() {
        followStatusBand()
        followBottomEdge()
    }

    /// This stack's bottom band takes the declaration of its screen on top
    /// (`ScreenBottomEdge`, #2947): the status band's height, or a band of
    /// the screen's own behind a view, the stack's faded out alongside the
    /// push or the pop — an interactive pop's finger included.
    private func followBottomEdge() {
        BottomEdgeBlurView.installed(in: self)?.follow(topViewController, alongside: transitionCoordinator)
    }

    // MARK: - The status band's strength (#2827, the owner 2026-12-11)

    /// The strength the band had under this stack, kept while the stack is
    /// presented full screen over it, handed back as it is dismissed.
    private var statusBandStrengthBeneath: CGFloat?

    /// Whether this stack's screen on top sets the window's status band:
    /// a stack in front — nothing presented over it — that is the app's own
    /// (a tab's, the drawer's) or presented over the whole screen. A sheet
    /// leaves the band, which lies over what its presenter shows behind the
    /// clock, at its presenter's strength.
    var setsStatusBand: Bool {
        guard presentedViewController == nil else { return false }
        guard presentingViewController != nil else { return true }
        return modalPresentationStyle == .fullScreen || modalPresentationStyle == .overFullScreen
    }

    /// The window's status band takes the strength the screen on top states
    /// (`StatusBandDeclaring`), alongside the push, the pop — an interactive
    /// one's finger included — or the appearance that brings it.
    private func followStatusBand() {
        guard setsStatusBand, let band = StatusBarBlurView.installed(in: view.window) else { return }
        if presentingViewController != nil, statusBandStrengthBeneath == nil {
            statusBandStrengthBeneath = band.strength
        }
        band.follow(topViewController, alongside: transitionCoordinator)
    }

    /// A full-screen stack going away gives the band back the strength it
    /// found — an `.overFullScreen` presenter is never told it reappears.
    private func handBackStatusBand() {
        guard isBeingDismissed, let beneath = statusBandStrengthBeneath,
              let band = StatusBarBlurView.installed(in: view.window) else { return }
        statusBandStrengthBeneath = nil
        band.follow(strength: beneath, alongside: transitionCoordinator)
    }

    override open var viewControllers: [UIViewController] {
        didSet { viewControllers.forEach(screenJoins) }
    }

    override open func setViewControllers(_ viewControllers: [UIViewController], animated: Bool) {
        viewControllers.forEach(screenJoins)
        super.setViewControllers(viewControllers, animated: animated)
        followScreenEdges()
    }

    /// Every screen, as it joins the stack (and again when it is re-set):
    /// the chevron alone, and the ground it declares (`GroundedScreen`,
    /// #2901) — the one place a pushed screen or a tab's root is put on its
    /// level.
    open func screenJoins(_ viewController: UIViewController) {
        Self.markChevronOnly(viewController)
        ScreenGroundRule.current.dress(viewController)
    }

    /// The back button `viewController` lends the screen pushed over it:
    /// the chevron, no title.
    public static func markChevronOnly(_ viewController: UIViewController) {
        viewController.navigationItem.backButtonDisplayMode = .minimal
    }
}
