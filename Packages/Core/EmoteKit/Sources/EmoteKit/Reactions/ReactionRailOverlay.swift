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
///   │   │ 😆 🔥 👏 😊 ⚡ ⭐ 🎉      │ │ ← the rail (`ReactionRailView`)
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
///   pressed ♥, at the tail; its tap goes to `onSelect` like any (the host
///   likes), and closes the rail like any; `setLike` keeps its count and
///   tint the page's.
/// - **Closing**: a tap outside the rail, VoiceOver's escape, or a reaction
///   (`onSelect`, then the close once its pop has played). #3078's pull
///   joins here: the touches outside the rail are a tap's only.
@MainActor
public final class ReactionRailOverlay {
    /// What was pressed: `view`, the part of it lifted sharp (`lift`) and
    /// what the tail points at (`anchor`), both in `view`'s space.
    public struct Source {
        public let view: UIView
        public let lift: CGRect
        public let anchor: CGRect

        public init(view: UIView, lift: CGRect, anchor: CGRect) {
            self.view = view
            self.lift = lift
            self.anchor = anchor
        }
    }

    /// The dim over the blur: Telegram's day 20 %, its night 45 %.
    static let dimColor = UIColor { traits in
        UIColor(white: 0, alpha: traits.userInterfaceStyle == .dark ? 0.45 : 0.2)
    }

    /// A tap on an emote: the reaction, counted on the rail already.
    public var onSelect: ((ReactionRailItem) -> Void)?
    /// The overlay is gone (closed by any path).
    public var onDismiss: (() -> Void)?
    /// The chevron (#3078's door); hidden until #3078.
    public var showsExpandButton = false
    public var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }
    public private(set) var isPresented = false

    public let rail: ReactionRailView
    let host = ReactionRailOverlayView()
    private let blur = ProgressBlurView(style: .systemUltraThinMaterial)
    private let dim = UIView()
    private let lifted = UIImageView()
    /// What the still is drawn from, to draw it again once the like moved.
    private weak var liftedSource: UIView?
    private var liftedRect: CGRect = .zero
    private var isClosing = false

    public init(engine: EmoteEngine) {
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
        rail.onSelect = { [weak self] index in self?.select(index) }
    }

    /// The rail of `items` over `source`, in `window`.
    public func present(_ items: [ReactionRailItem], from source: Source, in window: UIWindow) {
        guard !isPresented else { return }
        isPresented = true
        isClosing = false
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
        guard isPresented, !isClosing, let item = rail.react(at: index, reducesMotion: reducesMotion()) else { return }
        isClosing = true
        onSelect?(item)
        DispatchQueue.main.asyncAfter(deadline: .now() + ReactionRailUnfurl.reactCloseDelay) { [weak self] in
            self?.close(animated: true)
        }
    }

    /// Closes it: the rail fades and the blur lifts in ~0.2 s, Telegram's;
    /// at once when not `animated`.
    public func dismiss(animated: Bool = true) {
        guard isPresented, !isClosing else { return }
        isClosing = true
        close(animated: animated)
    }

    private func close(animated: Bool) {
        guard isPresented else { return }
        isPresented = false
        let duration = animated ? ReactionRailUnfurl.closeDuration : 0
        blur.tween(to: 0, duration: duration)
        UIView.animate(withDuration: duration, delay: 0, options: [.curveEaseInOut, .beginFromCurrentState]) {
            self.rail.alpha = 0
            self.dim.alpha = 0
        } completion: { [weak self] _ in
            guard let self, !isPresented else { return }
            host.removeFromSuperview()
            lifted.image = nil
            isClosing = false
            onDismiss?()
        }
    }

    #if DEBUG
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

/// The overlay's view, over the window: a tap outside the rail closes;
/// VoiceOver stays inside it and its escape closes.
@MainActor
final class ReactionRailOverlayView: UIView, UIGestureRecognizerDelegate {
    var onTapOutside: (() -> Void)?
    var onEscape: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        accessibilityIdentifier = "reaction-rail.overlay"
        accessibilityViewIsModal = true
        let tap = UITapGestureRecognizer(target: self, action: #selector(tapped))
        tap.delegate = self
        addGestureRecognizer(tap)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    @objc private func tapped() { onTapOutside?() }

    /// The rail, whose own touches are its slots'.
    weak var rail: UIView?

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard let rail, let view = touch.view else { return true }
        return !view.isDescendant(of: rail)
    }

    override func accessibilityPerformEscape() -> Bool {
        onEscape?()
        return true
    }
}
