import DesignSystem
import UIKit

/// The reaction rail over the page (#3077), above the pressed ♥'s row, the post
/// left as it is (#3215, the owner: « laisser les contenus tel quel et faire
/// apparaitre la barre/rail d'emote sans toucher au layout du media »).
///
/// ```
///   ┌───────────────────────────────┐
///   │ the page, untouched           │ ← plays on; a tap anywhere outside the
///   │                               │   rail only closes, the ♥ and the
///   │                               │   comment field included
///   │ ╭───────────────────────────╮ │
///   │ │ ❤️ 😆 🔥 👏 😊 ⚡ …   (⌃) │ │ ← the rail (`ReactionRailView`), right
///   │ │ 309 1.2K 340 12 …         │ │   over the ♥'s row
///   │ ╰───────────────────────────╯ │
///   │ @author        ♡ 3  ☆ 1  ↗ 2  │ ← the row, as it is
///   │ (Add a comment…          ) ○  │
///   └───────────────────────────────┘
/// ```
///
/// - **In the window**, over everything: no page change, no swipe, no back
///   reaches the page while it is up. The press's own finger is the one touch
///   the page already had: it is taken from every recogniser of the page as
///   the rail opens (`takeHeldTouch(for:)`).
/// - **It never outlives its page** (`ReactionPageWatch`): popped, covered,
///   left for another tab or hidden with the app, the rail is gone at once.
/// - **Its look follows the pressed control's**: dark over the media page,
///   which is always dark; the text page's Light or Dark Mode.
/// - **Where everything stands** is one pure rule (`RailPlacement`), settled
///   at the opening: the rail, the library, the way it grows.
/// - **The ♥ stays in its row**, but under a library that grows down over it:
///   then it goes with the library's foot, its count with it
///   (`ReactionCarriedView`), and the page's own is hidden meanwhile.
/// - **What the rail covers may fade** (`Source.yielding`, a caption;
///   `Source.covered`, the lines
///   of a text right under it), and comes back as it leaves. Nothing else of
///   the page changes.
/// - **One pace** (#3088, `ReactionPace`, the app's sheet pace): every part
///   is a function of one share on one spring (`presence`,
///   `ReactionPresence`): open in 0.2 s, closed in 0.16 s, and taken over by
///   a finger at any frame.
/// - **❤️ is the page's like** (the owner, 2026-12-21): handed among the
///   items (`ReactionRailItem.isLike`), first; its tap — on the rail, or on
///   any ❤️ in the panel — goes to `onSelect` like any (the host likes) and
///   closes like any; `setLike` keeps its count and tint the page's.
/// - **The library** (#3078, `showsExpandButton`): the rail grows into the
///   emote keyboard's panel, its row the first row (`+Panel`), by a swipe the
///   way the arrow points — in step with the finger, the long press's own
///   included (`+Drag`) — or by the arrow's tap; the other way, back to the
///   rail, then to the post.
/// - **Closing**: a tap outside the rail or the library, VoiceOver's escape,
///   a reaction (`onSelect`, then the close once its pop has played), or
///   the swipe back. From the library it is the opening played back, on one
///   spring (`foldAway`).
@MainActor
public final class ReactionRailOverlay {
    /// The panel's first section: the post's reactions (#3078).
    static let panelTitle = "This post"
    /// The rail and the library stand this far inside the room.
    static let roomMargin: CGFloat = 8

    /// A tap on an emote, on the rail or in the panel: the reaction,
    /// counted already.
    public var onSelect: ((ReactionRailItem) -> Void)?
    /// The overlay is gone (closed by any path).
    public var onDismiss: (() -> Void)?
    /// The arrow, and the drag into the full panel (#3078).
    public var showsExpandButton = false
    /// A reaction is one per viewer (#3084, `-reaction-toggle`): a tap on an
    /// emote the viewer gave takes it back, on the rail and in the panel.
    public var togglesReactions = false
    public var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    public internal(set) var isPresented = false
    /// The full panel is up (#3078), grown or on its way.
    public internal(set) var isExpanded = false

