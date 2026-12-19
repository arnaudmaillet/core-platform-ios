import DesignSystem
import UIKit

/// THE FOLLOW IN A LIST ROW'S AUTHOR BAND (#2419, the owner 2026-11-13):
/// right-aligned, just left of the "…", since the face's badge became
/// information only. `(◯) Name / @handle · 2h ……… (Follow) •••`
///
/// The app's ROW ACTION (#2231): Follow repeats on every row, so it stands on
/// the tinted ground, not the prominent fill the full-screen page's single
/// Follow wears (#2409). The same morph and loading as every row action
/// (`AppButton`), at the band's pill height.
///
/// It draws an `AuthorFollowOffer`, and the offer's changes:
/// - Follow, Follow back: tinted; a tap is the host's follow (`onFollow`);
/// - Requested: quiet, and it stays. A tap offers to cancel the request
///   (`onCancelRequest`, through a menu);
/// - followed (from Follow or Follow back, seen on screen): "✓ Following"
///   for `confirmationDuration`, then the button folds away and the name
///   gets the room back;
/// - nothing (the viewer's own post, blocked, not known yet): no button. An
///   answer that lands later makes the button come in, never the name jump.
/// A row filled afresh draws its offer at once (`animated: false`).
///
/// ONE ENTRANCE FOR EVERY FOLLOW (the owner's device, 2026-12-12): the
/// button comes in through the app's appear (`AppControl.appear`), a bounce
/// from smaller with a fade WHERE IT WILL STAND — in a list row's band and a
/// text page's card (trailing, beside the "…"), a text page's caption row, a
/// media page's author line (leading, after the name) alike. Never a slide:
/// the band's trailing stack grows to the left to take it, and that move is
/// the appear's to cancel, not the button's to ride.
///
/// Two sizes, one button: `.row`, the band's, at its pill height; `.compact`,
/// a text page's caption row's (#2419, the owner 2026-11-28), set in that
/// row's footnote line, left of its ♥ count, as tall as the line: the host
/// pins its height to the line's, so the line never grows while it shows,
/// confirms or folds, and the caption under it never moves.
///
/// ONE WORD PER HOST (#3035, #3036): a host whose line under the name says
/// "Follows you" (`AuthorContextLine`) says "Follow" for Follow back
/// (`wording: .follow`) — the media page's author line and a list row's
/// band; a text page's caption row keeps "Follow back" (`.offer`).
///
/// OVER MEDIA (#3035, `overMedia(size:wording:)`): dark Liquid Glass — the
/// glass of the page's back button, in the dark style the chrome over media
/// is pinned to (#3008) — with the words in the brand primary, instead of
/// the prominent fill (#2409, reversed for that page). See `darkGlass`.
public final class AuthorFollowButton: AppButton {
    /// How long "✓ Following" stays before the button folds (#2409's
    /// confirmation, the same here).
    public static let confirmationDuration = AuthorFollowOffer.confirmationDuration

    /// The offer drawn now.
    public private(set) var offer: AuthorFollowOffer = .none
    /// Whether "✓ Following" is on show, waiting for its fold.
    public private(set) var isConfirming = false
    /// Told on a tap on Follow or Follow back: the host follows.
    public var onFollow: (() -> Void)?
    /// Told when the viewer confirms cancelling a request from the menu.
    public var onCancelRequest: (() -> Void)?
    /// Who the button follows, for VoiceOver ("Follow Ava Moreau").
    public var personName: String? { didSet { applyAccessibility() } }
    /// How the host words Follow back (#3035): "Follow back", or "Follow"
    /// where the line under the name says "Follows you".
    public let wording: AuthorFollowOffer.Wording

    /// THE WORDS ON THE DARK GLASS: the brand primary (`FF4A8D`, the same in
    /// both appearances), never changed for contrast — the glass is
    /// darkened instead (`darkGlassShade`).
    public static let darkGlassInk = Palette.tint
    /// ⚠️ THE GLASS IS DARKENED, NEVER THE PRIMARY (#3035): over a white
    /// picture (under the page's scrim) the dark glass turned a mid grey
    /// and the primary's words on it read 1.9:1 at the composer's 0.3 wash.
    /// Measured on the simulator, 2026-12-19, primary on the glass's ground:
    /// 0.6 → 3.6:1 over white, 5.8:1 over black (the owner's 3:1 floor for
    /// a semibold label, #2592); 0.75 → 4.9:1 and 6.0:1, the glass near
    /// black.
    public static let darkGlassShade = UIColor(white: 0, alpha: 0.6)

