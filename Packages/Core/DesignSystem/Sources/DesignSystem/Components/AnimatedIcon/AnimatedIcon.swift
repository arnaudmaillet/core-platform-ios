import UIKit

/// THE ONE WAY AN ICON MOVES (#3179): it takes an icon, its role (#2777) and
/// what happened — a tap, on, off — and draws the owner's animation until the
/// icon is still again. A screen never loads an animation itself
/// (`AnimatedIconGuardTests`); it holds one of the four hosts:
/// `AnimatedButtonIcon`, `AnimatedBarIcon`, `AnimatedTabIcon`,
/// `AnimatedGlyphIcon`.
///
/// ```
///   tapped() ──► show(isOn:of:) ──► fill | empty ──► at rest: today's symbol
///      │                              ▲      │
///      │                              └──────┘ a second tap turns it round
///      └───────► (a plain icon) tap ──────────► at rest
///                                  ▲ │
///                                  └─┘ a tap halfway starts it again
/// ```
///
/// - **Only the viewer moves an icon**: a tap, or a swipe that makes its tab
///   the selected one, once it is let go there. `tapped()` opens a door that shuts at the
///   end of the same turn of the run loop: a state shown outside it (the
///   server's, a page's, a reused cell's) is drawn still, at once.
/// - **The action never waits.** The host has already changed its state,
///   count, colour and haptic; this only draws.
/// - **A plain icon starts again from zero at every tap** (the owner,
///   2026-12-28, #3221), halfway too: a straight cut to image 0. Walking back
///   to it first replayed the swell backwards. ⚠️ So one touch tells it once:
///   a host that heard a touch twice would start it twice.
/// - **An on/off icon's second tap turns the passage round** from the image it is on: the
///   playhead walks back, so nothing jumps, and the icon ends on the state of
///   the last tap. Walking back is `rewind` times as fast: a passage nearly
///   over must not replay its whole settling before it empties.
/// - **Another subject** (a page change, a reused cell) stops it at once.
/// - **Reduce Motion and Low Power Mode** (`MotionPreference`) show the state
///   without moving, even halfway.
@MainActor
public final class AnimatedIcon {
    /// The icons that have an animation in the app. An icon with none keeps
    /// today's symbol change.
    public enum Symbol: String, CaseIterable, Sendable {
        case heart, star, bell, comment, home, messages
        /// A guest's tab; the map's arrow; a text post's next comments.
        case settings, location, openComments
        /// A place's QR code, a link to copy, the camera's other side; a
        /// conversation's pin.
        case qrcode, link, cameraFlip, pin
        /// The profile's tabs.
        case posts, liked, saved, reposts, tagged, activity, channels

        /// Its outline.
        var drawing: AppSymbol {
            switch self {
            case .heart, .liked: .like
            case .star, .saved: .save
            case .bell: .bell
            case .comment: .comment
            case .home: .home
            case .messages: .tabMessage
            case .settings: .settings
            case .location: .location
            case .openComments: .commentOpen
            case .posts: .postsGrid
            case .reposts: .repost
            case .tagged: .tag
            case .activity: .activity
            case .channels: .megaphone
            case .qrcode: .qrcode
            case .link: .link
            case .cameraFlip: .cameraFlip
            case .pin: .bookmark
            }
        }

        /// The symbol its animation ends on, or starts from: what `IconFit`
        /// measures. An outline and its fill stand in one box.
        var still: AppSymbol {
            switch self {
            case .comment, .location, .openComments, .qrcode, .link: drawing
            default: drawing.filled
            }
        }

        /// The animation of a selector's tab that shows `symbol`, nil for a
        /// tab the owner drew none for.
        public init?(tab symbol: AppSymbol?) {
            guard let symbol, let known = [Symbol.posts, .liked, .saved, .reposts, .tagged, .activity, .channels]
                .first(where: { $0.drawing == symbol }) else { return nil }
            self = known
        }
    }

    public let symbol: Symbol
    public var role: SymbolRole
    /// Draw again: `image(…)` has changed.
    var onFrame: (() -> Void)?
    /// Still again: put today's symbol back.
    var onRest: (() -> Void)?
    var reducesMotion: () -> Bool = { MotionPreference.reducesMotion }