    public let rail: ReactionRailView
    let carried = ReactionCarriedView()
    let arrow = ReactionArrowView()
    let host = ReactionRailOverlayView()
    let engine: EmoteEngine
    /// Where a pick in the panel is remembered, as the keyboard's are.
    let recents: EmoteRecents
    /// The panel's height: the keyboard's.
    var heights: EmoteKeyboardHeight = .shared
    var isClosing = false
    /// A close a new drag may still catch.
    var closeIsCatchable = false
    /// Reduce Motion, as it stood when the rail opened: fades, no travel.
    var motionReduced = false

    /// THE share everything shows (#3088): 0 the post on its page, 1 the
    /// rail up (`render`).
    let presence = ReactionMotion(value: 0)
    /// The full panel's growth: 0 the rail, 1 the library (`+Panel`).
    let panelShare = ReactionMotion(value: 0)
    /// The way home from the library (`foldAway`): 1 where the close found it,
    /// 0 the post on its page; both shares follow it.
    let leaving = ReactionMotion(value: 0)
    /// Where the close found the shares.
    private var left = ReactionDrag.Shares(panel: 0, presence: 0)
    /// Where everything stands, settled when the rail opened.
    var placement: RailPlacement?
    /// The rail's way into the library: its first row's place is known once
    /// the panel is laid out.
    var growth: ReactionPanelGrowth?
    /// The page's views under the rail, and the alpha each had.
    private var yielding: [(view: UIView, alpha: CGFloat)] = []
    private weak var covered: UIView?
    private var pageControl: PageControl?
    private let pageWatch = ReactionPageWatch()
    /// Where a finger caught the presence: the rail slides with it from there.
    var slideStart: CGFloat?

    /// The card the rail grows into, built once and kept for the next
    /// opening (`+Panel`).
    var card: ReactionPanelCard?
    /// How far the row is scrolled: the rail's and the panel's first row's.
    var rowScroll: CGFloat = 0
    /// The panel made ready while the rail settles, before any drag.
    var panelPreparation: Task<Void, Never>?
    /// The art of the panel's first screen (`warmPanelArt`).
    lazy var panelPrefetch = EmotePrefetch(engine: engine)
    /// The press's finger, followed while it is down.
    weak var followedFinger: UIGestureRecognizer?
    var fingerStartY: CGFloat = 0
    var fingerSamples: [(y: CGFloat, time: CFTimeInterval)] = []
    /// The vertical drag under way (`+Drag`).
    var drag: Drag?

    public init(engine: EmoteEngine, recents: EmoteRecents = .shared) {
        self.engine = engine
        self.recents = recents
        rail = ReactionRailView(engine: engine)
        [carried, rail, arrow].forEach(host.addSubview)
        host.controls = [rail, arrow]
        host.onTapOutside = { [weak self] in
            // Another finger's, the press's still down: nothing.
            guard let self, followedFinger == nil else { return }
            dismiss()
        }
        host.onEscape = { [weak self] in self?.dismiss() }
        host.onPan = { [weak self] pan in self?.panChanged(pan) }
        host.onFinger = { [weak self] finger in self?.fingerChanged(finger) }
        host.canDrag = { [weak self] down, onCard in
            // The press's finger, while it is down, is the only one that drags.
            guard let self, followedFinger == nil else { return false }
            return canDrag(down: down, onCard: onCard)
        }
        rail.onSelect = { [weak self] index in self?.select(index) }
        arrow.onTap = { [weak self] in self?.arrowTapped() }
        presence.onChange = { [weak self] _ in self?.render() }
        panelShare.onChange = { [weak self] _ in self?.render() }
        leaving.onChange = { [weak self] left in self?.foldedAway(left) }
        carried.onResize = { [weak self] in self?.carriedResized() }
    }

