import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import PostSurfaces
import UIKit

/// LAYOUT 1'S AUTHOR LINE (#2651, revised by the owner 2026-12-01 and
/// 2026-12-19, #3035): the author directly above the caption — the face, the
/// name over who they are to the viewer, then Follow on UIKit's glass.
///
/// ```
///   (◉) Noah Brandt   ( Follow )      Follows you: Follow, never "Follow back"
///       Follows you
///   (◉) Tessa Lima                    followed: no button
///       👥 Friends
///   (◉) Rita Moreno   ( Follow )      anyone else, or not known yet
///       @rita.moreno
///   caption…
/// ```
///
/// - **The name over one context line** (`AuthorContextLine`, the mapping
///   the lists' band shares, #3036), the two centred on the face. The name
///   wears no friends mark here: the line under it says it.
/// - **Follow is UIKit's glass button** (`AuthorFollowGlassButton`, the
///   owner 2026-12-19): the word "Follow" alone — for a follower too, since
///   the line says "Follows you" — Requested as its glyph, no confirmation
///   (a follow hides it at once), a hermetic touch, UIKit's motion.
/// - **Changes cross-fade** (#2419's rule): a relation landing late fades
///   "@handle" into "Follows you" or "Friends"; following back turns
///   "Follows you" into "Friends" as the button goes (`atFold`).
/// - **One element for VoiceOver**: "Noah Brandt, follows you".
/// - **Its sizes are in one place** (`Metrics`), for the owner to tune.
/// - **One answer for all** (`AuthorContextDrawing`): the screen binds the
///   line to the page's author (`AuthorMarkBinding`), and the line and the
///   button never disagree.
/// - A tap on the face or the name opens the profile (#2145), the host's.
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
        /// Follow: 34 pt tall, its word the row action's size (the app's
        /// subheadline), semibold.
        static let followHeight: CGFloat = 34
        /// Face → name, and name → Follow.
        static let faceGap: CGFloat = Spacing.sm
        static let followGap: CGFloat = Spacing.md
    }

    let avatarView = AvatarView(diameter: Metrics.faceSide, size: .avatar)
    /// The name, plain: no mark after it on this line (#3035).
    let nameLabel = FriendsNameLabel()
    /// Who the author is to the viewer (#3035).
    let contextLine = AuthorContextLineView()
    /// Follow, in a slot of its word's width: the line never moves for it
    /// (`AuthorFollowGlassSlot`).
    let followSlot = AuthorFollowGlassSlot(wording: .follow)
    var followButton: AuthorFollowGlassButton { followSlot.button }
    /// A tap on the face or the name.
    var onAuthorTapped: (() -> Void)?

    /// The two lines, one element for VoiceOver and one target for a tap.
    private let identity = UIStackView()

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
        for view in [nameLabel, contextLine] as [UIView] {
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
        let stack = UIStackView(arrangedSubviews: [avatarView, identity, followSlot])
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
    }

    @objc private func authorTapped() {
        onAuthorTapped?()
    }

    /// "Noah Brandt, follows you": the name and the line, one element.
    private func applyAccessibility() {
        identity.accessibilityLabel = contextLine.spokenIdentity(name: nameLabel.name, spokenAge: nil)
    }

    // MARK: - AuthorFollowDrawing, AuthorContextDrawing

    /// No mark after the name on this line (#3035): the context line says
    /// "Friends".
    func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {}

    func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        followButton.show(offer, animated: animated)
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