    private let clock: any IconClock
    private var run: Run?
    private var shown: Bool?
    private var subject: AnyHashable?
    private var isDoorOpen = false
    private var doors = 0

    private struct Run {
        let motion: IconMotion.Motion
        /// On an on/off icon, the state it ends on.
        let endsOn: Bool?
        var playhead: Double = 0
        var isForward = true
    }

    /// How much faster a passage walks back than it plays.
    static let rewind: Double = 2

    init(_ symbol: Symbol, role: SymbolRole, clock: (any IconClock)? = nil) {
        self.symbol = symbol
        self.role = role
        self.clock = clock ?? DisplayIconClock()
    }

    // MARK: - What happened

    /// The viewer touched it. A plain icon plays from its first image, whether
    /// or not it was moving (#3221). An on/off icon plays when its state is
    /// shown in the same turn, as a tap's own action does.
    func tapped() {
        if let motion = IconMotion.of(symbol)?.motions["tap"] {
            return start(motion, endsOn: nil)
        }
        isDoorOpen = true
        doors += 1
        let door = doors
        Task { [weak self] in
            guard let self, doors == door else { return }
            isDoorOpen = false
        }
    }

    /// Shows a state of `subject` (the post), and answers whether the icon
    /// moves: the host then leaves its glyph alone until `onRest`.
    @discardableResult
    func show(isOn: Bool, of subject: AnyHashable? = nil) -> Bool {
        let isAnother = shown == nil || subject != self.subject
        self.subject = subject
        guard isAnother || isOn != shown else { return isMoving }
        shown = isOn
        guard !isAnother, isDoorOpen, !reducesMotion() else {
            stop()
            return false
        }
        if let end = run?.endsOn {
            run?.isForward = end == isOn
        } else if let motion = IconMotion.of(symbol)?.motions[passage(to: isOn)] {
            start(motion, endsOn: isOn)
        }
        return isMoving
    }

    /// Whether the icon is moving.
    var isMoving: Bool { run != nil }
    /// Whether it moves, or may in this turn: a site's own bounce or pop goes
    /// where an animation plays (one motion per tap).
    var answersTap: Bool { isMoving || (isDoorOpen && !reducesMotion()) }

    /// Still, now.
    func stop() {
        guard run != nil else { return }
        run = nil
        clock.stop()
        onRest?()
    }

    private func passage(to isOn: Bool) -> String {
        (isOn ? "fill" : "empty") + (role == .overMedia ? "OverMedia" : "")
    }

    private func start(_ motion: IconMotion.Motion, endsOn: Bool?) {
        guard !reducesMotion() else { return }
        #if DEBUG
        debugStarts += 1
        #endif
        run = Run(motion: motion, endsOn: endsOn)
        clock.start { [weak self] elapsed in self?.advance(by: elapsed) }
        onFrame?()
    }

    private func advance(by elapsed: TimeInterval) {
        guard var run else { return }
        guard !reducesMotion() else { return stop() }
        let images = elapsed * IconMotion.imagesPerSecond
        run.playhead += run.isForward ? images : -images * Self.rewind
        if run.isForward ? run.playhead >= Double(run.motion.frames) : run.playhead <= 0 { return stop() }
        self.run = run
        onFrame?()
    }

    // MARK: - The image

    /// The colours it is drawn in. No `on`: one ink, a template the host tints.
    struct Inks {
        var rest: UIColor = .black
        var on: UIColor?
        /// The Messages tab's dot, when it has one.
        var badge: UIColor?
    }

    /// The image number now, for a test.
    var playhead: Double? { run?.playhead }
    #if DEBUG
    /// How many times an animation has started, for a test: one per touch.
    private(set) var debugStarts = 0
    #endif