    /// The rail of `items` on `source`'s row, in `window`.
    public func present(_ items: [ReactionRailItem], from source: Source, in window: UIWindow) {
        guard !isPresented else { return }
        // A close cut short: its panel and the page go back now.
        leaving.stop()
        putCardAway()
        restorePage()
        // From here the press's finger drives the rail and nothing else.
        if let finger = source.finger, finger.state == .began || finger.state == .changed {
            source.view.takeHeldTouch(for: finger)
        }
        isPresented = true
        isClosing = false
        closeIsCatchable = false
        isExpanded = false
        drag = nil
        slideStart = nil
        motionReduced = reducesMotion()
        host.frame = window.bounds
        // The pressed control's look, as it stands now (a just-set override
        // reaches its traits at their next update).
        source.view.updateTraitsIfNeeded()
        host.overrideUserInterfaceStyle = source.view.traitCollection.userInterfaceStyle
        // And the ground it stands on, which the window does not know.
        host.traitOverrides[ScreenGroundTrait.self] = source.view.traitCollection[ScreenGroundTrait.self]
        window.addSubview(host)
        let width = window.bounds.width - 2 * ReactionRailLayout.screenMargin
        rail.configure(items: items, showsExpand: showsExpandButton, availableWidth: width)
        pageControl = source.carrying
        carried.control = source.carrying?.twin
        showGiven()
        let placement = place(source, in: window)
        self.placement = placement
        growth = ReactionPanelGrowth(
            rail: placement.rail, panel: placement.panel, railRadius: rail.layout.cornerRadius, rowOffset: 0
        )
        yielding = source.yielding.map { ($0, $0.alpha) }
        covered = source.covered
        arrow.isHidden = !showsExpandButton
        // From where the share stands: 0 from the page, or a close caught
        // on its way home turning round.
        render()
        let pressedX = source.view.convert(source.glyph, to: nil).midX
        let arrowMoment = rail.playUnfurl(from: pressedX - placement.rail.minX, reducesMotion: motionReduced)
        arrow.dematerialise()
        arrow.materialise(after: arrowMoment)
        presence.run(to: 1, duration: ReactionPace.open)
        if showsExpandButton {
            if let finger = source.finger { follow(finger) }
            warmPanelArt()
            schedulePanelPreparation()
        }
        pageWatch.watch(source.view, in: window) { [weak self] in self?.pageLeft() }
        UIAccessibility.post(notification: .screenChanged, argument: rail.accessibilityElements?.first)
    }

    /// The one rule, asked for this window and this rail.
    private func place(_ source: Source, in window: UIWindow) -> RailPlacement {
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        let room = (source.room ?? safe).insetBy(dx: 0, dy: Self.roomMargin)
        let library = heights.height(
            screenSize: window.screen.bounds.size, bottomInset: window.safeAreaInsets.bottom
        )
        return RailPlacement(
            carried: source.carrying.map { _ in carried.home(over: source.view.convert(source.glyph, to: nil)) },
            isMirrored: source.view.effectiveUserInterfaceLayoutDirection == .rightToLeft,
            row: source.row ?? source.view.convert(source.view.bounds, to: nil),
            railSize: rail.railSize, panelHeight: library,
            room: CGRect(x: window.bounds.minX, y: room.minY, width: window.bounds.width, height: room.height)
        )
    }

    // MARK: - Every part, from the shares

    /// Every part where the shares say: what gives way on the page, the ♥, the
    /// rail, the panel, the arrow.
    func render() {
        guard let placement else { return }
        let share = presence.value
        let shown = motionReduced ? share : ReactionPresence.railAlpha(share)
        for row in yielding { row.view.alpha = row.alpha * ReactionPresence.interface(share) }
        // The rail's band and no more: over its top, the lines stay whole.
        if let covered {
            covered.showPart(covered.convert(placement.rail, from: nil), opacity: ReactionPresence.interface(share))
        }
        // Along with a finger that sends it home, the way it goes.
        let slid = motionReduced
            ? 0 : -placement.direction.sign * (slideStart.map { ReactionPresence.railSlid(share, from: $0) } ?? 0)
        rail.frame = placement.rail.offsetBy(dx: 0, dy: slid)
        renderCarried(placement, share: share)
        renderPanel(shown: shown, slid: slid)
        renderArrow(placement, shown: shown, slid: slid)
    }

