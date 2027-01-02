import UIKit

/// The blur at the foot of the screen: the mirror of `StatusBarBlurView`.
/// Full strength at the screen's bottom edge, easing out to nothing upward,
/// exactly as tall as the status band at the top (62pt on an iPhone 18 Pro).
/// Asked for on 2026-10-12 (#1002), with the height "symmetric to the top".
///
/// ## Why UIKit's bottom edge effect, and how it is reached
///
/// Like the top band, it is UIKit's own scroll edge effect on an empty, inert
/// scroll view — never a hand-built frost (the 2026-09-22 lesson: a masked
/// material reads as non-native). Getting the bottom one took three findings,
/// all measured on iOS 27 (2026-10-12):
///
/// - **A bottom edge draws nothing on its own.** The top band exists because
///   the status bar sits over the scroll view's top edge; nothing plays that
///   part at the bottom, so UIKit never even creates the bottom effect view.
///   A view registered with `UIScrollEdgeElementContainerInteraction` over
///   the bottom edge is what makes it: here `pocket`, at the foot.
/// - **The container must hold content.** An empty one, or one holding a
///   bare view or `UIControl`, still drew nothing; a `UILabel` does, even
///   with clear text. `element` is that label: one space, clear ink, hidden
///   from VoiceOver.
/// - **`.soft` is the gradient.** `.automatic` and `.hard` drew a flat tinted
///   band with a hard top edge over the pocket; `.soft` draws a variable blur
///   plus a half-opacity gaussian, both masked full at the bottom and easing
///   to nothing — the top band's look, upside down. Its height is
///   `softEdgeHeight` (60pt) whatever the pocket's height, so the scroll view
///   is scaled vertically, about its bottom edge, by `statusBand /
///   softEdgeHeight` to make it the status band's height. (Mirroring the top
///   band with a flip transform was tried first: UIKit sees the flip and
///   resolves the effect to nothing.)
///
/// ## Why in each navigation controller, not in the window
///
/// The top band lies over everything because nothing of the app's own is
/// drawn in the status band. The bottom 62pt hold the app's chrome: the tab
/// bar, a pushed screen's floating toolbar (the snap feed's), the bottom
/// accessory. A band over them blurred them (filmed: the tab bar's labels
/// smeared). So the band sits UNDER the chrome and OVER the screens: one per
/// navigation controller, inserted directly above its content
/// (`UINavigationTransitionView`, the first subview), below its navigation
/// bar and toolbar — and the tab bar, drawn by the tab bar controller over
/// the whole navigation controller, stays above it too. Like the top band it
/// belongs to no screen: pushes and pops slide the screens under it.
///
/// Installed in the four tab stacks (`MainTabCoordinator`), the Rewards sheet
/// (`WalletSheetViewController`) and the notifications drawer
/// (`NotificationsDrawer`).
///
/// ## The screen declares how far up it reaches (#2947, the owner 2026-12-15)
///
/// Beside its ground (`GroundedScreen`) and its top edge
/// (`applyTopEdge(for:)`), a screen declares its bottom edge
/// (`BottomEdgeDeclaring`, `ScreenBottomEdge`): `.standard` by default —
/// this band, as above — or `.behind(view, margin:)`. Its stack applies it
/// as it pushes, pops, is re-set and appears (`follow(_:alongside:)`,
/// from `ChevronBackNavigationController`). Behind a view, the screen gets
/// a band of its OWN (`reach(behind:margin:in:)`), the view's bottom
/// subview: under the view, so what is in the view stays sharp on it, and
/// carried by it — it moves, fades, hides and leaves with the view and its
/// screen. The stack's band then goes to strength 0 alongside the
/// transition (back to 1 under a pushed standard screen, an interactive
/// pop's finger driving it): the two cross, never a jump.
/// Over a bar of the screen's own that wears its edge (`.underOwnBar`, a
/// conversation's writing row), the stack's band goes the same way, and
/// nothing takes its place. `BottomEdgeGuardTests` lists the screens that
/// declare anything else than standard.
///
/// ## Behind a view: the view is the edge's element (measured 2026-12-15)
///
/// The issue gave two tries, in order (iOS 27 simulator, iPhone 18 Pro,
/// the map's people row, 72 pt tall, its top 163 pt above the foot; band
/// heights read by `-status-bar-blur-audit`'s `bottom=`, the blur's
/// strength by the detail left of a dense test map, 1 = sharp):
///
/// 1. **The view registered as the element** (its
///    `UIScrollEdgeElementContainerInteraction` on this band's inert scroll
///    view), `.soft`, unscaled: the effect SIZES TO THE VIEW now — 153 pt,
///    its top 10 pt under the row's top — where the clear pocket, 179 pt
///    tall in the same build, still drew 60 (the 2026-10-12 cap). And it
///    is the stronger blur: 0.09–0.16 of the detail left up to 80 pt,
///    0.24–0.31 from 80 to 100 (the names' baseline is at 96), 0.52 at
///    100–110, sharp from ~120 pt.
/// 2. **The pocket's effect stretched** about its foot to the same 179 pt
///    (×2.98): the 60 pt effect's own weaker blur (0.35–0.42 under 40 pt,
///    as the standard band's), 0.87–1.0 behind the names — the map's
///    lines still ran under the letters.
///
/// **Kept: 1, the most native**, with the declared margin applied on top as
/// a stretch about the foot (`stretch(reach:margin:)`: the band's reach
/// over the view's own). Measured with the map's 32 pt (×1.2 nominal): the
/// effect grew 153 → 165 pt and its fade reached ~8 pt higher; the full
/// part did not move (0.10–0.17 up to 80 pt, 0.25–0.31 at the names'
/// baseline). UIKit sizes the soft effect as its own 60 pt — which the
/// stretch scales — plus a part set by the element, which it does not: so
/// a margin lengthens the fade upward and never lifts the full strength,
/// which stays ~10 pt under the view's bottom edge. `.hard` /
/// `.automatic` were not tried: the flat tinted band with a hard top edge
/// set aside on 2026-10-12.
///
/// ## What may sit on it
///
/// ⚠️ CONTENT THAT MUST READ SHARP ENDS ABOVE THE BAND (#1995). A list that
/// scrolls under it is its job; a FITTED height that stops on its last
/// control is not — the Rewards sheet's collapsed detent left the Claim
/// button's lower 20 pt in the blur. Whoever fits a height reads
/// `bandHeight(in:)` and `clearance(band:bottomInset:gap:)`, the band's own
/// measure, so the two can never disagree.
///
/// ## Light and dark
///
/// Follows the stack's style — a screen's own band, its screen's. The snap
/// feed lends its settled page's style to the stack's band as it does to the
/// top band (`lendStyle(_:from:)`). (Not folded into the declaration: the
/// loan changes with each settled page while the screen stays on top, and
/// it lends both bands at once; a declaration is read as the screen joins
/// or returns. Left for a follow-up of #2947.)
///
/// ## The keys leaving (#3178)
///
/// ⚠️ UIKIT CAN RAISE THE EFFECT WHILE THE KEYS ARE UP, AND LEAVE IT THERE
/// (iOS 27.2). In the reader, as a page's comments panel mounted under the
/// open keyboard, every bottom edge effect on the screen went up by its own
/// height: this one from 894…956 to 704…828 pt. The keys gone, it stayed, over
/// the caption and the author. It takes a first keyboard slow to come (a fresh
/// install, a restart). A layout pass of the empty scroll view places it again:
/// as the keys leave, before they uncover it, and once they have left
/// (`placeAgain`).
///
/// ## Touches, VoiceOver, tap-to-top
///
/// None: the band, its scroll view and its label take no touch, are hidden
/// from VoiceOver, and the scroll view never answers the status-bar tap
/// (`InertEdgeScrollView`).
///
/// Verify with `-status-bar-blur-audit`: each frame prints the bottom band's
/// height (`bottom=`) next to the top one's.
public final class BottomEdgeBlurView: UIView {

