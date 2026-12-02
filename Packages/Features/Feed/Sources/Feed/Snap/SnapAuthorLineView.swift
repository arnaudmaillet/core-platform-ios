import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import PostSurfaces
import UIKit

/// LAYOUT 1'S AUTHOR LINE (#2651, revised by the owner 2026-12-01): the
/// author directly above the caption, as the Shots variant drew it (#2410) —
/// the avatar and the name on the media with no pill, then Follow.
///
/// ```
///   (◉) Tessa Lima  ( Follow )        not followed — Follow back, Requested
///   (◉) Tessa Lima  (✓ Following)     the tap, ~1 s, then the fold
///   (◉) Tessa Lima 👥                 followed: the face and the name stay
///   caption…
/// ```
///
/// - **The name is the app's** (`FriendsNameLabel`): the friends mark after
///   it, never truncated, the name giving way (#2603).
/// - **Follow is the shared one** (`AuthorFollowButton`): #2419's words, the
///   confirmation and the fold, in the brand primary as the page's one Follow
///   (#2409), on one line.
/// - **Its sizes are in one place** (`Metrics`), for the owner to tune.
/// - **One answer for both** (`AuthorFollowDrawing`): the screen binds the
///   line to the page's author (`AuthorMarkBinding`), and the mark and the
///   button never disagree.
/// - A tap on the face or the name opens the profile (#2145), the host's.
final class SnapAuthorLineView: UIView, AuthorFollowDrawing {
    /// THE LINE'S SIZES, in one place (the owner, 2026-12-01: "a little
    /// bigger" than #2651's first line, 32 / 14 / 30 / 12 pt). The face sets
    /// the line's height; the name and Follow stand on its centre.
    enum Metrics {
        /// The face's side: the line's height.
        static let faceSide: CGFloat = 36
        /// The name: the app's body, 16 pt at the default size, semibold.
        static let nameTextStyle: UIFont.TextStyle = .body
        static let nameWeight: UIFont.Weight = .semibold
        /// Follow: 34 pt tall, its words the row action's (the app's
        /// subheadline, 14 pt) — the shared button's sizes have no 13 pt.
        static let followHeight: CGFloat = 34
        static let followSize: AppButton.Size = .row
        /// Face → name, and name → Follow.
        static let faceGap: CGFloat = Spacing.sm
        static let followGap: CGFloat = Spacing.md
    }

    let avatarView = AvatarView(diameter: Metrics.faceSide, size: .avatar)
    let nameLabel = FriendsNameLabel()
    let followButton = AuthorFollowButton(size: Metrics.followSize, aspect: .pill(.prominent))
    /// A tap on the face or the name.
    var onAuthorTapped: (() -> Void)?

    private let identity = UIView()

    init() {
        super.init(frame: .zero)
        accessibilityIdentifier = "feed.snap.author-line"
        // Over the media, in white: the disc wears the dark plate.
        avatarView.overrideUserInterfaceStyle = .dark
        nameLabel.font = UIFont.scaledFont(forTextStyle: Metrics.nameTextStyle, weight: Metrics.nameWeight)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.maximumContentSizeCategory = .accessibilityMedium
        nameLabel.textColor = .white
        nameLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // The caption's legibility on any picture: a soft shadow under the words.
        nameLabel.layer.shadowColor = UIColor.black.cgColor
        nameLabel.layer.shadowOpacity = 0.5
        nameLabel.layer.shadowRadius = 3
        nameLabel.layer.shadowOffset = CGSize(width: 0, height: 1)
        let stack = UIStackView(arrangedSubviews: [avatarView, nameLabel, followButton])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Metrics.faceGap
        stack.setCustomSpacing(Metrics.followGap, after: nameLabel)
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
        nameLabel.isUserInteractionEnabled = true
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        nameLabel.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        nameLabel.isAccessibilityElement = true
        nameLabel.accessibilityTraits = .button
        nameLabel.accessibilityHint = "Opens the profile."
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Draws `model`'s author: the face (the initials, the picture over them)
    /// and the name. The mark and Follow come from the binding.
    func setAuthor(_ model: FeedItemDisplayModel, pipeline: ImagePipeline?) {
        nameLabel.text = model.authorName
        followButton.personName = model.authorName
        avatarView.setMonogram(MonogramAvatarView.monogram(name: model.authorName, handle: model.authorHandle ?? ""))
        avatarView.setPicture(model.avatarURL, pipeline: pipeline)
    }

    @objc private func authorTapped() {
        onAuthorTapped?()
    }

    // MARK: - AuthorFollowDrawing

    func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {
        nameLabel.setMark(mark, animated: animated)
    }

    func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        followButton.show(offer, animated: animated)
    }

    var drawsAuthorMarkOnScreen: Bool { window != nil }
}
