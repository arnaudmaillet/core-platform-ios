import DesignSystem
import UIKit

/// The interactive switch to the tab beside (#2821): the neighbouring tab's
/// screen slides in beside the current one, following the finger, and lands
/// like a page change; a cancel springs back. With no neighbour that way the
/// screen rubber-bands alone.
///
/// - **A stage over the tabs' content, UNDER THE TAB BAR**, pure black
///   (#000000) in both modes: the gap and whatever a screen uncovers. The
///   native tab bar stays put above it, never snapshotted nor redrawn; its
///   selection changes AT THE RELEASE that commits (the owner's device
///   check, 2026-12-10), with its own animation, while the screens settle.
/// - **The current screen is a snapshot** on the stage: the live one stays
///   untouched under it, its gesture (the pager's pan, the map's edge) still
///   tracking the finger. **The neighbour is its live view**, lent to the
///   stage for the swipe, and it APPEARS for it: its appearance callbacks
///   run as it comes in, so the navigation bar shows what it shows on a
///   return — the inbox's stacked search field, which UIKit lays out but
///   never draws for a stack that has not appeared (the owner's device
///   check, 2026-12-10). A cancel makes it disappear again. At a committing
///   release it is stilled into a snapshot, disappears and goes back, and
///   its tab is selected in the same transaction: UIKit makes it appear in
///   place under the stage, balanced, while the stage settles on the
///   stills and goes.
/// - **Each screen wears the display's corner radius** (`ScreenGeometry`,
///   the continuous curve) from the start: black corners laid OVER it
///   (`TabSwitchCornerCaps`), never a clip. A clip renders the screen
///   offscreen, and the native glass inside it (the bar's items, the
///   inbox's search field) then samples nothing and draws black (the
///   owner's device check, 2026-12-10). On the black stage the two look the
///   same. The display already clips the outer corners, so only the seam's
///   show, and the corners go with the stage, with no visible jump.
/// - **The neighbour rides a frame that has the display's corners**
///   (`cornerConfiguration`, no clip), and stays at its own place inside it:
///   the frame moves, not the screen. A view whose corners are
///   `.containerConcentric()` — the profile's banner card — resolves them
///   against that frame exactly as against the display at rest; moved
///   across the stage by itself, it read square at the seam (the owner's
///   device check, 2026-12-10).
/// - **A `step` haptic the moment the swipe decides** (#2830, the owner's
///   one exception to silent page changes, `Haptic`): when the pull crosses
///   the point a release would land from, finger still down — once per
///   crossing, silent falling back under it — or, for a flick that commits
///   short of it, at that release. Never at the settle's end, never on a
///   cancel, never twice for one commit, never with no neighbour.
@MainActor
public final class TabSwitchTransition: PagerEndPullTarget {
    private let host: UIView
    private let tabBar: UIView?
    private let current: UIView
    private let neighbour: UIViewController?
    private let reducesMotion: () -> Bool
    /// Selects the neighbour's tab, at the commit.
    private let commit: () -> Void
    /// The switch is over, landed or not.
    private let finish: () -> Void

    private var stage: UIView?
    private var snapshot: UIView?
    /// The black corners over the current screen and over the neighbour.
    private var currentCaps: UIView?
    private var neighbourCaps: UIView?
    private var lent: Lent?
    /// The neighbour's still, once its live view went back to its tab at a
    /// committing release.
    private var neighbourStill: UIView?
    /// The frame the neighbour rides, with the display's corners.
    private var neighbourFrame: UIView?
    private var committed = false
    /// The haptic at the landing point (#2830).
    private let landing = PullThresholdFeedback(role: .step)
    private var end: PagerEnd = .leading
    private var distance: CGFloat = 0

    public init(
        host: UIView, tabBar: UIView?, current: UIView, neighbour: UIViewController?,
        reducesMotion: @escaping () -> Bool = { MotionPreference.reducesMotion },
        commit: @escaping () -> Void, finish: @escaping () -> Void
    ) {
        self.host = host
        self.tabBar = tabBar
        self.current = current
        self.neighbour = neighbour
        self.reducesMotion = reducesMotion
        self.commit = commit
        self.finish = finish
    }

    private var width: CGFloat { host.bounds.width }

    /// The window's status band, faded out while the stage is up (#2827).
    private weak var windowStatusBand: StatusBarBlurView?