    /// The ♥ and its count under the library's foot, or in their row: the
    /// page's own, or these, never both. Reduce Motion: it fades out at one place and in at the
    /// other, and out again with the library.
    private func renderCarried(_ placement: RailPlacement, share: CGFloat) {
        let way = isExpanded ? panelShare.value * (motionReduced ? share : 1) : 0
        guard let path = placement.carried, way > 0 else {
            carried.isHidden = true
            pageControl?.show(1)
            return
        }
        carried.isHidden = false
        carried.frame = path.frame(motionReduced ? 1 : way)
        carried.pose(motionReduced ? 1 : way)
        carried.alpha = motionReduced ? ReactionPresence.ramp(2 * way - 1) : 1
        pageControl?.show(motionReduced ? 1 - ReactionPresence.ramp(2 * way) : 0)
    }

    /// The page's views as they were.
    private func restorePage() {
        for row in yielding { row.view.alpha = row.alpha }
        yielding = []
        covered?.showPart(.zero, opacity: 1)
        covered = nil
        carried.isHidden = true
        carried.control = nil
        pageControl?.show(1)
        pageControl = nil
    }

    /// The carried count changed: its capsule follows, from the card's edge.
    private func carriedResized() {
        placement?.carry(width: carried.size.width)
        guard !carried.isHidden, ![presence, panelShare, leaving].contains(where: \.isRunning) else { return }
        UIView.animate(
            springDuration: AppControl.Metrics.resizeDuration, bounce: AppControl.Metrics.resizeBounce,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.render()
            self.carried.layoutIfNeeded()
        }
    }

    /// The emote the viewer gave (`given`, or the rail's) in the place of the
    /// carried ♥, unless they like the post.
    private func showGiven(_ given: ReactionRailItem? = nil) {
        let mine = rail.items.contains { $0.isLike && $0.isMine } ? nil : given ?? rail.items.first(where: \.isMine)
        guard let mine, mine.isMine, !mine.isLike else {
            carried.content = nil
            return
        }
        let tile = EmoteTileView()
        tile.playsAsContent = true
        tile.configure(mine.emote, engine: engine, prefersAnimation: true)
        carried.content = tile
    }

    /// ❤️ as the page's like stands now: the post's like count and whether
    /// the viewer likes it (the host's, after its like and whenever it moves).
    public func setLike(count: Int?, isMine: Bool) {
        guard isPresented else { return }
        rail.setLike(count: count, isMine: isMine)
        card?.picker.setLike(count: count, isMine: isMine)
        showGiven()
    }

    private func select(_ index: Int) {
        guard isPresented, !isClosing, !isExpanded, drag == nil,
              let item = rail.react(at: index, reducesMotion: reducesMotion(), toggles: togglesReactions)
        else { return }
        reacted(item)
    }

    /// A reaction given, on the rail or in the panel: told, then the close
    /// once its pop has played.
    func reacted(_ item: ReactionRailItem) {
        isClosing = true
        stopFollowingFinger()
        if !item.isLike { showGiven(item) }
        onSelect?(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionRailUnfurl.reactCloseDelay) { [weak self] in
            self?.close(animated: true)
        }
    }

    /// Closes it, on the close's pace: the rail fades where it stands, the
    /// library folds back into it on the way (`foldAway`), and what gave way
    /// comes back; at once when not `animated`. A drag may catch it.
    public func dismiss(animated: Bool = true) {
        guard isPresented, !isClosing else { return }
        isClosing = true
        close(animated: animated, catchable: true)
    }

    /// The page is no longer the one on show: gone at once, a close under way
    /// included.
    func pageLeft() {
        guard host.superview != nil else { return }
        guard !isPresented else { return close(animated: false) }
        presence.set(0)
        finishClose()
    }

