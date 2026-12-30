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
/// - **In iOS's own popover** (#3216, `ReactionPopover`): UIKit takes the ♥ into
///   the bubble and gives it back, and closes it on a tap outside. The press's
///   own finger is taken from every recogniser of the page as the rail opens
///   (`takeHeldTouch(for:)`).
/// - **It never outlives its page** (`ReactionPageWatch`): popped, covered,
///   left for another tab or hidden with the app, the rail is gone at once.
/// - **Its look follows the pressed control's**: dark over the media page,
///   which is always dark; the text page's Light or Dark Mode.
/// - **Where everything stands** is one pure rule (`RailPlacement`), settled
///   at the opening: the rail, the library, the way it grows.
/// - **What the rail covers may fade** (`Source.yielding`, a caption;
///   `Source.covered`, the lines of a text right under it), and what a media
///   post draws round it dims (`Source.dimming`), until it leaves.
/// - **❤️ is the page's like** (the owner, 2026-12-21): handed among the
///   items (`ReactionRailItem.isLike`), first; its tap — on the rail, or on
///   any ❤️ in the panel — goes to `onSelect` like any (the host likes) and
///   closes like any; `setLike` keeps its count and tint the page's.
/// - **The library** (#3078, `showsExpandButton`): the bubble grows into the
///   emote keyboard's panel, its row the first row (`+Panel`), by a swipe the
///   way the arrow points, the long press's own included (`+Drag`), or by the
///   arrow's tap; the other way, back to the rail, and past it iOS's own closing.
/// - **What the viewer gives** (#3216, `onTap`, `+Repeat`): a tap gives an
///   emote or takes it back, a long press repeats it, and everything stays
///   open; the rail, the library and the page's button read one state, the
///   host's (`ViewerReactions`). Without it, a reaction closes the rail
///   (`onSelect`).
/// - **Closing**: a tap outside, VoiceOver's escape, a reaction (`onSelect`,
///   then the close once its pop has played), or the swipe back.
@MainActor
public final class ReactionRailOverlay {
    /// The panel's first section: the post's reactions (#3078).
    static let panelTitle = "This post"
    /// The rail and the library stand this far inside the room.
    static let roomMargin: CGFloat = 8

    /// A tap on an emote, on the rail or in the panel: the reaction,
    /// counted already.
    public var onSelect: ((ReactionRailItem) -> Void)?
    /// The viewer's tap on an emote, on the rail or in the library, for a post
    /// that takes several (#3216): what they have given it after the tap, or
    /// nil for one that gave nothing (a guest's). Nothing closes.
    public var onTap: ((Emote) -> ViewerReactions?)?
    /// Their long press: the emote so many times (`+Repeat`).
    public var onRepeat: ((Emote, Int) -> ViewerReactions?)?
    var repeats = RepeatState()
    /// What the viewer has given the post, as the last tap left it (#3216): an
    /// emote of the library that is not in the rail's row included.
    public private(set) var given = ViewerReactions.none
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
    let arrow = ReactionArrowView()
    /// What the bubble holds: the rail, the library, the arrow.
    let host = ReactionRailOverlayView()
    /// Over the bubble, in the window: the repeats and the hint, which pass its
    /// edges.
    let front = UIView()
    let engine: EmoteEngine
    /// Where a pick in the panel is remembered, as the keyboard's are.
    let recents: EmoteRecents
    /// The panel's height: the keyboard's.
    var heights: EmoteKeyboardHeight = .shared
    var isClosing = false
    /// Reduce Motion, as it stood when the rail opened.
    var motionReduced = false

