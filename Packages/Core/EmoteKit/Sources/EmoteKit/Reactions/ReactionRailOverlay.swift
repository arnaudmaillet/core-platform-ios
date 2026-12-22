import DesignSystem
import UIKit

/// The reaction rail over the page (#3077), as Telegram raises its rail on
/// a long-pressed message: the page blurs and dims at once, the pressed
/// control stays sharp above the blur, the rail unfurls from its tail over
/// it, and a tap outside closes it all in ~0.2 s.
///
/// ```
///   ┌───────────────────────────────┐
///   │ page, blurred and dimmed      │ ← plays on under the blur; a tap here closes
///   │   ╭─────────────────────────╮ │
///   │   │ 😆 🔥 👏 😊 ⚡ ⭐ 🎉  (⌄) │ │ ← the rail (`ReactionRailView`)
///   │   │ 1.2K 340 12 …           │ │
///   │   ╰──────────────╮●╭────────╯ │
///   │                  ○            │
///   │                  ♥ 309        │ ← the pressed ♥, sharp (a still of it)
///   └───────────────────────────────┘
/// ```
///
/// - **In the window**, over everything: no page change, no swipe, no back
///   reaches the page while it is up.
/// - **Its look follows the pressed control's**: dark over the media page,
///   which is always dark; the text page's Light or Dark Mode.
/// - **❤️ is the page's like** (the owner, 2026-12-21): handed among the
///   items (`ReactionRailItem.isLike`), it stands in the slot right over the
///   pressed ♥, at the tail, and keeps that place in the panel's first row,
///   which is the rail's (`leadingRow`); its tap — on the rail, or on any ❤️
///   in the panel — goes to `onSelect` like any (the host likes) and closes
///   like any; `setLike` keeps its count and tint the page's.
/// - **The full panel** (#3078, `showsExpandButton`): a pull down — the
///   long press's own finger carrying on, or a new touch on the page or the
///   rail — stretches the rail with the ♥ following, and past Telegram's
///   threshold grows it into the emote keyboard's panel, the rail's emotes
///   its first row (`+Pull`, `+Panel`); the chevron opens it in one go.
/// - **Closing**: a tap outside the rail or the panel, VoiceOver's escape,
///   a reaction (`onSelect`, then the close once its pop has played), or a
///   downward swipe on the panel scrolled to its top.
@MainActor
public final class ReactionRailOverlay {
    /// What was pressed: `view`, the part of it lifted sharp (`lift`) and
    /// what the tail points at (`anchor`), both in `view`'s space; and the
    /// press's own recogniser (`finger`), still down, whose carrying on
    /// downward pulls the panel open (#3078).
    public struct Source {
        public let view: UIView
        public let lift: CGRect
        public let anchor: CGRect
        public let finger: UIGestureRecognizer?

        public init(view: UIView, lift: CGRect, anchor: CGRect, finger: UIGestureRecognizer? = nil) {
            self.view = view
            self.lift = lift
            self.anchor = anchor
            self.finger = finger
        }
    }

    /// The dim over the blur: Telegram's day 20 %, its night 45 %.
    static let dimColor = UIColor { traits in
        UIColor(white: 0, alpha: traits.userInterfaceStyle == .dark ? 0.45 : 0.2)
    }
    /// The panel's first section: the post's reactions (#3078).
    static let panelTitle = "This post"

    /// A tap on an emote, on the rail or in the panel: the reaction,
    /// counted already.
    public var onSelect: ((ReactionRailItem) -> Void)?
    /// The overlay is gone (closed by any path).
    public var onDismiss: (() -> Void)?
    /// The chevron, and the pull into the full panel (#3078).
    public var showsExpandButton = false
    /// A reaction is one per viewer (#3084, `-reaction-toggle`): a tap on an
    /// emote the viewer gave takes it back, on the rail and in the panel.
    public var togglesReactions = false
    /// The post's reactions with their counts, `limit` at most, in the
    /// rail's order: the panel's first row is the rail's slots as they stand
    /// (❤️ among them), then the next of these (`leadingRow`); the rail's
    /// alone when nil.
    public var panelReactions: ((_ limit: Int) -> [ReactionRailItem])?
    public var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    public private(set) var isPresented = false
    /// The full panel is up (#3078).
    public internal(set) var isExpanded = false

    public let rail: ReactionRailView
    let host = ReactionRailOverlayView()
    let engine: EmoteEngine
    /// Where a pick in the panel is remembered, as the keyboard's are.
    let recents: EmoteRecents
    /// The panel's height: the keyboard's.
    var heights: EmoteKeyboardHeight = .shared
    private let blur = ProgressBlurView(style: .systemUltraThinMaterial)
    private let dim = UIView()
    let lifted = UIImageView()
    /// The ♥'s still where it stands at rest; a pull moves it from there.
    var liftedRest: CGRect = .zero
    /// What the still is drawn from, to draw it again once the like moved.
    private weak var liftedSource: UIView?
    private var liftedRect: CGRect = .zero
    var isClosing = false

