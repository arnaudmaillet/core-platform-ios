import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import PostSurfaces
import UIKit

/// LAYOUT 1'S AUTHOR LINE (#2651, revised by the owner 2026-12-01 and
/// 2026-12-19, #3035): the author directly above the caption — the face, the
/// name over who they are to the viewer, then Follow, bare (#3143).
///
/// ```
///   (◉) Noah Brandt     Follow        Follows you: Follow, never "Follow back"
///       Follows you
///   (◉) Tessa Lima                    followed: no button
///       👥 Friends
///   (◉) Rita Moreno     Follow        anyone else, or not known yet
///       @rita.moreno
///   caption…
/// ```
///
/// - **The name over one context line** (`AuthorContextLine`, the mapping
///   the lists' band shares, #3036), the two centred on the face. The name
///   wears no friends mark here: the line under it says it.
/// - **Follow is bare** (`AuthorFollowBareButton`, #3143: on a media page
///   glass is a fixed control's, never the post's own): the word "Follow"
///   alone, for a follower too, since the line says "Follows you"; no
///   confirmation (a follow hides it at once), a hermetic touch, a fade.
/// - **Changes cross-fade** (#2419's rule): a relation landing late fades
///   "@handle" into "Follows you" or "Friends"; following back turns
///   "Follows you" into "Friends" as the button goes (`atFold`).
/// - **One element for VoiceOver**: "Noah Brandt, follows you".
/// - **Its sizes are in one place** (`Metrics`), for the owner to tune.
/// - **One answer for all** (`AuthorContextDrawing`): the screen binds the
///   line to the page's author (`AuthorMarkBinding`), and the line and the
///   button never disagree.
/// - A tap on the face or the name opens the profile (#2145), the host's.
/// - **The actions after Follow** (#3044, the default since #3060):
///   ♥ ☆ ↗ (the owner, 2026-12-21; 💬 is the toolbar's, #3090)
///   spread evenly over the screen's right half (`setActions`), centred on
///   the face. They keep their width, Follow comes next and the name
///   truncates; under the
///   name's floor Follow folds to its person-plus glyph
///   (`SnapAuthorLineFit`, decided per layout pass).
///
/// ```
///   (◉) Bruno Co…    Follow     ♥     ☆     ↗
///       Follows y…              309   40    716
/// ```
final class SnapAuthorLineView: UIView, AuthorFollowDrawing, AuthorContextDrawing {
    /// THE LINE'S SIZES, in one place (the owner, 2026-12-01: "a little
    /// bigger" than #2651's first line, 32 / 14 / 30 / 12 pt). The face sets
    /// the line's height; the two lines and Follow stand on its centre.
    enum Metrics {
        /// The face's side: the line's height. The name and the context
        /// line fit in it at the default text size (`SnapLayoutsTests`), so
        /// it stays 36 rather than the band's two-line 40.
        static let faceSide: CGFloat = 36
        /// The name: the app's body, 16 pt at the default size, semibold.
        static let nameTextStyle: UIFont.TextStyle = .body
        static let nameWeight: UIFont.Weight = .semibold
        /// The context line: the app's footnote, 13 pt, regular — the band's
        /// second line.
        static let contextTextStyle: UIFont.TextStyle = .footnote
        /// Name → context line.
        static let lineGap: CGFloat = 0
        /// The largest text size the two lines follow.
        static let maximumTextSize: UIContentSizeCategory = .accessibilityMedium
        /// Follow: as tall as the face (the owner, 2026-12-21), as wide as
        /// that when folded, its word the row action's size (the app's
        /// subheadline), semibold. Bare since #3143, it keeps the frame its
        /// glass had: the name's width is measured against it.
        static let followHeight: CGFloat = faceSide
        /// Face → name, and name → Follow.
        static let faceGap: CGFloat = Spacing.sm
        static let followGap: CGFloat = Spacing.md
        /// Follow (or the name) → the actions (#3044).
        static let actionsGap: CGFloat = Spacing.md
        /// The actions' share of the SCREEN (#3044, the owner 2026-12-20: « la
        /// moitié de l'écran en largeur »): the screen's right half, edge to
        /// edge, the icons spread evenly and centred on it (the owner,
        /// 2026-12-21: the line, inset at both ends, put them off its axis).
        static let actionsShare: CGFloat = 0.5
    }