    /// The way home: from where the share stands, at `velocity` (a swipe's
    /// release; the share's own speed when nil, so a close caught mid-lift
    /// turns round at the speed it had); `catchable`, the next drag may take it
    /// over, all but after a reaction.
    func close(animated: Bool, velocity: CGFloat? = nil, catchable: Bool = false) {
        guard isPresented else { return }
        isPresented = false
        isClosing = true
        closeIsCatchable = catchable && animated
        stopFollowingFinger()
        drag = nil
        let growing = panelShare.velocity
        panelShare.stop()
        panelPreparation?.cancel()
        // The panel's art no one will see now: what is baked stays baked.
        panelPrefetch.cancelAll()
        guard animated else {
            presence.set(0)
            finishClose()
            return
        }
        guard !isExpanded || panelShare.value == 0 || motionReduced else { return foldAway(at: growing) }
        presence.run(to: 0, duration: ReactionPace.close, velocity: velocity) { [weak self] in
            self?.finishClose()
        }
    }

    /// Closed from the library, whole or part grown (#3215, the owner): it
    /// folds back the way it opened, the ♥ with its foot, and the rail leaves
    /// at the end of that same movement — one spring, not a fold and then a
    /// fade. `speed`, the library's share's as the close found it.
    private func foldAway(at speed: CGFloat) {
        left = ReactionDrag.Shares(panel: panelShare.value, presence: presence.value)
        presence.stop()
        // Posed first: the card at 1 gives a folding grid its scroll back.
        leaving.set(1)
        beginFold()
        card?.isFolding = true
        leaving.run(to: 0, duration: ReactionPace.close, velocity: speed / left.panel) { [weak self] in
            self?.finishClose()
        }
    }

    private func foldedAway(_ share: CGFloat) {
        let present = left.presence * ReactionPresence.leaving(share)
        if present != presence.value { presence.set(present) }
        panelShare.set(min(1, left.panel * share))
    }

    /// Home: the overlay off the window, the page as it was.
    private func finishClose() {
        guard !isPresented else { return }
        leaving.stop()
        pageWatch.stop()
        host.removeFromSuperview()
        putCardAway()
        restorePage()
        slideStart = nil
        isClosing = false
        closeIsCatchable = false
        isExpanded = false
        onDismiss?()
    }

    #if DEBUG
    /// How many times the panel opened. Tests.
    public internal(set) var debugExpansions = 0
    /// A tap outside the rail, as a finger's. Tests, the demo.
    public func debugTapOutside() { host.onTapOutside?() }
    /// VoiceOver's escape. Tests.
    public func debugEscape() -> Bool { host.accessibilityPerformEscape() }
    public var debugHost: UIView { host }
    /// The share on show (0 the page, 1 the rail up). Tests.
    public var debugPresence: CGFloat { presence.value }
    /// Every motion put at its end at once, its completion run. Tests.
    public func debugSettle() {
        for motion in [leaving, panelShare, presence] { motion.debugSettle() }
    }
    /// The motions' clock, held by a test, and one frame of each. Tests.
    public func debugHoldClock(_ clock: @escaping () -> CFTimeInterval) {
        for motion in [presence, panelShare, leaving] { motion.clock = clock }
    }
    public func debugTick() {
        for motion in [presence, panelShare, leaving] { motion.tick() }
    }
    /// Where everything was settled to stand. Tests.
    public var debugPlacement: RailPlacement? { placement }
    /// The ♥ carried under the library and the arrow, as they stand. Tests.
    public var debugCarried: UIView { carried }
    var debugPageWatch: ReactionPageWatch { pageWatch }
    public var debugArrow: UIView { arrow }
    /// The arrow's point: 1 up, −1 down. Tests.
    public var debugArrowApex: CGFloat { arrow.apex }
    /// The arrow's tap, as a finger's. Tests, the demo.
    public func debugTapArrow() { arrow.button.sendActions(for: .primaryActionTriggered) }
    #endif
}
