import DesignSystem
import UIKit

/// The reaction rail over the page (#3077), as Telegram raises its rail on
/// a long-pressed message — the message lifting out of the blurred chat —
/// turned round (#3086, the owner): the post's media lifts into a preview
/// centred on the screen, and the rail stands under it.
///
/// ```
///   ┌───────────────────────────────┐
///   │ page, blurred and dimmed      │ ← plays on under the blur, its media
///   │     ╭───────────────────╮     │   included; a tap here closes
///   │     │  the post's media │     │ ← the preview: a copy, in step with
///   │     │  (or its card)    │     │   the page's (`ReactionPreviewContent`)
///   │     ╰───────────────────╯     │
///   │    ○                          │
///   │ ╭─●─────────────────────────╮ │
///   │ │ ❤️ 😆 🔥 👏 😊 ⚡ …   (⌃) │ │ ← the rail (`ReactionRailView`): one
///   │ │ 309 1.2K 340 12 …         │ │   row that scrolls sideways
///   │ ╰───────────────────────────╯ │
///   └───────────────────────────────┘
/// ```
///
/// - **In the window**, over everything: no page change, no swipe, no back
///   reaches the page while it is up.
/// - **Its look follows the pressed control's**: dark over the media page,
///   which is always dark; the text page's Light or Dark Mode.
/// - **The preview flies** (`+Preview`): from exactly where the page shows
///   the picture to the centre as the blur and the dim come in, and back
///   onto it as they go, handing over with no jump.
/// - **One pace** (#3088, `ReactionPace`, the app's sheet pace): every
///   part — the copy, the rail, the panel, the backdrop, the page's
///   interface under the copy — is a function of one share on one spring
///   (`presence`, `ReactionPresence`): open in 0.2 s, closed in 0.16 s, and
///   taken over by a finger at any frame.
/// - **❤️ is the page's like** (the owner, 2026-12-21): handed among the
///   items (`ReactionRailItem.isLike`), first; its tap — on the rail, or on
///   any ❤️ in the panel — goes to `onSelect` like any (the host likes) and
///   closes like any; `setLike` keeps its count and tint the page's.
/// - **Up opens the full panel** (#3078, #3088, `showsExpandButton`): a
///   swipe up — the long press's own finger carrying on, or a new touch on
///   the page or the rail — stretches the rail toward the preview, which
///   follows, and past Telegram's threshold grows it into the emote
///   keyboard's panel, the rail's row its first row, the preview making
///   room (`+Pull`, `+Panel`); the chevron (⌃) opens it in one go.
/// - **Down goes back to the post** (#3088, `+Back`): in step with the
///   finger, finished or sprung back at the release; with the panel up, it
///   closes the panel first, then goes home.
/// - **Closing**: a tap outside the rail or the panel, VoiceOver's escape,
///   a reaction (`onSelect`, then the close once its pop has played), or
///   the swipe down.
@MainActor
public final class ReactionRailOverlay {
    /// What was pressed: `view`, whose look the overlay takes; the press's
    /// own recogniser (`finger`), still down, whose carrying on downward
    /// pulls the panel open (#3078); and what lifts into the preview
    /// (#3086), nil for none.
    public struct Source {
        public let view: UIView
        public let finger: UIGestureRecognizer?
        public let preview: ReactionPreviewContent?