    /// The card the rail grows into, built once and kept for the next
    /// opening (`+Panel`).
    var card: ReactionPanelCard?
    /// The panel made ready while the rail settles, before any pull.
    var panelPreparation: Task<Void, Never>?
    /// The art of the panel's first screen (`warmPanelArt`).
    lazy var panelPrefetch = EmotePrefetch(engine: engine)
    /// The pull in progress (`+Pull`): the travel it started from (a pull
    /// caught mid-spring goes on from there), and where it is.
    var pullBase: CGFloat?
    var pullTravel: CGFloat = 0
    /// The press's finger, followed while it is down.
    weak var followedFinger: UIGestureRecognizer?
    var fingerStartY: CGFloat = 0
    var fingerSamples: [(y: CGFloat, time: CFTimeInterval)] = []
    let springBack = ReactionSpring()

    public init(engine: EmoteEngine, recents: EmoteRecents = .shared) {
        self.engine = engine
        self.recents = recents
        rail = ReactionRailView(engine: engine)
        blur.frame = host.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.backgroundColor = Self.dimColor
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.isUserInteractionEnabled = false
        lifted.isUserInteractionEnabled = false
        lifted.accessibilityElementsHidden = true
        [blur, dim, lifted, rail].forEach(host.addSubview)
        host.rail = rail
        host.onTapOutside = { [weak self] in self?.dismiss() }
        host.onEscape = { [weak self] in self?.dismiss() }
        host.onPan = { [weak self] pan in self?.panChanged(pan) }
        host.onFinger = { [weak self] finger in self?.fingerChanged(finger) }
        host.canPull = { [weak self] in self?.canPull == true }
        rail.onSelect = { [weak self] index in self?.select(index) }
        rail.onExpand = { [weak self] in self?.expand(fromPull: false) }
    }

    /// The rail of `items` over `source`, in `window`.
    public func present(_ items: [ReactionRailItem], from source: Source, in window: UIWindow) {
        guard !isPresented else { return }
        isPresented = true
        isClosing = false
        isExpanded = false
        host.frame = window.bounds
        // The pressed control's look, as it stands now (a just-set override
        // reaches its traits at their next update).
        source.view.updateTraitsIfNeeded()
        host.overrideUserInterfaceStyle = source.view.traitCollection.userInterfaceStyle
        window.addSubview(host)
        lift(source, in: window)
        let width = window.bounds.width - 2 * ReactionRailLayout.screenMargin
        rail.configure(items: items, showsExpand: showsExpandButton, availableWidth: width)
        let anchor = source.view.convert(source.anchor, to: window)
        let placement = place(over: anchor, in: window, availableWidth: width)
        rail.frame = CGRect(origin: placement.capsule.origin, size: rail.railSize)
        rail.setTail(x: placement.tailX - placement.capsule.minX, extendsLeading: placement.extendsLeading)
        rail.alpha = 1
        let reduces = reducesMotion()
        let backdrop = reduces ? ReactionRailUnfurl.fadeDuration : ReactionRailUnfurl.backdropDuration
        blur.tween(to: 1, duration: backdrop)
        dim.alpha = 0
        UIView.animate(withDuration: backdrop, delay: 0, options: [.curveEaseOut]) { self.dim.alpha = 1 }
        rail.playUnfurl(reducesMotion: reduces)
        if showsExpandButton {
            if let finger = source.finger { follow(finger) }
            warmPanelArt()
            schedulePanelPreparation()
        }
        UIAccessibility.post(notification: .screenChanged, argument: rail.accessibilityElements?.first)
    }

    /// Where the rail stands over `anchor`: with ❤️, the page's like, in the
    /// slot right over it (its items reordered to put it there); else
    /// Telegram's place.
    private func place(over anchor: CGRect, in window: UIWindow, availableWidth: CGFloat) -> ReactionRailPlacement {
        let bounds = window.bounds
        let safeTop = window.safeAreaInsets.top
        guard let like = rail.likeIndex else {
            return ReactionRailPlacement.place(rail.layout.size, pointingAt: anchor, in: bounds, safeTop: safeTop)
        }
        let pinned = ReactionRailPlacement.place(rail.layout, pinningASlotOver: anchor, in: bounds, safeTop: safeTop)
        if pinned.slot != like {
            var items = rail.items
            items.insert(items.remove(at: like), at: pinned.slot)
            rail.configure(items: items, showsExpand: rail.layout.showsExpand, availableWidth: availableWidth)
        }
        return pinned.placement
    }

    /// ❤️ as the page's like stands now: the post's like count and whether
    /// the viewer likes it (the host's, after its like and whenever it moves).
    public func setLike(count: Int?, isMine: Bool) {
        guard isPresented else { return }
        rail.setLike(count: count, isMine: isMine)
        card?.picker.setLike(count: count, isMine: isMine)
        // The page's ♥ moved with it: its still drawn again, so both read
        // the same number.
        if let view = liftedSource, let window = host.window { lifted.image = still(of: view, liftedRect, in: window) }
    }