    /// Inserts the band into `navigationController`'s view, directly above
    /// its content; a no-op when it already carries one. Returns the band.
    @discardableResult
    public static func install(in navigationController: UINavigationController) -> BottomEdgeBlurView {
        if let existing = installed(in: navigationController) { return existing }
        let band = BottomEdgeBlurView()
        let root = navigationController.view!
        band.frame = root.bounds
        band.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        // Index 0 is the content (`UINavigationTransitionView`); the bar
        // above it, and the toolbar UIKit adds later, stay over the band.
        root.insertSubview(band, at: min(1, root.subviews.count))
        return band
    }

    /// The band `navigationController` carries, if any.
    public static func installed(in navigationController: UINavigationController?) -> BottomEdgeBlurView? {
        navigationController?.viewIfLoaded?.subviews.lazy
            .compactMap { $0 as? BottomEdgeBlurView }.first { !$0.tracksView }
    }

    // MARK: - The screen's declaration (#2947)

    /// How strong the stack's band is, 0…1: its effect's opacity, which
    /// UIKit honours (one offscreen pass while below 1). 1 under a
    /// `.standard` screen, 0 under one whose own band reaches behind a view.
    /// Kept as set, not read back from the opacity (single precision).
    public var strength: CGFloat = 1 {
        didSet {
            strength = min(max(strength, 0), 1)
            edgeScrollView.alpha = strength
        }
    }