        public init(view: UIView, finger: UIGestureRecognizer? = nil, preview: ReactionPreviewContent? = nil) {
            self.view = view
            self.finger = finger
            self.preview = preview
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
    public var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    public internal(set) var isPresented = false
    /// The full panel is up (#3078).
    public internal(set) var isExpanded = false

    public let rail: ReactionRailView
    let host = ReactionRailOverlayView()
    let engine: EmoteEngine
    /// Where a pick in the panel is remembered, as the keyboard's are.
    let recents: EmoteRecents
    /// The panel's height: the keyboard's.
    var heights: EmoteKeyboardHeight = .shared
    let blur = ProgressBlurView(style: .systemUltraThinMaterial)
    let dim = UIView()
    var isClosing = false
    /// A close a new swipe may still catch: one a swipe's release started.
    var closeIsCatchable = false
    /// Reduce Motion, as it stood when the rail opened: fades, no flight.
    var motionReduced = false

    /// THE share everything shows (#3088): 0 the post on its page, 1 the
    /// preview up (`render`).
    let presence = ReactionMotion(value: 0)
    /// The full panel's growth: 0 the rail, 1 the card grown (`+Panel`).
    let panelShare = ReactionMotion(value: 0)
    /// A pull let go short of its threshold, springing back (`+Pull`).
    let stretchBack = ReactionMotion(value: 0)
    /// The rail's frame at rest, unstretched: a pull and the way home move
    /// it from there.
    var railRest: CGRect = .zero
    /// Where the card and the preview stand at either end of the panel's
    /// growth.
    var panelPose: PanelPose?

    /// The lifted preview (#3086) and what it holds: the host's copy, where
    /// the page shows it, where it rests, where it stands with the panel up.
    let preview = ReactionPreviewView()
    var previewContent: ReactionPreviewContent?
    var previewRest: CGRect?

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
    /// What the vertical drag under way does: pull the panel open (up) or
    /// go back to the post (down); nil before it has moved far enough.
    var dragMode: DragMode?
    /// The swipe back to the post under way (`+Back`).
    var backSwipe: BackSwipe?

    public init(engine: EmoteEngine, recents: EmoteRecents = .shared) {
        self.engine = engine
        self.recents = recents
        rail = ReactionRailView(engine: engine)
        blur.frame = host.bounds
        blur.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.backgroundColor = Self.dimColor
        dim.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dim.isUserInteractionEnabled = false
        [blur, dim, preview, rail].forEach(host.addSubview)
        host.rail = rail
        host.onTapOutside = { [weak self] in self?.dismiss() }
        host.onEscape = { [weak self] in self?.dismiss() }
        host.onPan = { [weak self] pan in self?.panChanged(pan) }
        host.onFinger = { [weak self] finger in self?.fingerChanged(finger) }
        host.canDrag = { [weak self] upward in self?.canDrag(upward: upward) == true }
        host.cardIsAtTop = { [weak self] in self?.card?.picker.isScrolledToTop ?? false }
        rail.onSelect = { [weak self] index in self?.select(index) }
        rail.onExpand = { [weak self] in self?.expand(fromPull: false) }
        presence.onChange = { [weak self] _ in self?.render() }
        panelShare.onChange = { [weak self] _ in self?.render() }
        stretchBack.onChange = { [weak self] value in self?.applyStretch(value) }
    }

    /// The rail of `items` under `source`'s preview, in `window`.
    public func present(_ items: [ReactionRailItem], from source: Source, in window: UIWindow) {
        guard !isPresented else { return }
        // A panel still fading with a close cut short goes now.
        putCardAway()
        isPresented = true
        isClosing = false
        closeIsCatchable = false
        isExpanded = false
        backSwipe = nil
        dragMode = nil
        host.frame = window.bounds
        // The pressed control's look, as it stands now (a just-set override
        // reaches its traits at their next update).
        source.view.updateTraitsIfNeeded()
        host.overrideUserInterfaceStyle = source.view.traitCollection.userInterfaceStyle
        window.addSubview(host)
        let width = window.bounds.width - 2 * ReactionRailLayout.screenMargin
        rail.configure(items: items, showsExpand: showsExpandButton, availableWidth: width)
        let content = source.preview
        let rest = ReactionPreviewLayout.rest(
            picture: content?.pictureFrame.size,
            largest: content.flatMap { $0.growsPastPage ? nil : $0.visibleFrame.size },
            railSize: rail.railSize, in: window.bounds,
            safeTop: window.safeAreaInsets.top, safeBottom: window.safeAreaInsets.bottom
        )
        railRest = rest.rail
        rail.frame = rest.rail
        let tailX = ReactionPreviewLayout.tailX(
            under: rest.preview, rail: rest.rail, capsuleHeight: rail.layout.size.height
        )
        rail.setTail(x: tailX, extendsLeading: false)
        motionReduced = reducesMotion()
        hold(content, at: rest.preview)
        // From where the share stands: 0 from the page, or a close caught
        // on its way home turning round.
        render()
        rail.playUnfurl(reducesMotion: motionReduced)
        presence.run(to: 1, duration: ReactionPace.open)
        if showsExpandButton {
            if let finger = source.finger { follow(finger) }
            warmPanelArt()
            schedulePanelPreparation()
        }
        UIAccessibility.post(notification: .screenChanged, argument: rail.accessibilityElements?.first)
    }

    /// ❤️ as the page's like stands now: the post's like count and whether
    /// the viewer likes it (the host's, after its like and whenever it moves).
    public func setLike(count: Int?, isMine: Bool) {
        guard isPresented else { return }
        rail.setLike(count: count, isMine: isMine)
        card?.picker.setLike(count: count, isMine: isMine)
    }

    private func select(_ index: Int) {
        guard isPresented, !isClosing, !isExpanded, backSwipe == nil,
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

    /// Closes it: the rail or the panel fades, the blur lifts and the
    /// preview flies back onto the page, on the close's pace; at once when
    /// not `animated`.
    public func dismiss(animated: Bool = true) {
        guard isPresented, !isClosing else { return }
        isClosing = true
        close(animated: animated)
    }

    /// The way home: from where the share stands, at `velocity` (a swipe's
    /// release; the share's own speed when nil, so a close caught mid-lift
    /// turns round at the speed it had); a close a swipe started stays
    /// `catchable` by the next one.
    func close(animated: Bool, velocity: CGFloat? = nil, catchable: Bool = false) {
        guard isPresented else { return }
        isPresented = false
        isClosing = true
        closeIsCatchable = catchable && animated
        stopFollowingFinger()
        backSwipe = nil
        dragMode = nil
        stretchBack.stop()
        panelShare.stop()
        panelPreparation?.cancel()
        // The panel's art no one will see now: what is baked stays baked.
        panelPrefetch.cancelAll()
        pullBase = nil
        guard animated else {
            presence.set(0)
            finishClose()
            return
        }
        presence.run(to: 0, duration: ReactionPace.close, velocity: velocity) { [weak self] in
            self?.finishClose()
        }
    }

    /// Home: the overlay off the window, the copy given back.
    private func finishClose() {
        guard !isPresented else { return }
        host.removeFromSuperview()
        putCardAway()
        releasePreview()
        rail.setStretch(0)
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
    /// The share on show (0 the page, 1 the preview up). Tests.
    public var debugPresence: CGFloat { presence.value }
    /// Every motion put at its end at once, its completion run. Tests.
    public func debugSettle() {
        for motion in [panelShare, stretchBack, presence] { motion.debugSettle() }
    }
    /// The motions' clock, held by a test, and one frame of each. Tests.
    public func debugHoldClock(_ clock: @escaping () -> CFTimeInterval) {
        for motion in [presence, panelShare, stretchBack] { motion.clock = clock }
    }
    public func debugTick() {
        for motion in [presence, panelShare, stretchBack] { motion.tick() }
    }
    #endif
}
