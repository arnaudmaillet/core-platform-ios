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
/// OVER MEDIA (#3035, `overMedia(size:wording:)`): plain native Liquid
/// Glass — the glass of the sound's record on the same page
/// (`SoundRecordGlass`): `.regular`, no tint, the page's own style — with the
/// words in the brand primary, instead of the prominent fill (#2409,
/// reversed for that page). See `glass`.
///
/// FOLDED TO ITS GLYPH (#3044, `setFolded`): where the line beside it is too
/// short for the name, Follow is a round button with the person-plus glyph
/// (`AppSymbol.signup`, Unfollow's mirror), on the same glass and in the
/// same ink, and VoiceOver still says "Follow".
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

    /// THE WORDS ON THE GLASS: the brand primary (`FF4A8D`, the same in
    /// both appearances).
    ///
    /// ⚠️ THE GLASS IS NOT DARKENED (the owner, on device, 2026-12-19): a
    /// black tint (0.6) for the primary's contrast over white pictures read
    /// as a dark plate, far darker than the record's glass beside it. The
    /// bubble is the platform's own glass, as the record's.
    public static let glassInk = Palette.tint

    private var fold: LoadingTimer?
    /// What runs as the button settles (`atFold`): the host's line changing
    /// in the fold's beat.
    private var afterFold: (@MainActor () -> Void)?
    /// The glass behind the words (`overMedia`), on the ground's rect.
    /// A sibling under the title, never its container: inside a glass's
    /// content the words would be drawn vibrant, not in the primary.
    private var glass: UIVisualEffectView?
    /// Whether Follow and Follow back show the glyph alone (`setFolded`).
    public private(set) var isFolded = false
    /// The round face's width, its height (`setFolded`): 999, over the
    /// lowered resistance of a folded button.
    private lazy var roundWidth: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalTo: heightAnchor)
        width.priority = UILayoutPriority(999)
        return width
    }()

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

    /// The Follow over media (#3035): on native Liquid Glass, its words in the
    /// primary. Built as a material pill, so its morph and its load take
    /// the veil (`layer.render` draws no glass); the glass is the ground,
    /// so no ground is drawn over it (`currentGround`).
    public static func overMedia(size: AppButton.Size, wording: AuthorFollowOffer.Wording) -> AuthorFollowButton {
        let button = AuthorFollowButton(size: size, aspect: .pill(.material), wording: wording)
        let glass = UIVisualEffectView(effect: nil)
        glass.isUserInteractionEnabled = false
        glass.isAccessibilityElement = false
        glass.cornerConfiguration = .capsule()
        button.insertSubview(glass, at: 0)
        button.glass = glass
        button.inkColor = glassInk
        return button
    }

    /// Whether the button stands on glass (`overMedia`).
    public var wearsGlass: Bool { glass != nil }

    /// No ground over the glass: the glass is it.
    override public var currentGround: Ground? {
        glass == nil ? super.currentGround : nil
    }

    override public func layoutSubviews() {
        super.layoutSubviews()
        guard let glass else { return }
        glass.frame = groundRect
        sendSubviewToBack(glass)
    }

    /// The glass, once in a window: a glass made off screen contacts the
    /// render server and stalls headless CI simulators.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard let glass, window != nil, glass.effect == nil else { return }
        // No tint, no style of its own: the record's glass (`SoundRecordGlass`).
        glass.effect = UIGlassEffect(style: .regular)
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
        roundWidth.isActive = isFolded && (offer == .follow || offer == .followBack)
        if offer.showsButton {
            let content = face(for: offer)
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

    /// Folds Follow and Follow back into the round person-plus button
    /// (#3044), or unfolds them back into their word, at once: the host
    /// decides it per layout pass, from its measured widths. Requested keeps
    /// its word.
    public func setFolded(_ folded: Bool) {
        guard folded != isFolded else { return }
        isFolded = folded
        // The round face is as wide as it is tall: the word's resistance
        // gives way to it.
        setContentCompressionResistancePriority(folded ? .defaultHigh : .required, for: .horizontal)
        applyFace()
    }

    /// The face for `offer`: its word, or — folded, for Follow and Follow
    /// back — the glyph alone, the over-media fill face (#2777).
    private func face(for offer: AuthorFollowOffer) -> AppButton.Content {
        guard isFolded, offer == .follow || offer == .followBack else {
            return .title(Self.title(for: offer, wording: wording))
        }
        return .symbol(AppSymbol.signup.name(role: .overMedia))
    }

    /// Redraws the face for the fold, at once.
    private func applyFace() {
        let round = isFolded && (offer == .follow || offer == .followBack)
        roundWidth.isActive = round
        guard offer.showsButton, !isConfirming else { return }
        setContent(face(for: offer), selected: offer == .requested, animated: false)
        invalidateIntrinsicContentSize()
    }

    /// Whether the round face shows. Tests.
    public var showsRoundFace: Bool { roundWidth.isActive && !isHidden }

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
