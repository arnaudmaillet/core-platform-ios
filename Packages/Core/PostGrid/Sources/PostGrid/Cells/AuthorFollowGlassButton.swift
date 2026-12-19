import DesignSystem
import UIKit

/// THE FOLLOW OVER MEDIA (#3035): the media page's author line's Follow,
/// UIKit's own Liquid Glass button and nothing of ours.
///
/// ```
///   (◉) Noah Brandt  ( Follow )     Follow, Follow back: the one word
///   (◉) Ava Moreau   ( 👤🕒 )       Requested: the glyph; a tap offers Cancel Request
///   (◉) Noah Brandt                 followed from it: gone at once
///       👥 Friends
/// ```
///
/// THE PURE COMPONENT (the owner, on device, 2026-12-19: « comme il utilise
/// du liquidglass natif, il faut retirer complètement le fait que ça soit un
/// bouton custom et laisser le composant pur (UIKit doit gérer lui-même
/// l'animation de transition et changement d'état) »): a `UIButton` on
/// `UIButton.Configuration.glass()` — no `AppButton`, no morph, swell,
/// stand-in or loader veil of ours, no `UIVisualEffectView` beside it. A
/// state change is a new configuration set inside a UIKit animation, and
/// UIKit animates it: the glass reshapes, the content cross-fades, a glyph
/// swaps by the system's Replace (`symbolContentTransition`). The button
/// comes and goes the glass's own way (`MapHeardPillView`'s finding, #2948:
/// a glass configuration swapped for a plain one inside an animation
/// dematerializes, and back materializes), hidden inside the same animation
/// so the line's stack opens or closes around it. Every change of state is
/// that native morph and nothing else (the owner, 2026-12-19): title ↔
/// glyph, Follow → hidden, Follow → 🕒.
///
/// NO CONFIRMATION OVER MEDIA (the owner, on device, 2026-12-19: « le
/// bouton passe par un état de follow validé alors qu'il ne devrait pas ;
/// s'il n'y a pas de request à faire alors le bouton doit simplement
/// disparaître directement »): a follow that needs no request hides the
/// button at once — the glass's own dematerialize, the stack closing — and
/// the line under the name turns in the same beat ("Follows you" becomes
/// "👥 Friends", `atFold`). The lists' Follow keeps #2419's "✓ Following".
///
/// HERMETIC (the owner, 2026-12-19: « le grab du bouton doit être
/// complètement hermétique »): a touch that begins on it is its own until
/// the finger lifts (`claimTouchesBegunHere`, DesignSystem's
/// `TouchClaimRecognizer`) — no drag begun there pages the feed or starts
/// the screen's dismiss; a lift outside cancels the tap, as UIKit's
/// controls do.
///
/// ONLY "FOLLOW" IS A WORD (the owner, 2026-12-19: « au lieu du "requested"
/// en toutes lettres, peut-être plutôt utiliser l'icône de profile-horloge
/// […] utiliser que le label pour le mot "follow" »): Requested is
/// `AppSymbol.profileClock`, alone in a round glass, in its over-media fill
/// face (#2777). VoiceOver still says "Requested" (`AuthorFollowOffer+Button`).
///
/// - **The ink**: the primary's text on a dark ground (`ink`,
///   `Palette.brandTextOnDark`, `FF80AF`) on the platform's own glass, no
///   tint (the owner, 2026-12-19: the darkened glass read « trop foncé »).
/// - **The rules are the shared ones**: the offer's words and VoiceOver
///   (`AuthorFollowOffer+Button`) and Requested's menu
///   (`AuthorFollowOffer.cancelRequestMenu`), as the lists'
///   `AuthorFollowButton`.
/// - **Its height is the host's** (the author line pins it); its touch
///   reaches 44 pt; its trailing edge is the line's to keep.
/// - The glass is made once in a window: off one, it is a plain button with
///   the same content (a glass made off screen stalls headless CI).
public final class AuthorFollowGlassButton: UIButton {
    /// THE INK ON THE GLASS: the primary as text on a dark ground, lighter
    /// than the primary itself, which read too deep on the glass over a
    /// dark picture (the owner, on device, 2026-12-19: « un rose un peu plus
    /// clair pour que ça soit plus lisible »).
    public static let ink = Palette.brandTextOnDark

    /// How long a change of state takes: UIKit's spring, no bounce.
    static let motionDuration: TimeInterval = 0.35
    /// A round glyph's side, when the host has not laid the button out yet.
    static let roundSide: CGFloat = 34