    let avatarView = AvatarView(diameter: Metrics.faceSide, size: .avatar)
    /// The name, plain: no mark after it on this line (#3035).
    let nameLabel = FriendsNameLabel()
    /// Who the author is to the viewer (#3035).
    let contextLine = AuthorContextLineView()
    /// Follow, in a slot of its word's width: the line never moves for it
    /// (`AuthorFollowBareSlot`).
    let followSlot = AuthorFollowBareSlot(wording: .follow)
    var followButton: AuthorFollowBareButton { followSlot.button }
    /// A tap on the face or the name.
    var onAuthorTapped: (() -> Void)?

    /// The two lines, one element for VoiceOver and one target for a tap.
    private let identity = UIStackView()
    /// The face, the two lines and Follow.
    private let stack = UIStackView()
    /// The post's actions at the trailing end (#3044), nil off the flag.
    private(set) var actions: SnapAuthorLineActions?
    /// What the actions' presence switches: the stack's end before them, the
    /// group's own place.
    private var actionConstraints: [NSLayoutConstraint] = []
    /// Follow's word width at a text size, measured while it shows the word:
    /// what the fold weighs once it shows the glyph.
    private var followWordWidth: (category: UIContentSizeCategory, width: CGFloat)?

    init() {
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.author-line"
        // Over the media, in white: the disc wears the dark plate.
        avatarView.overrideUserInterfaceStyle = .dark
        nameLabel.font = UIFont.scaledFont(forTextStyle: Metrics.nameTextStyle, weight: Metrics.nameWeight)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.maximumContentSizeCategory = Metrics.maximumTextSize
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.isAccessibilityElement = false
        // Over the media: white at the secondary opacity, the dark look's.
        contextLine.overrideUserInterfaceStyle = .dark
        contextLine.font = .appFont(forTextStyle: Metrics.contextTextStyle)
        contextLine.textColor = .secondaryLabel
        contextLine.maximumTextSize = Metrics.maximumTextSize
        // The caption's legibility on any picture: a soft shadow under the words.
        // Follow wears it too: no glass carries it any more (#3143).
        for view in [nameLabel, contextLine, followButton] as [UIView] {
            view.layer.shadowColor = UIColor.black.cgColor
            view.layer.shadowOpacity = 0.5
            view.layer.shadowRadius = 3
            view.layer.shadowOffset = CGSize(width: 0, height: 1)
        }
        identity.addArrangedSubview(nameLabel)
        identity.addArrangedSubview(contextLine)
        identity.axis = .vertical
        identity.alignment = .leading
        identity.spacing = Metrics.lineGap
        // Both lines give way before Follow, which is never cut.
        identity.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contextLine.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [avatarView, identity, followSlot] { stack.addArrangedSubview(view) }
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Metrics.faceGap
        stack.setCustomSpacing(Metrics.followGap, after: identity)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        let follow = followButton.heightAnchor.constraint(equalToConstant: Metrics.followHeight)
        follow.priority = .defaultHigh
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            avatarView.widthAnchor.constraint(equalToConstant: Metrics.faceSide),
            avatarView.heightAnchor.constraint(equalToConstant: Metrics.faceSide),
            follow,
        ])
        avatarView.isUserInteractionEnabled = true
        identity.isUserInteractionEnabled = true
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        identity.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        identity.isAccessibilityElement = true
        identity.accessibilityTraits = .button
        identity.accessibilityHint = "Opens the profile."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The actions after Follow (#3044)

    /// Stands `group` — the page's actions — at the line's trailing end,
    /// over the screen's right half, or takes them away (nil).
    /// The group stays the page footer's: its taps, counts and states are
    /// bound there (`SnapPageFooter`).
    func setActions(_ group: SnapAuthorLineActions?) {
        guard group !== actions else { return }
        NSLayoutConstraint.deactivate(actionConstraints)
        actionConstraints = []
        if let old = actions, old.superview === self { old.removeFromSuperview() }
        actions = group
        followSlot.setFolded(false)
        defer { applyAccessibility() }
        guard let group else { return }
        group.translatesAutoresizingMaskIntoConstraints = false
        group.setContentCompressionResistancePriority(.required, for: .horizontal)
        group.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(group)
        // The screen's right half: the page the line stands on, edge to edge
        // (the line itself is inset at both ends).
        let page: UIView = superview ?? self
        actionConstraints = [
            group.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            group.widthAnchor.constraint(equalTo: page.widthAnchor, multiplier: Metrics.actionsShare),
            // Centred on the face; the 44 pt targets reach past the line.
            group.centerYAnchor.constraint(equalTo: avatarView.centerYAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: group.leadingAnchor, constant: -Metrics.actionsGap),
        ]
        NSLayoutConstraint.activate(actionConstraints)
        setNeedsLayout()
    }

    /// The fold, per layout pass (`SnapAuthorLineFit`): measured widths in,
    /// Follow's face out. A change asks for one more pass.
    override func layoutSubviews() {
        super.layoutSubviews()
        guard let actions else { return }
        let fit = SnapAuthorLineFit.resolve(fitInput(width: bounds.width, actions: actionsSpan))
        let round = fit.follow == .round
        guard round != followButton.isFolded else { return }
        followSlot.setFolded(round)
        setNeedsLayout()
    }

    /// How much of the line the actions take: from their group's leading
    /// edge (the screen's middle) to the line's end.
    private var actionsSpan: CGFloat {
        guard let actions, actions.bounds.width > 0 else { return bounds.width * Metrics.actionsShare }
        return max(0, bounds.width - actions.frame.minX)
    }

    /// The line's widths as they stand, for `width`.
    private func fitInput(width: CGFloat, actions: CGFloat) -> SnapAuthorLineFit.Input {
        let category = traitCollection.preferredContentSizeCategory
        let showsWord = followButton.face.word != nil
        if !followButton.isFolded, !followButton.isHidden, showsWord {
            followWordWidth = (category, followButton.intrinsicContentSize.width)
        }
        let word = followWordWidth?.category == category ? followWordWidth?.width : nil
        // A glyph is as wide as the line's Follow is tall.
        let unfoldedGlyph = !showsWord && !followButton.isFolded
        let shown = unfoldedGlyph ? Metrics.followHeight : word ?? followButton.intrinsicContentSize.width
        let name = max(nameLabel.intrinsicContentSize.width, contextLine.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize).width)
        return SnapAuthorLineFit.Input(
            width: width, face: Metrics.faceSide, faceGap: Metrics.faceGap, name: name,
            followWord: followButton.isHidden ? nil : shown,
            followRound: Metrics.followHeight, followGap: Metrics.followGap,
            actions: actions, actionsGap: Metrics.actionsGap
        )
    }

    /// Follow's 44 pt target reaches past the line's 36 pt, where neither the
    /// line nor its stack would hand it the touch (#3143).
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isHidden, alpha > 0.01, isUserInteractionEnabled, followTakes(point, with: event) { return followButton }
        return super.hitTest(point, with: event)
    }

    /// Whether Follow, on the line and not on its way out, is under `point`.
    private func followTakes(_ point: CGPoint, with event: UIEvent?) -> Bool {
        !followButton.isHidden && !followButton.isLeaving
            && followButton.point(inside: convert(point, to: followButton), with: event)
    }

    /// The actions' targets and Follow's reach past the line's height.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) || followTakes(point, with: event) { return true }
        guard let actions, !actions.isHidden else { return false }
        return actions.point(inside: convert(point, to: actions), with: event)
    }

    /// Draws `model`'s author: the face (the initials, the picture over
    /// them), the name and, until the relation is known, the handle under
    /// it. The line's relation and Follow come from the binding.
    func setAuthor(_ model: FeedItemDisplayModel, pipeline: ImagePipeline?) {
        nameLabel.text = model.authorName
        followButton.personName = model.authorName
        contextLine.configure(line: .handle, handle: model.authorHandle ?? "", age: nil)
        applyAccessibility()
        avatarView.setMonogram(MonogramAvatarView.monogram(name: model.authorName, handle: model.authorHandle ?? ""))
        avatarView.setPicture(model.avatarURL, pipeline: pipeline)
        if actions != nil { setNeedsLayout() }
    }

    @objc private func authorTapped() {
        onAuthorTapped?()
    }

    /// "Noah Brandt, follows you": the name and the line, one element —
    /// then Follow and, beside it (#3044), the actions shown: ♥ ☆ ↗.
    private func applyAccessibility() {
        identity.accessibilityLabel = contextLine.spokenIdentity(name: nameLabel.name, spokenAge: nil)
        accessibilityElements = actions.map { ([identity, followButton] as [Any]) + $0.actionElements }
    }

    // MARK: - AuthorFollowDrawing, AuthorContextDrawing

    /// No mark after the name on this line (#3035): the context line says
    /// "Friends".
    func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {}

    func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        followButton.show(offer, animated: animated)
        // Follow came or went: the fold is weighed again (#3044).
        if actions != nil { setNeedsLayout() }
    }

    /// The line, in the button's beat: a follow back's "Friends" lands as
    /// the button goes — at once over media (`atFold`).
    func drawAuthorContext(_ line: AuthorContextLine, animated: Bool) {
        followButton.atFold { [weak self] in
            guard let self else { return }
            contextLine.setLine(line, animated: animated && window != nil)
            applyAccessibility()
        }
    }

    var drawsAuthorMarkOnScreen: Bool { window != nil }
}