    /// The icon as it stands now, nil at rest: the symbol's image at
    /// `configuration`, with room added on every side for what leaves the
    /// symbol's box (kept out of its alignment rectangle, so it is laid out
    /// as the symbol, or as `insets` say it stands). `outline`: the other
    /// face of a selector's tab, at the same image.
    func image(
        _ configuration: UIImage.SymbolConfiguration, inks: Inks, traits: UITraitCollection,
        insets: UIEdgeInsets? = nil, outline: Bool = false
    ) -> UIImage? {
        guard let run, let drawing = IconMotion.of(symbol),
              let fit = IconFit.of(symbol, outline: outline, configuration, traits: traits) else { return nil }
        let motion = outline ? drawing.motions["tapOutline"] ?? run.motion : run.motion
        let air = Self.air(motion, fit)
        let format = UIGraphicsImageRendererFormat(for: traits)
        format.opaque = false
        format.preferredRange = .standard
        let size = CGSize(width: fit.size.width + 2 * air, height: fit.size.height + 2 * air)
        let isTemplate = inks.on == nil && inks.badge == nil
        // ⚠️ A template is drawn opaque: its host's tint has the ink's alpha
        // already, and twice made the comments' grey paler as it moved.
        let rest = isTemplate ? UIColor.black.cgColor : inks.rest.resolvedColor(with: traits).cgColor
        let image = UIGraphicsImageRenderer(size: size, format: format).image { renderer in
            let context = renderer.cgContext
            context.translateBy(x: air, y: air)
            context.concatenate(fit.place)
            drawing.draw(
                motion, image: Int(run.playhead.rounded()), rest: rest,
                on: inks.on?.resolvedColor(with: traits).cgColor ?? rest, in: context
            )
            if let badge = inks.badge { drawing.drawBadge(badge.resolvedColor(with: traits).cgColor, in: context) }
        }
        let insets = insets ?? fit.insets
        let laid = image.withAlignmentRectInsets(UIEdgeInsets(
            top: insets.top + air, left: insets.left + air, bottom: insets.bottom + air, right: insets.right + air
        ))
        return laid.withRenderingMode(isTemplate ? .alwaysTemplate : .alwaysOriginal)
    }

    /// The room `image(…)` adds on every side, 0 at rest.
    func air(_ configuration: UIImage.SymbolConfiguration, traits: UITraitCollection) -> CGFloat {
        guard let run, let fit = IconFit.of(symbol, configuration, traits: traits) else { return 0 }
        return Self.air(run.motion, fit)
    }

    /// How far the motion leaves the symbol's image, whole points, the same on
    /// every side: the image's middle stays the symbol's.
    private static func air(_ motion: IconMotion.Motion, _ fit: IconFit) -> CGFloat {
        let reach = motion.box.applying(fit.place)
        return max(-reach.minX, -reach.minY, reach.maxX - fit.size.width, reach.maxY - fit.size.height, 0).rounded(.up)
    }
}

// MARK: - The clock

/// What moves an animated icon's playhead: the display, or a test's hand.
@MainActor
protocol IconClock: AnyObject {
    /// Calls `tick` with the time gone since the last one, until `stop`.
    func start(_ tick: @escaping (TimeInterval) -> Void)
    func stop()
}

@MainActor
private final class DisplayIconClock: IconClock {
    /// The most one tick counts, two images. ⚠️ A screen opened by the same
    /// tap can hold the main thread for half a second: the animation waits
    /// for it, or it would be over before its first image is seen.
    private static let longestTick = 2 / IconMotion.imagesPerSecond
    private var link: CADisplayLink?
    private var last: CFTimeInterval?
    private var tick: ((TimeInterval) -> Void)?

    func start(_ tick: @escaping (TimeInterval) -> Void) {
        self.tick = tick
        last = nil
        guard link == nil else { return }
        let link = CADisplayLink(target: Tick(self), selector: #selector(Tick.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
    }

    func stop() {
        link?.invalidate()
        link = nil
        tick = nil
    }

    fileprivate func step(_ link: CADisplayLink) {
        defer { last = link.targetTimestamp }
        guard let last else { return }
        tick?(min(link.targetTimestamp - last, Self.longestTick))
    }

    /// A display link keeps its target: this one is weak, and stops the link
    /// when its icon is gone.
    private final class Tick: NSObject {
        private weak var clock: DisplayIconClock?
        init(_ clock: DisplayIconClock) { self.clock = clock }

        @MainActor @objc func tick(_ link: CADisplayLink) {
            guard let clock else { return link.invalidate() }
            clock.step(link)
        }
    }
}