    /// Its slot on the line (`AuthorFollowGlassSlot`) comes and goes with it.
    override public var isHidden: Bool {
        didSet { (superview as? AuthorFollowGlassSlot)?.isHidden = isHidden }
    }

    /// What the button shows: the word, or a glyph alone in a round glass.
    public enum Face: Equatable, Sendable {
        case word(String)
        /// The glyph's outline case; it is drawn in its over-media face.
        case glyph(AppSymbol)

        /// The word shown, nil for a glyph.
        public var word: String? {
            guard case .word(let word) = self else { return nil }
            return word
        }
    }

    /// The offer drawn now.
    public private(set) var offer: AuthorFollowOffer = .none
    /// What it shows now.
    public private(set) var face: Face
    /// Told on a tap on Follow or Follow back: the host follows.
    public var onFollow: (() -> Void)?
    /// Told when the viewer confirms cancelling a request from the menu.
    public var onCancelRequest: (() -> Void)?
    /// Who the button follows, for VoiceOver ("Follow Ava Moreau").
    public var personName: String? { didSet { applyAccessibility() } }
    /// How the host words Follow back: "Follow" where the line under the
    /// name says "Follows you" (#3035).
    public let wording: AuthorFollowOffer.Wording
    /// Whether its configuration is the glass one (once in a window).
    public private(set) var wearsGlass = false
    /// Whether its glass is dematerializing where it stands, before the
    /// button leaves the line (`hide`).
    public private(set) var isLeaving = false
    /// Whether the Cancel Request menu is closing back into the button.
    public private(set) var isMenuClosing = false
    /// The offer that came while the menu closed, drawn once it has.
    private var pendingOffer: (offer: AuthorFollowOffer, animated: Bool)?