    private var fold: LoadingTimer?
    /// What runs as the button settles (`atFold`): the host's line changing
    /// in the fold's beat.
    private var afterFold: (@MainActor () -> Void)?
    /// The dark glass behind the words (`overMedia`), on the ground's rect.
    /// A sibling under the title, never its container: inside a glass's
    /// content the words would be drawn vibrant, not in the primary.
    private var darkGlass: UIVisualEffectView?

    /// - Parameters:
    ///   - size: `.row` for a band, `.compact` for a line of words.
    ///   - aspect: the row action's tinted ground; `.pill(.prominent)` where
    ///     it is the page's one Follow (#2409) — the full-screen page's author
    ///     line (#2651).
    ///   - wording: how Follow back is worded here (#3035).
    public init(size: AppButton.Size = .row, aspect: AppButton.Aspect = .rowAction, wording: AuthorFollowOffer.Wording = .offer) {
        self.wording = wording
        super.init(aspect: aspect, size: size, content: .title(Self.title(for: .follow, wording: wording)))
        // The trailing edge stays put through every morph: the "…" (the
        // band's) or the ♥ count (the caption row's) is there.
        morphAnchor = .trailing
        isHidden = true
        setContentCompressionResistancePriority(.required, for: .horizontal)
        setContentHuggingPriority(.required, for: .horizontal)
        // In a line of words, the line's height wins over the words' own.
        if size == .compact { setContentCompressionResistancePriority(.defaultLow, for: .vertical) }
        addAction(UIAction { [weak self] _ in self?.tapped() }, for: .primaryActionTriggered)
    }

    /// The Follow over media (#3035): on dark Liquid Glass, its words in the
    /// primary. Built as a material pill, so its morph and its load take
    /// the veil (`layer.render` draws no glass); the glass is the ground,
    /// so no ground is drawn over it (`currentGround`).
    public static func overMedia(size: AppButton.Size, wording: AuthorFollowOffer.Wording) -> AuthorFollowButton {
        let button = AuthorFollowButton(size: size, aspect: .pill(.material), wording: wording)
        let glass = UIVisualEffectView(effect: nil)
        glass.isUserInteractionEnabled = false
        glass.isAccessibilityElement = false
        // The back button's glass over media: the dark style the chrome is
        // pinned to there, whatever the device's appearance.
        glass.overrideUserInterfaceStyle = .dark
        glass.cornerConfiguration = .capsule()
        button.insertSubview(glass, at: 0)
        button.darkGlass = glass
        button.inkColor = darkGlassInk
        return button
    }

    /// Whether the button stands on dark glass (`overMedia`).
    public var wearsDarkGlass: Bool { darkGlass != nil }

    /// No ground over the glass: the glass is it.
    override public var currentGround: Ground? {
        darkGlass == nil ? super.currentGround : nil
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        guard let darkGlass else { return }
        darkGlass.frame = groundRect
        sendSubviewToBack(darkGlass)
    }