    /// Applies `screen`'s declaration (`ScreenBottomEdge`), alongside
    /// `coordinator`'s transition: `.standard`, this band at full strength;
    /// `.behind(view, margin:)`, the screen's own band behind the view
    /// (`reach(behind:margin:in:)`) and this one at nothing; `.underOwnBar`,
    /// this one at nothing. A push from
    /// such a screen fades this band in as the next screen slides over, the
    /// pop back fades it out — an interactive one with the finger, and back
    /// if it is let go: the bottom edge never jumps.
    public func follow(_ screen: UIViewController?, alongside coordinator: UIViewControllerTransitionCoordinator?) {
        let target: CGFloat = switch screen?.declaredBottomEdge ?? .standard {
        case .standard: 1
        case .behind(let view, let margin):
            screen.flatMap { Self.reach(behind: view, margin: margin, in: $0) } == nil ? 1 : 0
        case .underOwnBar: 0
        }
        followEdgeStrength(of: edgeScrollView, from: strength, to: target, alongside: coordinator) { [weak self] in
            self?.strength = $0
        }
    }

    /// The band of `screen`, behind `view` (`ScreenBottomEdge.behind`):
    /// installed once, as `view`'s bottom subview, so it moves, fades, hides
    /// and leaves with the view — and with the screen, through a push, a pop
    /// or a tab swipe. Its frame reaches from the screen's foot to `margin`
    /// above the view's top, both by constraints, so a move animated through
    /// a layout pass (the tab bar's reveal) carries the band in the same
    /// animation. `view` itself is the edge's element (see "Behind a view").
    /// Nil while `view` is not in `screen`'s view.
    @discardableResult
    static func reach(behind view: UIView, margin: CGFloat, in screen: UIViewController) -> BottomEdgeBlurView? {
        // Loaded here if it is not yet: the push is about to load it anyway.
        screen.loadViewIfNeeded()
        guard view.isDescendant(of: screen.view), view !== screen.view else { return nil }
        if let band = view.subviews.lazy.compactMap({ $0 as? BottomEdgeBlurView }).first {
            band.reachTop?.constant = -margin
            band.margin = margin
            band.setNeedsLayout()
            return band
        }
        let band = BottomEdgeBlurView()
        band.trackedView = view
        band.margin = margin
        band.translatesAutoresizingMaskIntoConstraints = false
        view.insertSubview(band, at: 0)
        let top = band.topAnchor.constraint(equalTo: view.topAnchor, constant: -margin)
        band.reachTop = top
        NSLayoutConstraint.activate([
            top,
            band.bottomAnchor.constraint(equalTo: screen.view.bottomAnchor),
            band.leadingAnchor.constraint(equalTo: screen.view.leadingAnchor),
            band.trailingAnchor.constraint(equalTo: screen.view.trailingAnchor)
        ])
        return band
    }

    /// A band of `bar`'s own, under it in the view it stands in: for a screen
    /// whose pages slide beneath a bar that stays, and carry their own blur away
    /// with them (#3263). `strength` says how much of it shows; nothing at first.
    public static func stand(under bar: UIView) -> BottomEdgeBlurView? {
        guard let container = bar.superview else { return nil }
        let band = BottomEdgeBlurView()
        band.trackedView = bar
        band.strength = 0
        band.translatesAutoresizingMaskIntoConstraints = false
        container.insertSubview(band, belowSubview: bar)
        let top = band.topAnchor.constraint(equalTo: bar.topAnchor)
        band.reachTop = top
        NSLayoutConstraint.activate([
            top,
            band.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            band.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            band.trailingAnchor.constraint(equalTo: container.trailingAnchor)
        ])
        return band
    }