    /// Each screen on the stage carries a status band of its own (#2827): it
    /// slides with its screen, and the black seam and its corners (over the
    /// bands) stay sharp; the window's, which would stay still over both,
    /// waits faded out until the stage goes. Each wears its screen's
    /// strength (`StatusBandDeclaring`).
    private func carryStatusBands(over snapshot: UIView) {
        let window = StatusBarBlurView.installed(in: host.window)
        StatusBarBlurView.install(over: snapshot).strength = window?.strength ?? 1
        if let frame = neighbourFrame {
            let top = (neighbour as? UINavigationController)?.topViewController ?? neighbour
            StatusBarBlurView.install(over: frame).strength = top?.declaredStatusBandStrength ?? 1
        }
        window?.alpha = 0
        windowStatusBand = window
    }
    private var hasNeighbour: Bool { lent != nil || neighbourStill != nil }

    public func beginEndPull(_ end: PagerEnd) -> Bool {
        guard stage == nil, current.window != nil else { return false }
        let snapshot = Self.still(of: current, afterScreenUpdates: false)
        self.end = end
        distance = 0
        let stage = UIView(frame: host.bounds)
        stage.backgroundColor = .black
        stage.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        let radius = ScreenGeometry.cornerRadius(behind: host)
        snapshot.frame = host.convert(current.bounds, from: current)
        stage.addSubview(snapshot)
        currentCaps = Self.caps(over: snapshot.frame, radius: radius, in: stage)
        if let neighbour {
            let view: UIView = neighbour.view
            lent = Lent(view: view)
            view.removeFromSuperview()
            view.isHidden = false
            let frame = UIView(frame: stage.bounds)
            frame.cornerConfiguration = .uniformCorners(radius: .fixed(radius))
            stage.addSubview(frame)
            view.frame = frame.bounds
            frame.addSubview(view)
            neighbourFrame = frame
            neighbourCaps = Self.caps(over: frame.frame, radius: radius, in: stage)
        }
        carryStatusBands(over: snapshot)
        insert(stage)
        if let neighbour, let view = lent?.view {
            // In the window first: the stack lays its bar out on appearing.
            neighbour.beginAppearanceTransition(true, animated: false)
            view.layoutIfNeeded()
            neighbour.endAppearanceTransition()
        }
        self.stage = stage
        self.snapshot = snapshot
        place(shift: 0)
        if hasNeighbour { landing.prepare() }
        return true
    }

    public func updateEndPull(_ end: PagerEnd, distance: CGFloat) {
        self.distance = distance
        place(shift: TabSwitchMotion.shift(distance: distance, width: width, hasNeighbour: hasNeighbour))
        guard hasNeighbour, !committed else { return }
        landing.update(
            pulled: TabSwitchMotion.progress(distance: distance, width: width),
            threshold: TabSwitchMotion.commitProgress, isTracking: true
        )
    }

    public func endEndPull(_ end: PagerEnd, velocity: CGFloat) {
        let lands = TabSwitchMotion.commits(
            distance: distance, width: width, velocity: velocity, hasNeighbour: hasNeighbour
        )
        // A flick that lands short of the point plays at its release.
        if lands, stage != nil { landing.commitWithoutCrossing() }
        settle(lands: lands, velocity: velocity)
    }

    public func cancelEndPull(_ end: PagerEnd) {
        settle(lands: false, velocity: 0)
    }

    // MARK: Moving

    private func place(shift: CGFloat) {
        guard let snapshot else { return }
        let origins = TabSwitchMotion.origins(shift: shift, width: width, end: end)
        snapshot.frame.origin.x = origins.current
        currentCaps?.frame.origin.x = origins.current
        neighbourFrame?.frame.origin.x = origins.neighbour
        neighbourCaps?.frame.origin.x = origins.neighbour
    }

    private func settle(lands: Bool, velocity: CGFloat) {
        guard stage != nil else { return finish() }
        let now = TabSwitchMotion.shift(distance: distance, width: width, hasNeighbour: hasNeighbour)
        let target = lands ? TabSwitchMotion.travel(width: width) : 0
        if lands { handOver() }
        let reduces = reducesMotion()
        let animator = UIViewPropertyAnimator(
            duration: TabSwitchMotion.settleDuration(reducesMotion: reduces),
            timingParameters: TabSwitchMotion.settle(
                reducesMotion: reduces, remaining: abs(target - now), velocity: lands ? velocity : -velocity
            )
        )
        animator.addAnimations { [weak self] in self?.place(shift: target) }
        animator.addCompletion { [weak self] _ in self?.tearDown(lands: lands) }
        animator.startAnimation()
    }