    /// The glass, once in a window: a glass made off screen contacts the
    /// render server and stalls headless CI simulators.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard let darkGlass, window != nil, darkGlass.effect == nil else { return }
        let glass = UIGlassEffect(style: .regular)
        glass.tintColor = Self.darkGlassShade
        darkGlass.effect = glass
    }

    /// Runs `work` as the button settles: now, or — while "✓ Following" is
    /// on show — as the button folds, so a host's line changes in the same
    /// beat (#3035: "Follows you" becomes "Friends" as the button folds). A
    /// later call replaces an earlier one still waiting.
    public func atFold(_ work: @escaping @MainActor () -> Void) {
        guard isConfirming else {
            afterFold = nil
            return work()
        }
        afterFold = work
    }

    /// Draws `offer`: animated when the change is seen on screen, at once
    /// otherwise (a row filled afresh, a reuse).
    public func show(_ offer: AuthorFollowOffer, animated: Bool) {
        let old = self.offer
        guard offer != old else { return }
        self.offer = offer
        let seen = animated && window != nil
        // A confirmation under way gives way to whatever comes next: a
        // private account's "Requested", an unfollow, a reuse.
        cancelFold()
        applyMenu()
        applyAccessibility()
        if offer.showsButton {
            let content = AppButton.Content.title(Self.title(for: offer, wording: wording))
            let selected = offer == .requested
            if isHidden {
                setContent(content, selected: selected, animated: false)
                appear(animated: seen)
            } else {
                setContent(content, selected: selected, animated: seen)
            }
            return
        }
        // Followed from the button's own invitation, on screen: say so, then
        // fold (#2419, as #2409's).
        if offer.confirmsFollow(from: old), seen, !isHidden {
            isConfirming = true
            setContent(AppButton.Content(title: "Following", symbol: AppSymbol.check.rawValue), selected: true, animated: true)
            fold = loadClock.schedule(Self.confirmationDuration) { [weak self] in
                guard let self else { return }
                fold = nil
                isConfirming = false
                foldAway(animated: window != nil)
                runAfterFold()
            }
            return
        }
        foldAway(animated: seen)
    }

    /// Folds away WHERE IT STANDS: a stand-in (its own pixels) scales out
    /// and fades in the band (or the caption's text column), while the
    /// controls' stack closes and the name takes the room back. ⚠️ Not
    /// `AppControl.disappear`: its stand-in rides the stack, and a
    /// trailing-pinned stack that shrinks slid it right, over the "…"
    /// (filmed, 2026-11-25).
    private func foldAway(animated: Bool) {
        guard animated, window != nil, !isHidden, let stack = superview,
              let band = stack.superview, let ghost = snapshotView(afterScreenUpdates: false) else {
            isHidden = true
            return
        }
        ghost.isUserInteractionEnabled = false
        ghost.frame = convert(bounds, to: band)
        band.addSubview(ghost)
        isHidden = true
        let reduced = UIAccessibility.isReduceMotionEnabled
        UIView.animate(
            withDuration: reduced ? AppearMotion.fadeDuration : AppearMotion.disappearDuration,
            delay: 0, options: [.curveEaseInOut, .allowUserInteraction]
        ) { band.layoutIfNeeded() }
        AppearMotion.disappear(ghost, reducesMotion: reduced, completion: { _ in ghost.removeFromSuperview() })
    }

    /// A confirmation given way: what waited for its fold runs now.
    private func cancelFold() {
        fold?.cancel()
        fold = nil
        isConfirming = false
        runAfterFold()
    }

    private func runAfterFold() {
        let work = afterFold
        afterFold = nil
        work?()
    }

    private func tapped() {
        switch offer {
        case .follow, .followBack: onFollow?()
        case .requested, .none, .following: break
        }
    }

    /// Requested: a tap opens the menu that cancels the request, the menu
    /// itself the button's action, so no frame shows the press alone.
    private func applyMenu() {
        guard offer == .requested else {
            showsMenuAsPrimaryAction = false
            menu = nil
            return
        }
        let cancel = UIAction(title: "Cancel Request", image: AppSymbol.closeMark.image(role: .control), attributes: .destructive) {
            [weak self] _ in self?.onCancelRequest?()
        }
        menu = UIMenu(children: [cancel])
        showsMenuAsPrimaryAction = true
    }

    private func applyAccessibility() {
        let name = personName.map { " " + $0 } ?? ""
        accessibilityLabel = switch offer {
        case .follow: "Follow" + name
        case .followBack: "Follow" + name + (wording == .offer ? " back" : "")
        case .requested: "Requested"
        case .following, .none: "Following"
        }
        accessibilityHint = offer == .requested ? "Offers to cancel your follow request." : nil
    }

    /// The words for an offer that draws a button, as `wording` says them.
    static func title(for offer: AuthorFollowOffer, wording: AuthorFollowOffer.Wording = .offer) -> String {
        offer.buttonTitle(wording) ?? "Follow"
    }

    #if DEBUG
    /// The confirmation's fold, run now. Tests.
    public func debugFold() {
        guard let fold else { return }
        fold.cancel()
        self.fold = nil
        isConfirming = false
        foldAway(animated: false)
        runAfterFold()
    }
    #endif
}