    /// The view a screen's own band lies behind, and registers over the
    /// edge; nil for a stack's band.
    private(set) weak var trackedView: UIView?
    /// Whether this band is a screen's own, behind a view: its height is its
    /// frame's, which its constraints keep on the view.
    var tracksView: Bool { reachTop != nil }
    /// How far above the view's top it reaches.
    private(set) var margin: CGFloat = 0
    private var reachTop: NSLayoutConstraint?

    // MARK: - Arithmetic

    /// The height of UIKit's `.soft` bottom edge effect, whatever the
    /// pocket's height (measured on iOS 27, iPhone 18 Pro, 2026-10-12).
    static let softEdgeHeight: CGFloat = 60

    /// The height the band draws in `window`: its status band — 62 pt on an
    /// iPhone with a Dynamic Island, 20 pt on an SE, 0 with none (landscape).
    /// `layoutSubviews` draws exactly this.
    public static func bandHeight(in window: UIWindow?) -> CGFloat {
        max(0, window?.safeAreaInsets.top ?? 0)
    }

    /// What a fitted height must leave under its last control so that the
    /// control ends `gap` above the band: the band's part over the bottom
    /// safe area (which a sheet's custom detent already excludes), plus the
    /// gap.
    public static func clearance(band: CGFloat, bottomInset: CGFloat, gap: CGFloat) -> CGFloat {
        max(0, band - max(0, bottomInset)) + gap
    }

    /// The vertical scale that makes the soft effect `statusBandHeight` tall.
    /// Zero hides the band (no status band: landscape).
    public static func scale(statusBandHeight: CGFloat) -> CGFloat {
        max(0, statusBandHeight) / softEdgeHeight
    }

    /// Behind a view (#2947): UIKit sizes the soft effect to the view, its
    /// element; this stretch about the foot reaches `margin` higher — the
    /// band's reach (foot to `margin` above the view) over the view's own
    /// (foot to the view's top). 1 with no margin, 0 with no reach. UIKit
    /// scales only its own 60 pt of it: measured, a nominal ×1.2 grew the
    /// effect by ×1.08, all of it in the fade (see "Behind a view").
    public static func stretch(reach: CGFloat, margin: CGFloat) -> CGFloat {
        guard reach > 0 else { return 0 }
        let own = reach - max(0, margin)
        return own > 0 ? reach / own : 1
    }

    // MARK: - Style

    /// Who lent the band its current style, if anyone.
    private(set) weak var styleLender: AnyObject?

    /// Makes the band wear `style` on behalf of `lender`; the latest lender
    /// wins. Same contract as `StatusBarBlurView.lendStyle(_:from:)`.
    public func lendStyle(_ style: UIUserInterfaceStyle, from lender: AnyObject) {
        styleLender = lender
        if overrideUserInterfaceStyle != style { overrideUserInterfaceStyle = style }
    }

    /// Hands the band back to the stack's style — only if `lender` is still
    /// the one that lent it.
    public func returnStyle(from lender: AnyObject) {
        guard styleLender === lender else { return }
        styleLender = nil
        overrideUserInterfaceStyle = .unspecified
    }

    // MARK: - View

    /// The empty scroll view whose bottom edge effect IS the blur.
    let edgeScrollView: UIScrollView = InertEdgeScrollView()
    /// Registered over the scroll view's bottom edge, so UIKit draws it.
    let pocket = UIView()
    /// The content the pocket must hold for the effect to be drawn.
    let element = UILabel()
    private var configuredEdges = false