    /// A committing release: the neighbour's live view is stilled where it
    /// stands and goes back to its tab, and the tab is selected now — the
    /// bar's selection moves at the release, and UIKit lays the screen in
    /// place under the stage while the stills settle over it.
    private func handOver() {
        guard let lent, let frame = neighbourFrame else { return }
        // What is on screen now, as the render server has it: a fresh render
        // would draw the glass again, before it has sampled anything.
        let still = Self.still(of: lent.view, afterScreenUpdates: false)
        still.frame = lent.view.frame
        // In the frame, where the live view stood, under the corners.
        frame.insertSubview(still, aboveSubview: lent.view)
        neighbourStill = still
        giveBack(lent)
        self.lent = nil
        committed = true
        commit()
    }

    /// The neighbour's view back where it was, as it was — disappeared, so
    /// the tab's selection (or nothing) makes it appear again in balance.
    private func giveBack(_ lent: Lent) {
        if let neighbour {
            neighbour.beginAppearanceTransition(false, animated: false)
            neighbour.endAppearanceTransition()
        }
        lent.view.removeFromSuperview()
        lent.view.frame = lent.frame
        lent.view.isHidden = lent.hidden
        lent.superview?.addSubview(lent.view)
    }

    /// The switch is over: a cancelled neighbour goes back unselected, and
    /// the stage goes.
    private func tearDown(lands: Bool) {
        if let lent { giveBack(lent) }
        lent = nil
        if lands, !committed {
            committed = true
            commit()
        }
        stage?.removeFromSuperview()
        windowStatusBand?.alpha = 1
        windowStatusBand = nil
        stage = nil
        snapshot = nil
        neighbourStill = nil
        neighbourFrame = nil
        currentCaps = nil
        neighbourCaps = nil
        finish()
    }

    /// A still of `view`: the render server's snapshot, or — where it has
    /// none to give (a view not drawn yet, a test host) — the view drawn
    /// into an image.
    private static func still(of view: UIView, afterScreenUpdates: Bool) -> UIView {
        if let snapshot = view.snapshotView(afterScreenUpdates: afterScreenUpdates) { return snapshot }
        let image = UIGraphicsImageRenderer(bounds: view.bounds).image { _ in
            view.drawHierarchy(in: view.bounds, afterScreenUpdates: afterScreenUpdates)
        }
        let still = UIImageView(image: image)
        still.backgroundColor = view.backgroundColor
        return still
    }

    /// The neighbour's view as it was before the stage borrowed it.
    private struct Lent {
        let view: UIView
        let superview: UIView?
        let frame: CGRect
        let hidden: Bool

        init(view: UIView) {
            self.view = view
            superview = view.superview
            frame = view.frame
            hidden = view.isHidden
        }
    }

    // MARK: Stage

    /// Under the tab bar: below the host's child that holds it, or on top
    /// when the bar is not in the host (a hidden bar).
    private func insert(_ stage: UIView) {
        var holder = tabBar
        while let view = holder, view.superview !== host { holder = view.superview }
        if let holder {
            host.insertSubview(stage, belowSubview: holder)
        } else {
            host.addSubview(stage)
        }
    }

    /// Black corners over a screen's `frame` on the stage; none on a square
    /// display (radius 0: the gap alone marks the seam).
    private static func caps(over frame: CGRect, radius: CGFloat, in stage: UIView) -> UIView? {
        guard radius > 0 else { return nil }
        let caps = TabSwitchCornerCaps(radius: radius)
        caps.frame = frame
        stage.addSubview(caps)
        return caps
    }
}

/// Four black corners, the display's continuous curve cut out of each: laid
/// over a screen on the black stage, it looks clipped to the display's
/// corners without being clipped (`TabSwitchTransition`).
final class TabSwitchCornerCaps: UIView {
    private let radius: CGFloat
    private let shape = CAShapeLayer()

    init(radius: CGFloat) {
        self.radius = radius
        super.init(frame: .zero)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        shape.fillColor = UIColor.black.cgColor
        shape.fillRule = .evenOdd
        layer.addSublayer(shape)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func layoutSubviews() {
        super.layoutSubviews()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shape.frame = bounds
        let path = UIBezierPath(rect: bounds)
        path.append(UIBezierPath(roundedRect: bounds, cornerRadius: radius))
        shape.path = path.cgPath
        CATransaction.commit()
    }
}
