import DesignSystem
import UIKit

/// THE FOLLOW OVER MEDIA (#3035, bare since #3143): the media page's author
/// line's Follow, its word or its glyph alone on the picture.
///
/// ```
///   (◉) Noah Brandt    Follow       Follow, Follow back: the one word
///   (◉) Ava Moreau                  Requested: no button, the line says it
///       Requested
///   (◉) Noah Brandt                 followed from it: gone at once
///       👥 Friends
/// ```
///
/// NO GLASS (#3143, the owner, 2026-12-23): on a media page glass means a
/// fixed control that floats over the content. Follow belongs to the post
/// and leaves with it, so it stands bare in both its forms, like ♥ ☆ ↗. It
/// was UIKit's glass button (#3035), and keeps that button's frame, so the
/// name beside it keeps its width.
///
/// NO CONFIRMATION OVER MEDIA (the owner, on device, 2026-12-19: « le
/// bouton passe par un état de follow validé alors qu'il ne devrait pas ;
/// s'il n'y a pas de request à faire alors le bouton doit simplement
/// disparaître directement »): a follow that needs no request hides the
/// button at once, and the line under the name turns in the same beat
/// ("Follows you" becomes "Friends", `atFold`).
///
/// ONE STATE (the owner, on device, 2026-12-19: « on va juste mettre le
/// bouton follow et le faire disparaître (plus d'état) et on va mettre le
/// label requested en dessous du username »): Follow, or nothing. A request
/// to a private account hides it, as a follow does, and the line under the
/// name says "Requested" (`AuthorContextLine.requested`); the request is
/// withdrawn from the profile. The button only ever comes and goes, by a
/// short fade where it stands (`fadeDuration`).
///
/// HERMETIC (the owner, 2026-12-19: « le grab du bouton doit être
/// complètement hermétique »): a touch that begins on it is its own until
/// the finger lifts (`claimTouchesBegunHere`, DesignSystem's
/// `TouchClaimRecognizer`) — no drag begun there pages the feed or starts
/// the screen's dismiss; a lift outside cancels the tap, as UIKit's
/// controls do.
///
/// - **The ink**: the primary's text on a dark ground (`ink`,
///   `Palette.brandTextOnDark`, `FF80AF`). Its shadow is the host's, the
///   one the words beside it wear.
/// - **The rules are the shared ones**: the offer's words and VoiceOver
///   (`AuthorFollowOffer+Button`), as the lists' `AuthorFollowButton`.
/// - **Its height is the host's** (the author line pins it); its touch
///   reaches 44 pt; its trailing edge is the line's to keep.
///
/// FOLDED TO ITS GLYPH (#3044, `setFolded`): where the line beside it is too
/// short for the name, Follow is the person-plus glyph alone
/// (`AppSymbol.signup`, Unfollow's mirror) in the same ink, and VoiceOver
/// still says "Follow".
public final class AuthorFollowBareButton: UIButton {
    /// THE INK: the primary as text on a dark ground, lighter than the
    /// primary itself, which read too deep over a dark picture (the owner,
    /// on device, 2026-12-19: « un rose un peu plus clair pour que ça soit
    /// plus lisible »).
    public static let ink = Palette.brandTextOnDark