    /// `keys` says when the keyboard leaves; a test's own centre.
    init(keys: NotificationCenter = .default) {
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        accessibilityElementsHidden = true
        edgeScrollView.layer.anchorPoint = CGPoint(x: 0.5, y: 1)
        addSubview(edgeScrollView)
        pocket.isUserInteractionEnabled = false
        pocket.accessibilityElementsHidden = true
        element.text = " "
        element.textColor = .clear
        element.isAccessibilityElement = false
        pocket.addSubview(element)
        addSubview(pocket)
        for name in [UIResponder.keyboardWillHideNotification, UIResponder.keyboardDidHideNotification] {
            keys.addObserver(self, selector: #selector(keysLeave), name: name, object: nil)
        }
    }

    @objc private func keysLeave() {
        // After this turn's layout, in which the bars on the keys move down.
        DispatchQueue.main.async { [weak self] in self?.placeAgain() }
    }

    /// Has UIKit place the effect again, for the bars as they stand now.
    ///
    /// ⚠️ WITHOUT ANIMATION: left to the keys' own, a band already in its
    /// place slid by a hundred points at every close.
    func placeAgain() {
        guard window != nil else { return }
        UIView.performWithoutAnimation {
            edgeScrollView.setNeedsLayout()
            edgeScrollView.layoutIfNeeded()
        }
        #if DEBUG
        debugPlacedAgain += 1
        #endif
    }

    #if DEBUG
    /// How many times the effect was placed again. Tests.
    private(set) var debugPlacedAgain = 0
    #endif

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    public override func didMoveToWindow() {
        super.didMoveToWindow()
        // ⚠️ On window attach, not in `init`: touching an edge effect
        // materialises Liquid Glass machinery (see `StatusBarBlurView`).
        if window != nil, !configuredEdges {
            configuredEdges = true
            edgeScrollView.topEdgeEffect.isHidden = true
            edgeScrollView.leftEdgeEffect.isHidden = true
            edgeScrollView.rightEdgeEffect.isHidden = true
            edgeScrollView.bottomEdgeEffect.style = .soft
            let interaction = UIScrollEdgeElementContainerInteraction()
            interaction.scrollView = edgeScrollView
            interaction.edge = .bottom
            // Behind a view, the view is the element: UIKit sizes the soft
            // effect to it (#2947). Otherwise the clear pocket at the foot.
            (trackedView ?? pocket).addInteraction(interaction)
        }
        setNeedsLayout()
    }

    public override func safeAreaInsetsDidChange() {
        super.safeAreaInsetsDidChange()
        setNeedsLayout()
    }

    /// The height this band draws: the status band's, or — a screen's own,
    /// behind a view — its whole frame.
    var drawnHeight: CGFloat {
        tracksView ? max(0, bounds.height) : Self.bandHeight(in: window)
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        let band = drawnHeight
        // ⚠️ `softEdgeHeight` is measured on iOS 27 (iPhone 18 Pro); check
        // `-status-bar-blur-audit`'s `bottom=` against `h=` on a new OS or
        // device class.
        let scale = tracksView
            ? Self.stretch(reach: band, margin: margin)
            : Self.scale(statusBandHeight: band)
        isHidden = scale <= 0
        if styleLender == nil, overrideUserInterfaceStyle != .unspecified {
            overrideUserInterfaceStyle = .unspecified
        }
        guard scale > 0 else { return }
        // Scaled about its bottom edge (anchor at the foot), so the effect
        // ends exactly at the screen's bottom and rises `band` points — or,
        // behind a view, the margin more than UIKit sizes it to the view.
        let transform = CGAffineTransform(scaleX: 1, y: scale)
        if edgeScrollView.bounds.size != bounds.size || edgeScrollView.transform != transform {
            edgeScrollView.transform = .identity
            edgeScrollView.bounds = CGRect(origin: edgeScrollView.bounds.origin, size: bounds.size)
            edgeScrollView.center = CGPoint(x: bounds.midX, y: bounds.maxY)
            edgeScrollView.transform = transform
        }
        // "Scrolled" over empty content both ways, so the effect shows.
        let size = CGSize(width: bounds.width, height: bounds.height * 3)
        if edgeScrollView.contentSize != size { edgeScrollView.contentSize = size }
        let offset = CGPoint(x: 0, y: bounds.height)
        if edgeScrollView.contentOffset != offset { edgeScrollView.contentOffset = offset }
        // Taller than the effect, so its height is UIKit's cap and nothing
        // of the pocket's own.
        pocket.frame = CGRect(x: 0, y: bounds.maxY - band, width: bounds.width, height: band)
        element.frame = pocket.bounds
    }
}