    /// How far the page has given way: 0 whole, 1 the rail up.
    let presence = ReactionMotion(value: 0)
    /// 0 the rail, 1 the library: how far the bubble has grown.
    let panelShare = ReactionMotion(value: 0)
    var grown: CGFloat { panelShare.value }
    var bubble: (any ReactionBubble)?
    private var heart: ReactionPopoverHeart?
    /// A bubble home already, which UIKit has not let go of yet.
    private var departing: (bubble: any ReactionBubble, heart: ReactionPopoverHeart?)?
    private var landing: Task<Void, Never>?
    private let outside = ReactionOutsideTap()
    weak var window: UIWindow?
    /// Where everything stands, settled when the rail opened.
    var placement: RailPlacement?
    /// The rail's way into the library: its first row's place is known once
    /// the panel is laid out.
    var growth: ReactionPanelGrowth?
    /// The page's views under the rail, and the alpha each had.
    private var yielding: [(view: UIView, alpha: CGFloat)] = []
    private weak var covered: UIView?
    private var dimming: (@MainActor (CGFloat) -> Void)?
    private let pageWatch = ReactionPageWatch()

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
        [rail, arrow].forEach(host.addSubview)
        host.onLayout = { [weak self] in self?.layoutStage() }
        front.isUserInteractionEnabled = false
        host.onEscape = { [weak self] in self?.dismiss() }
        host.onPan = { [weak self] pan in self?.panChanged(pan) }
        host.onFinger = { [weak self] finger in self?.fingerChanged(finger) }
        host.canDrag = { [weak self] down, onCard in
            // The press's finger, while it is down, is the only one that drags.
            guard let self, followedFinger == nil else { return false }
            return canDrag(down: down, onCard: onCard)
        }
        host.canHold = { [weak self] in self?.canHold(at: $0) == true }
        host.onHold = { [weak self] in self?.holdChanged($0, at: $1) }
        rail.repeatActions = { [weak self] in self?.repeatActions(of: $0) ?? [] }
        rail.onSelect = { [weak self] index in self?.select(index) }
        arrow.onTap = { [weak self] in self?.arrowTapped() }
        presence.onChange = { [weak self] in self?.yieldPage($0) }
        panelShare.onChange = { [weak self] in self?.growBubble($0) }
        outside.onTap = { [weak self] in self?.dismiss() }
        outside.bubble = { [weak self] in
            guard let self, let placement else { return .null }
            return isExpanded ? growth?.card(grown) ?? placement.rail : placement.rail
        }
    }

    /// The rail of `items` on `source`'s row, in `window`; `given`, what the
    /// viewer gave the post, where it takes several (`onTap`).
    public func present(
        _ items: [ReactionRailItem], given: ViewerReactions = .none, from source: Source, in window: UIWindow
    ) {
        guard !isPresented else { return }
        // From here the press's finger drives the rail and nothing else.
        if let finger = source.finger, finger.state == .began || finger.state == .changed {
            source.view.takeHeldTouch(for: finger)
        }
        // A close cut short: its panel and the page go back now.
        if bubble != nil { land(animated: false, telling: false) }
        // Over a bubble UIKit is still taking home, it opens at once.
        guard let screen = Self.screen(of: source.view),
              screen.presentedViewController == nil || screen.presentedViewController === departing?.bubble
        else { return }
        departing?.heart?.remove()
        departing = nil
        isPresented = true
        self.given = given
        self.window = window
        isClosing = false
        isExpanded = false
        motionReduced = reducesMotion()
        // The pressed control's look, as it stands now (a just-set override
        // reaches its traits at their next update).
        source.view.updateTraitsIfNeeded()
        let style = source.view.traitCollection.userInterfaceStyle
        front.frame = window.bounds
        for view in [host, front] {
            view.overrideUserInterfaceStyle = style
            // And the ground it stands on, which the bubble does not know.
            view.traitOverrides[ScreenGroundTrait.self] = source.view.traitCollection[ScreenGroundTrait.self]
        }
        let width = window.bounds.width - 2 * ReactionRailLayout.screenMargin
        rail.configure(
            items: items, showsExpand: showsExpandButton, availableWidth: width, keepsCountLine: onTap != nil
        )
        let placement = place(source, in: window)
        self.placement = placement
        growth = ReactionPanelGrowth(
            rail: placement.rail, panel: placement.panel, railRadius: rail.layout.cornerRadius, rowOffset: 0
        )
        yielding = source.yielding.map { ($0, $0.alpha) }
        covered = source.covered
        dimming = source.dimming
        arrow.isHidden = !showsExpandButton
        host.frame = CGRect(origin: .zero, size: placement.rail.size)
        host.layoutIfNeeded()
        raise(from: source, on: screen, at: placement.rail, style: style, in: window)
        window.addGestureRecognizer(outside)
        presence.run(to: 1, duration: ReactionPace.open)
        if showsExpandButton {
            if let finger = source.finger { follow(finger) }
            warmPanelArt()
            schedulePanelPreparation()
        }
        // Its own popover is on by now, and is no leaving.
        pageWatch.watch(source.view, in: window) { [weak self] in self?.pageLeft() }
        UIAccessibility.post(notification: .screenChanged, argument: rail.accessibilityElements?.first)
    }

    /// The bubble out of the page's ♥, at `frame`.
    private func raise(
        from source: Source, on screen: UIViewController, at frame: CGRect, style: UIUserInterfaceStyle,
        in window: UIWindow
    ) {
        let bubble = makeBubble(in: window)
        bubble.onWillClose = { [weak self] in self?.leaving() }
        bubble.onDidClose = { [weak self, weak bubble] in bubble.map { self?.departed($0) } }
        heart = source.heart.map { ReactionPopoverHeart($0, over: screen.view, style: style) }
        heart?.wearGlass()
        self.bubble = bubble
        bubble.rise(at: frame, from: heart?.item ?? source.view, on: screen, in: window, style: style)
        arrow.materialise(after: ReactionPace.open)
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionPace.open) { [weak self] in
            guard let self, isPresented, self.bubble === bubble else { return }
            window.addSubview(front)
        }
    }

    private func makeBubble(in window: UIWindow) -> any ReactionBubble {
        #if DEBUG
        if Self.debugStandsInTheWindow { return ReactionPlainBubble(stage: host) }
        #endif
        return ReactionPopover(stage: host)
    }

    /// The nearest screen holding `view`.
    private static func screen(of view: UIView) -> UIViewController? {
        sequence(first: view as UIResponder, next: \.next).lazy.compactMap { $0 as? UIViewController }.first
    }

    /// The one rule, asked for this window and this rail.
    private func place(_ source: Source, in window: UIWindow) -> RailPlacement {
        let safe = window.bounds.inset(by: window.safeAreaInsets)
        let room = (source.room ?? safe).insetBy(dx: 0, dy: Self.roomMargin)
        let library = heights.height(
            screenSize: window.screen.bounds.size, bottomInset: window.safeAreaInsets.bottom
        )
        return RailPlacement(
            row: source.row ?? source.view.convert(source.view.bounds, to: nil),
            railSize: rail.railSize, panelHeight: library,
            room: CGRect(x: window.bounds.minX, y: room.minY, width: window.bounds.width, height: room.height)
        )
    }

    // MARK: - The bubble's content and the page round it

    /// What the bubble holds, at the size it has: UIKit lays it out inside its
    /// own animation, so everything goes with its edges.
    func layoutStage() {
        guard placement != nil else { return }
        rail.frame = CGRect(origin: .zero, size: rail.railSize)
        poseCard()
        poseArrow()
    }

    /// The bubble `share` of the way to the library.
    private func growBubble(_ share: CGFloat) {
        guard isPresented, isExpanded, let growth, let window else { return }
        bubble?.move(to: growth.card(share), in: window)
        layoutStage()
    }

    /// The page round the rail, as far as it has given way.
    private func yieldPage(_ share: CGFloat) {
        for row in yielding { row.view.alpha = row.alpha * ReactionPresence.interface(share) }
        dimming?(ReactionPresence.surroundings(share))
        // Under the bubble and no more: over its top, the lines stay whole.
        if let covered, let placement {
            covered.showPart(covered.convert(placement.rail, from: nil), opacity: ReactionPresence.interface(share))
        }
    }

    /// The page's views as they were.
    private func restorePage() {
        presence.stop()
        for row in yielding { row.view.alpha = row.alpha }
        yielding = []
        covered?.showPart(.zero, opacity: 1)
        covered = nil
        dimming?(1)
        dimming = nil
    }

    /// ❤️ as the page's like stands now: the post's like count and whether
    /// the viewer likes it (the host's, after its like and whenever it moves).
    public func setLike(count: Int?, isMine: Bool) { setLike(count: count, times: isMine ? 1 : 0) }

    /// ❤️ given `times` (#3216), `count` holding them.
    public func setLike(count: Int?, times: Int) {
        guard isPresented else { return }
        rail.setLike(count: count, times: times)
        card?.picker.setLike(count: count, times: times)
    }

    private func select(_ index: Int) {
        guard isPresented, !isClosing, !isExpanded else { return }
        if let onTap {
            guard rail.items.indices.contains(index) else { return }
            tap(rail.items[index].emote, on: rail.slots[index].tile, onTap)
            return
        }
        guard let item = rail.react(at: index, reducesMotion: reducesMotion(), toggles: togglesReactions)
        else { return }
        reacted(item)
    }

    /// The viewer's reactions, on the rail and in the library alike.
    func show(_ reactions: ViewerReactions) {
        given = reactions
        let animated = !reducesMotion()
        rail.show(reactions, animated: animated)
        card?.picker.show(reactions, animated: animated)
    }

    /// A reaction given, on the rail or in the panel: told, then the close
    /// once its pop has played.
    func reacted(_ item: ReactionRailItem) {
        isClosing = true
        stopFollowingFinger()
        onSelect?(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionPace.reactCloseDelay) { [weak self] in
            self?.close(animated: true)
        }
    }

    /// Closes it: the bubble goes back into the page's ♥, and what gave way comes
    /// back; at once when not `animated`.
    public func dismiss(animated: Bool = true) {
        guard isPresented, !isClosing else { return }
        close(animated: animated)
    }

    /// The page is no longer the one on show: gone at once, a close under way
    /// included.
    func pageLeft() {
        guard let bubble else { return }
        leaving()
        land(animated: false)
        if !bubble.close(animated: false, completion: { [weak self] in self?.departed(bubble) }), !bubble.isUp {
            departed(bubble)
        }
    }

    func close(animated: Bool) {
        guard isPresented, let bubble else { return }
        leaving()
        guard bubble.close(animated: animated, completion: { [weak self] in self?.departed(bubble) })
        else { return departed(bubble) }
        if !animated { land(animated: false) }
    }

    /// The bubble starts home, whoever sent it: the ♥ it goes back into is the
    /// page's as it stands now, what was given in it.
    private func leaving() {
        guard isPresented else { return }
        isPresented = false
        isClosing = true
        // Its own popover leaving is no page's.
        pageWatch.stop()
        outside.view?.removeGestureRecognizer(outside)
        stopFollowingFinger()
        drag = nil
        panelShare.stop()
        endRepeating()
        hideHint()
        panelPreparation?.cancel()
        // The panel's art no one will see now: what is baked stays baked.
        panelPrefetch.cancelAll()
        heart?.refresh()
        presence.run(to: 0, duration: ReactionPace.close)
        heart?.clear()
        let homeward = isExpanded ? growth?.card(grown) ?? .null : placement?.rail ?? .null
        landing = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(ReactionPace.heartComes))
            guard !Task.isCancelled, let self, !isPresented else { return }
            heart?.comeBack(from: homeward, moving: !motionReduced)
            try? await Task.sleep(for: .seconds(ReactionPace.lands - ReactionPace.heartComes))
            guard !Task.isCancelled else { return }
            land(animated: true)
        }
    }

    /// Home, as far as anyone sees: the page is as it was. Not `telling` for a
    /// close an opening cuts short: the host has gone on to the new one.
    private func land(animated: Bool, telling: Bool = true) {
        guard !isPresented, let bubble else { return }
        landing?.cancel()
        heart?.land(bubble.container, animated: animated)
        departing = (bubble, heart)
        self.bubble = nil
        heart = nil
        front.removeFromSuperview()
        arrow.dematerialise()
        putCardAway()
        restorePage()
        isClosing = false
        isExpanded = false
        // ⚠️ Closed from the library too, the next opening starts at the rail: left
        // at 1, it took no swipe and its arrow pointed back.
        panelShare.set(0)
        if telling { onDismiss?() }
    }

    /// UIKit has let go of `bubble`.
    private func departed(_ bubble: any ReactionBubble) {
        if self.bubble === bubble { land(animated: true) }
        guard let gone = departing, gone.bubble === bubble else { return }
        departing = nil
        // Once its glass has gone, had it still to go.
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionPace.glassGoes) { gone.heart?.remove() }
        host.removeFromSuperview()
    }

    #if DEBUG
    /// The rail straight in the window, with no popover: a package's test host never
    /// completes a presentation. Tests, once and for all of a process.
    public static var debugStandsInTheWindow = false
    public internal(set) var debugExpansions = 0
    /// How far the page has given way. Tests.
    public var debugPresence: CGFloat { presence.value }
    /// Everything at its end at once, a close included. Tests.
    public func debugSettle() {
        [panelShare, presence].forEach { $0.debugSettle() }
        if isPresented { window?.addSubview(front) } else { land(animated: false) }
        (departing?.bubble as? ReactionPlainBubble)?.letGo()
    }
    /// The motions' clock, held by a test, and one frame of each. Tests.
    func debugHoldClock(_ clock: @escaping () -> CFTimeInterval) {
        [presence, panelShare].forEach { $0.clock = clock }
    }
    func debugTick() { [presence, panelShare].forEach { $0.tick() } }
    /// Whether a tap at `point` (the window's space) is one outside. Tests.
    func debugIsOutside(_ point: CGPoint) -> Bool { isPresented && outside.bubble?().contains(point) == false }
    /// The recogniser of a tap outside, while the window has it. Tests.
    var debugOutsideTap: UIGestureRecognizer? { outside.view == nil ? nil : outside }
    /// A tap outside the rail, as a finger's. Tests, the demo.
    public func debugTapOutside() { dismiss() }
    /// VoiceOver's escape. Tests.
    public func debugEscape() -> Bool { host.accessibilityPerformEscape() }
    public var debugHost: UIView { host }
    /// Where everything was settled to stand. Tests.
    public var debugPlacement: RailPlacement? { placement }
    var debugPageWatch: ReactionPageWatch { pageWatch }
    public var debugArrow: UIView { arrow }
    /// The arrow's point: 1 up, −1 down. Tests.
    public var debugArrowApex: CGFloat { arrow.apex }
    /// The arrow's tap, as a finger's. Tests, the demo.
    public func debugTapArrow() { arrow.button.sendActions(for: .primaryActionTriggered) }
    #endif
}