    /// The fade it comes and goes by: the sound bubble's cross-fade.
    static let fadeDuration: TimeInterval = 0.2
    /// The glyph's side, when the host has not laid the button out yet.
    static let glyphSide: CGFloat = 34
    /// The glyph at the visual size of the ♥ beside it (#3143): 22 pt of
    /// ink, the heart's own height at `SnapAuthorLineActions`'s 19 pt. Fixed,
    /// as those icons are.
    static let glyphConfiguration = UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold, scale: .large)

    /// Its slot on the line (`AuthorFollowBareSlot`) comes and goes with it.
    override public var isHidden: Bool {
        didSet { (superview as? AuthorFollowBareSlot)?.isHidden = isHidden }
    }

    /// What the button shows: the word, or a glyph alone.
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
    /// Who the button follows, for VoiceOver ("Follow Ava Moreau").
    public var personName: String? { didSet { applyAccessibility() } }
    /// How the host words Follow back: "Follow" where the line under the
    /// name says "Follows you" (#3035).
    public let wording: AuthorFollowOffer.Wording
    /// Whether it is fading out where it stands, before it leaves the line
    /// (`hide`).
    public private(set) var isLeaving = false
    /// Which leave is running: an earlier fade's end is not a later one's.
    private var leaves = 0
    /// Whether Follow and Follow back show the person-plus glyph alone
    /// (`setFolded`, #3044).
    public private(set) var isFolded = false

    /// A glyph's button is as wide as the host makes it tall. Under
    /// required, over a glyph's lowered hugging.
    private lazy var glyphWidth: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalTo: heightAnchor)
        width.priority = UILayoutPriority(999)
        return width
    }()

    public init(wording: AuthorFollowOffer.Wording = .follow) {
        self.wording = wording
        face = .word(AuthorFollowOffer.follow.buttonTitle(wording) ?? "Follow")
        super.init(frame: .zero)
        isHidden = true
        configuration = Self.configuration(for: face)
        // The word is never cut, and never stretched.
        setContentCompressionResistancePriority(.required, for: .horizontal)
        addAction(UIAction { [weak self] _ in self?.tapped() }, for: .primaryActionTriggered)
        // Hermetic: a drag begun here is nobody else's.
        claimTouchesBegunHere()
        applyAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The touch reaches 44 pt around the word or the glyph.
    override public func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        let side = AppControl.Metrics.minimumHitSide
        let dx = max(0, (side - bounds.width) / 2)
        let dy = max(0, (side - bounds.height) / 2)
        return bounds.insetBy(dx: -dx, dy: -dy).contains(point)
    }

    /// Runs `work` as the button settles — always now: over media nothing
    /// waits, the button goes the moment the follow lands, so a host's
    /// line turns in the same beat. The lists' `AuthorFollowButton.atFold`,
    /// whose confirmation does wait, for one host API.
    public func atFold(_ work: @escaping @MainActor () -> Void) {
        work()
    }

    /// Draws `offer`: by a fade when the change is seen on screen, at once
    /// otherwise (a page filled afresh, a reuse).
    public func show(_ offer: AuthorFollowOffer, animated: Bool) {
        guard offer != self.offer else { return }
        self.offer = offer
        let seen = animated && window != nil
        applyAccessibility()
        if let face = Self.face(for: offer, wording: wording, folded: isFolded) {
            present(face, animated: seen)
            return
        }
        // Followed (no request needed), the viewer's own post, a reuse: the
        // button goes at once — no confirmation over media (the owner,
        // 2026-12-19).
        hide(animated: seen)
    }

    /// The face an offer shows at rest — `folded`, Follow's glyph (#3044);
    /// nil when it shows no button.
    public static func face(
        for offer: AuthorFollowOffer, wording: AuthorFollowOffer.Wording, folded: Bool = false
    ) -> Face? {
        switch offer {
        case .follow, .followBack: folded ? .glyph(.signup) : .word(offer.buttonTitle(wording) ?? "Follow")
        // Requested is the line's word now (the owner, 2026-12-19).
        case .requested, .following, .none: nil
        }
    }

    /// THE CONFIGURATION FOR A FACE: UIKit's plain button, no ground. The
    /// word semibold at the row action's size (the app's subheadline), inset
    /// as it was in its glass, so the line beside it keeps its widths; a
    /// glyph alone in its over-media face.
    static func configuration(for face: Face) -> UIButton.Configuration {
        var configuration = UIButton.Configuration.plain()
        configuration.baseForegroundColor = ink
        switch face {
        case .word(let word):
            let font = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)
            configuration.attributedTitle = AttributedString(word, attributes: AttributeContainer([.font: font]))
            configuration.contentInsets = NSDirectionalEdgeInsets(
                top: 0, leading: Spacing.md, bottom: 0, trailing: Spacing.md
            )
        case .glyph(let symbol):
            configuration.image = symbol.image(role: .overMedia)
            configuration.preferredSymbolConfigurationForImage = glyphConfiguration
            configuration.contentInsets = .zero
        }
        return configuration
    }

    /// Folds Follow and Follow back into the person-plus glyph (#3044), or
    /// unfolds them back into their word, at once: the host decides it per
    /// layout pass, from its measured widths.
    public func setFolded(_ folded: Bool) {
        guard folded != isFolded else { return }
        isFolded = folded
        guard !isHidden, let face = Self.face(for: offer, wording: wording, folded: folded) else { return }
        UIView.performWithoutAnimation { draw(face) }
    }

    /// Whether the glyph shows, not the word. Tests.
    public var showsGlyph: Bool { !isHidden && face.word == nil }

    // MARK: - Coming and going

    /// Shows `face`, fading it in when seen.
    ///
    /// ⚠️ IN PLACE (the owner, on device, 2026-12-19: the button slid and
    /// crossed the name): the line takes its final layout at once, the
    /// button there but unseen, and only its opacity moves.
    private func present(_ face: Face, animated: Bool) {
        let comesIn = isHidden || isLeaving
        isLeaving = false
        UIView.performWithoutAnimation {
            draw(face)
            if comesIn, animated { alpha = 0 }
            isHidden = false
            if comesIn { stackLayoutRoot?.layoutIfNeeded() }
        }
        guard comesIn, animated else { return standAtOnce() }
        fade(to: 1)
    }

    /// Hides the button: when seen, it fades where it stands, and only once
    /// it has gone does it leave the line, at once — never inside the
    /// animation, where the line's stack closed it to nothing as it went.
    /// It takes no touch from the first frame of the fade.
    private func hide(animated: Bool) {
        guard animated, window != nil, !isHidden else {
            isLeaving = false
            isHidden = true
            return standAtOnce()
        }
        guard !isLeaving else { return }
        isLeaving = true
        leaves += 1
        let leave = leaves
        fade(to: 0) { [weak self] in
            guard let self, leave == leaves else { return }
            finishLeaving()
        }
    }

    /// Faded, the button leaves the line at once — unless it was shown
    /// again meanwhile.
    private func finishLeaving() {
        guard isLeaving else { return }
        isLeaving = false
        UIView.performWithoutAnimation {
            isHidden = true
            standAtOnce()
            stackLayoutRoot?.layoutIfNeeded()
        }
    }

    #if DEBUG
    /// The fade's end, now. Tests.
    public func debugFinishLeaving() { finishLeaving() }
    #endif

    /// An opacity, not a motion: Reduce Motion keeps it.
    private func fade(to alpha: CGFloat, completion: (() -> Void)? = nil) {
        UIView.animate(
            withDuration: Self.fadeDuration, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState, .curveEaseOut],
            animations: { self.alpha = alpha },
            completion: { _ in completion?() }
        )
    }

    /// Whole, with no fade left running.
    private func standAtOnce() {
        layer.removeAnimation(forKey: "opacity")
        alpha = 1
    }

    private func draw(_ face: Face) {
        self.face = face
        let isGlyph = face.word == nil
        glyphWidth.isActive = isGlyph
        // A glyph takes the line's height as its width: its hugging gives
        // way to both (at `.defaultHigh` it tied with the line's height pin
        // and the button shrank to the glyph); the word hugs its words.
        setContentHuggingPriority(isGlyph ? .defaultLow : .required, for: .horizontal)
        configuration = Self.configuration(for: face)
    }

    // MARK: - Taps, VoiceOver

    private func tapped() {
        switch offer {
        case .follow, .followBack: onFollow?()
        case .requested, .none, .following: break
        }
    }

    private func applyAccessibility() {
        accessibilityLabel = offer.accessibilityLabel(personName: personName, wording: wording)
        accessibilityHint = offer.accessibilityHint
    }
}