    /// A glyph's glass is round: as wide as the host makes it tall. Under
    /// required, over a glyph's lowered hugging.
    private lazy var roundWidth: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalTo: heightAnchor)
        width.priority = UILayoutPriority(999)
        return width
    }()

    public init(wording: AuthorFollowOffer.Wording = .follow) {
        self.wording = wording
        face = .word(AuthorFollowOffer.follow.buttonTitle(wording) ?? "Follow")
        super.init(frame: .zero)
        isHidden = true
        apply(face, glass: false)
        // The word is never cut, and never stretched.
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addAction(UIAction { [weak self] _ in self?.tapped() }, for: .primaryActionTriggered)
        // Hermetic: a drag begun here is nobody else's.
        claimTouchesBegunHere()
        applyAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The glass, once in a window: a glass made off screen contacts the
    /// render server and stalls headless CI simulators. A hidden button
    /// waits: it comes in by the glass's own materialize.
    override public func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !wearsGlass, !isHidden else { return }
        UIView.performWithoutAnimation { apply(face, glass: true) }
    }

    /// The touch reaches 44 pt around the glass.
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let side = AppControl.Metrics.minimumHitSide
        let dx = max(0, (side - bounds.width) / 2)
        let dy = max(0, (side - bounds.height) / 2)
        return bounds.insetBy(dx: -dx, dy: -dy).contains(point)
    }

    /// Runs `work` as the button settles — always now: over media nothing
    /// waits, the button hides the moment the follow lands, so a host's
    /// line turns in the same beat. The lists' `AuthorFollowButton.atFold`,
    /// whose confirmation does wait, for one host API.
    public func atFold(_ work: @escaping @MainActor () -> Void) {
        work()
    }

    /// Draws `offer`: animated by UIKit when the change is seen on screen,
    /// at once otherwise (a page filled afresh, a reuse).
    public func show(_ offer: AuthorFollowOffer, animated: Bool) {
        // ⚠️ NEVER WHILE THE MENU CLOSES (the owner, on device, 2026-12-19:
        // after Cancel Request the glass came back elsewhere, over the name,
        // and jumped to its place). UIKit morphs the menu back into the
        // button as it closes; a new configuration in that very moment was a
        // second morph from wherever the first one stood. The change waits
        // for the menu to be home (`contextMenuInteraction(_:willEndFor:)`).
        guard !isMenuClosing else {
            pendingOffer = (offer, animated)
            return
        }
        guard offer != self.offer else { return }
        self.offer = offer
        let seen = animated && window != nil
        applyMenu()
        applyAccessibility()
        if let face = Self.face(for: offer, wording: wording) {
            present(face, animated: seen)
            return
        }
        // Followed (no request needed), the viewer's own post, a reuse: the
        // button goes at once — no confirmation over media (the owner,
        // 2026-12-19).
        hide(animated: seen)
    }

    /// The face an offer shows at rest; nil when it shows no button.
    public static func face(for offer: AuthorFollowOffer, wording: AuthorFollowOffer.Wording) -> Face? {
        switch offer {
        case .follow, .followBack: .word(offer.buttonTitle(wording) ?? "Follow")
        case .requested: .glyph(.profileClock)
        case .following, .none: nil
        }
    }

    /// THE CONFIGURATION FOR A FACE: UIKit's glass in a window (`glass`),
    /// its plain twin off one or while the glass comes; nil, the empty plain
    /// one it leaves by. The word
    /// semibold at the row action's size (the app's subheadline); a glyph
    /// alone in its over-media face, swapped by the system's Replace.
    static func configuration(for face: Face?, glass: Bool, visible: Bool = true) -> UIButton.Configuration {
        var configuration = glass ? UIButton.Configuration.glass() : UIButton.Configuration.plain()
        configuration.cornerStyle = .capsule
        let ink = visible ? Self.ink : .clear
        configuration.baseForegroundColor = ink
        let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
        configuration.preferredSymbolConfigurationForImage = UIImage.SymbolConfiguration(font: font, scale: .medium)
        configuration.symbolContentTransition = UISymbolContentTransition(.replace)
        switch face {
        case .word(let word)?:
            configuration.attributedTitle = AttributedString(word, attributes: AttributeContainer([.font: font]))
            configuration.contentInsets = NSDirectionalEdgeInsets(
                top: 0, leading: Spacing.md, bottom: 0, trailing: Spacing.md
            )
        case .glyph(let symbol)?:
            // ⚠️ IN ITS INK, NOT TEMPLATE: the glass draws a template image
            // vibrant, white whatever `baseForegroundColor` says (seen on the
            // simulator, 2026-12-19; PLATFORM_TRAPS § glass): the word keeps
            // its ink, the glyph needs its own.
            configuration.image = symbol.image(role: .overMedia)?.withTintColor(ink, renderingMode: .alwaysOriginal)
            configuration.contentInsets = .zero
        case nil:
            // Nothing: what the button leaves as it goes.
            configuration.contentInsets = .zero
        }
        return configuration
    }

    // MARK: - States, UIKit's motion

    /// Shows `face`: in a UIKit animation when seen — UIKit morphs the
    /// glass and its content from the old configuration to the new. No
    /// motion of ours (the owner, 2026-12-19): no fade, no scale, no
    /// stand-in.
    ///
    /// ⚠️ FROM HIDDEN, IN PLACE (the owner, on device, 2026-12-19: the
    /// button slid, its word stood out of its glass, it crossed the name).
    /// Unhidden inside the animation, the line's stack grew it from nothing
    /// at the name's edge while the glass came: the frame, not the glass,
    /// moved. Now the line takes its final layout at once with the button
    /// there but unseen (the plain twin in a clear ink: the very size it
    /// will have), and only then does UIKit materialize the glass and its
    /// content where they stand.
    private func present(_ face: Face, animated: Bool) {
        isLeaving = false
        guard animated else {
            setFace(face)
            isHidden = false
            apply(face, glass: window != nil)
            return
        }
        guard !isHidden else {
            UIView.performWithoutAnimation {
                setFace(face)
                configuration = Self.configuration(for: face, glass: false, visible: false)
                wearsGlass = false
                isHidden = false
                stackLayoutRoot?.layoutIfNeeded()
            }
            animate(layout: false) { self.apply(face, glass: true) }
            return
        }
        // Word ↔ glyph: the glass reshapes with its own bounds, the line's
        // other items staying where they are (the button is its last one).
        animate(layout: true) {
            self.setFace(face)
            self.apply(face, glass: true)
        }
    }

    /// Hides the button: in a UIKit animation when seen — the glass
    /// dematerializes WHERE IT STANDS into its plain twin in a clear ink
    /// (the same size: nothing moves, its content goes with the glass), and
    /// only once it has gone does the button leave the line, at once.
    /// ⚠️ NOT HIDDEN INSIDE THE ANIMATION: the line's stack then closed it
    /// to nothing as the glass went, and on device the glass slid left and
    /// its word stood out of it (the owner, 2026-12-19).
    private func hide(animated: Bool) {
        guard animated, window != nil, !isHidden else {
            isHidden = true
            return
        }
        let face = self.face
        isLeaving = true
        animate(layout: false, changes: {
            self.configuration = Self.configuration(for: face, glass: false, visible: false)
            self.wearsGlass = false
        }, completion: { [weak self] in self?.finishLeaving() })
    }

    /// The glass gone, the button leaves the line at once — unless it was
    /// shown again meanwhile.
    private func finishLeaving() {
        guard isLeaving else { return }
        isLeaving = false
        UIView.performWithoutAnimation {
            isHidden = true
            stackLayoutRoot?.layoutIfNeeded()
        }
    }

    #if DEBUG
    /// The dematerialize's end, now. Tests.
    public func debugFinishLeaving() { finishLeaving() }
    #endif

    /// `changes` inside UIKit's spring — the block UIKit animates its own
    /// configuration change in — with the line laid out in it only when the
    /// button's own size changes (`layout`).
    private func animate(layout: Bool, changes: @escaping () -> Void, completion: (() -> Void)? = nil) {
        // In its slot the line never moves: only the slot lays the glass out.
        let root = layout ? (superview as? AuthorFollowGlassSlot) ?? stackLayoutRoot : nil
        UIView.animate(
            springDuration: Self.motionDuration, bounce: 0, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState],
            animations: {
                changes()
                root?.layoutIfNeeded()
            },
            completion: { [weak self] _ in
                self?.realign()
                completion?()
            }
        )
    }

    private func setFace(_ face: Face) {
        self.face = face
        let round: Bool
        if case .glyph = face { round = true } else { round = false }
        roundWidth.isActive = round
        // A glyph's glass takes the round width, at the host's height: its
        // hugging gives way to both (at `.defaultHigh` it tied with the
        // line's height pin and the glass shrank to the glyph, seen on the
        // simulator); the word hugs its words.
        setContentHuggingPriority(round ? .defaultLow : .required, for: .horizontal)
    }

    private func apply(_ face: Face, glass: Bool) {
        configuration = Self.configuration(for: face, glass: glass)
        wearsGlass = glass
    }

    // MARK: - Taps, menu, VoiceOver

    override public func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        willEndFor configuration: UIContextMenuConfiguration,
        animator: (any UIContextMenuInteractionAnimating)?
    ) {
        super.contextMenuInteraction(interaction, willEndFor: configuration, animator: animator)
        guard let animator else { return }
        menuWillClose()
        animator.addCompletion { [weak self] in self?.menuDidClose() }
    }

    private func menuWillClose() {
        isMenuClosing = true
    }

    /// The menu home: what came meanwhile is drawn now, by UIKit's own morph.
    ///
    /// ⚠️ ONE TURN LATER, AND PUT BACK WHERE THE LINE SAYS (the owner, on
    /// device, 2026-12-19: back from Cancel Request the whole button stood
    /// ~15 pt left, over the name, for a second, then jumped home — while
    /// the layout log had it in its place). UIKit hands the button back
    /// from its menu at the centre it had when the menu opened — the round
    /// glass's, 17 pt in — and nothing laid it out again until the next pass.
    /// So the change waits for UIKit to be done with it, and the slot puts
    /// it back where the layout has it.
    private func menuDidClose() {
        isMenuClosing = false
        DispatchQueue.main.async { [weak self] in self?.applyPending() }
    }

    private func applyPending() {
        realign()
        guard !isMenuClosing, let pending = pendingOffer else { return }
        pendingOffer = nil
        show(pending.offer, animated: pending.animated)
    }

    /// The button back on the frame its line lays out for it.
    private func realign() {
        let host = (superview as? AuthorFollowGlassSlot) ?? superview
        host?.setNeedsLayout()
        host?.layoutIfNeeded()
    }

    #if DEBUG
    /// The menu closing, and closed. Tests.
    public func debugMenuWillClose() { menuWillClose() }
    public func debugMenuDidClose() {
        isMenuClosing = false
        applyPending()
    }
    #endif

    private func tapped() {
        switch offer {
        case .follow, .followBack: onFollow?()
        case .requested, .none, .following: break
        }
    }

    private func applyMenu() {
        guard offer == .requested else {
            showsMenuAsPrimaryAction = false
            menu = nil
            return
        }
        menu = AuthorFollowOffer.cancelRequestMenu { [weak self] in self?.onCancelRequest?() }
        showsMenuAsPrimaryAction = true
    }

    private func applyAccessibility() {
        accessibilityLabel = offer.accessibilityLabel(personName: personName, wording: wording)
        accessibilityHint = offer.accessibilityHint
    }
}