    /// The pressed control, sharp above the blur: a still of it, drawn from
    /// its model (no press state, no animation caught mid-way).
    private func lift(_ source: Source, in window: UIWindow) {
        liftedSource = source.view
        liftedRect = source.lift
        lifted.image = still(of: source.view, source.lift, in: window)
        lifted.frame = source.view.convert(source.lift, to: window)
        liftedRest = lifted.frame
    }

    private func still(of view: UIView, _ rect: CGRect, in window: UIWindow) -> UIImage {
        let renderer = UIGraphicsImageRenderer(bounds: rect, format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = window.traitCollection.displayScale
            format.opaque = false
            return format
        }())
        return renderer.image { context in view.layer.render(in: context.cgContext) }
    }

    private func select(_ index: Int) {
        guard isPresented, !isClosing, !isExpanded,
              let item = rail.react(at: index, reducesMotion: reducesMotion(), toggles: togglesReactions)
        else { return }
        reacted(item)
    }

    /// A reaction given, on the rail or in the panel: told, then the close
    /// once its pop has played.
    func reacted(_ item: ReactionRailItem) {
        isClosing = true
        stopFollowingFinger()
        onSelect?(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionRailUnfurl.reactCloseDelay) { [weak self] in
            self?.close(animated: true)
        }
    }

    /// Closes it: the rail or the panel fades, the blur lifts and the ♥
    /// returns to its place in ~0.2 s, Telegram's; at once when not
    /// `animated`.
    public func dismiss(animated: Bool = true) {
        guard isPresented, !isClosing else { return }
        isClosing = true
        close(animated: animated)
    }

    private func close(animated: Bool) {
        guard isPresented else { return }
        isPresented = false
        stopFollowingFinger()
        springBack.stop()
        panelPreparation?.cancel()
        // The panel's art no one will see now: what is baked stays baked.
        panelPrefetch.cancelAll()
        pullBase = nil
        let duration = animated ? ReactionRailUnfurl.closeDuration : 0
        blur.tween(to: 0, duration: duration)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.rail.alpha = 0
            self.dim.alpha = 0
            self.card?.alpha = 0
            self.lifted.frame = self.liftedRest
        } completion: { [weak self] _ in
            guard let self, !isPresented else { return }
            host.removeFromSuperview()
            putCardAway()
            lifted.image = nil
            isClosing = false
            isExpanded = false
            onDismiss?()
        }
    }

    #if DEBUG
    /// How many times the panel opened. Tests.
    public internal(set) var debugExpansions = 0
    /// A tap outside the rail, as a finger's. Tests, the demo.
    public func debugTapOutside() { host.onTapOutside?() }
    /// VoiceOver's escape. Tests.
    public func debugEscape() -> Bool { host.accessibilityPerformEscape() }
    /// The still of the pressed control and where it stands. Tests.
    public var debugLiftedFrame: CGRect { lifted.frame }
    public var debugHasLiftedImage: Bool { lifted.image != nil }
    public var debugLiftedImage: UIImage? { lifted.image }
    public var debugHost: UIView { host }
    #endif
}

/// The overlay's view, over the window: a tap outside the rail and the
/// panel closes; a downward pan pulls the panel open (#3078); VoiceOver
/// stays inside it and its escape closes.
@MainActor
final class ReactionRailOverlayView: UIView, UIGestureRecognizerDelegate {
    var onTapOutside: (() -> Void)?
    var onEscape: (() -> Void)?
    var onPan: ((UIPanGestureRecognizer) -> Void)?
    /// The press's own recogniser moved (`ReactionRailOverlay.follow`).
    var onFinger: ((UIGestureRecognizer) -> Void)?
    /// Whether a pull may start now.
    var canPull: (() -> Bool)?
    private let tap = UITapGestureRecognizer()
    let pan = UIPanGestureRecognizer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "reaction-rail.overlay"
        accessibilityViewIsModal = true
        tap.addTarget(self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
        pan.addTarget(self, action: #selector(panned(_:)))
        pan.delegate = self
        addGestureRecognizer(pan)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func tapped() { onTapOutside?() }
    @objc private func panned(_ pan: UIPanGestureRecognizer) { onPan?(pan) }
    @objc func fingerChanged(_ finger: UIGestureRecognizer) { onFinger?(finger) }

    /// The rail, whose own touches are its slots' (a pull may start there).
    weak var rail: UIView?
    /// The panel, whose touches are all its own.
    weak var card: UIView?

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let view = touch.view else { return true }
        if let card, view.isDescendant(of: card) { return false }
        if gestureRecognizer === tap, let rail, view.isDescendant(of: rail) { return false }
        return true
    }

    /// The pull: a downward drag, more down than sideways.
    override func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        guard gestureRecognizer === pan else { return super.gestureRecognizerShouldBegin(gestureRecognizer) }
        let velocity = pan.velocity(in: self)
        return canPull?() == true && velocity.y > abs(velocity.x)
    }

    override func accessibilityPerformEscape() -> Bool {
        onEscape?()
        return true
    }
}
