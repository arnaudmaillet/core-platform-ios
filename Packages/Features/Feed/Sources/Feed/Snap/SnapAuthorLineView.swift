import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import PostSurfaces
import ThreadKit
import UIKit

/// LAYOUT 1'S AUTHOR LINE (#2651, revised by the owner 2026-12-01,
/// 2026-12-19, #3035, and 2026-12-24, #3151, #3157): the author under the
/// caption, at one place on every post — the face, with Follow's "+" on it,
/// the name over who they are to the viewer and the post's age, the actions
/// and the sound's cover.
///
/// ```
///   caption…
///   (◉)   Noah Brandt         ♥    ☆    ↗   [♪]
///     ⊕   Follows you · 5h   309  40   716       "+": follow, or follow back
///   (◉)   Tessa Lima          ♥    ☆    ↗   [♪]
///         👥 Friends · 3d     12   3    8        followed: no badge, the name
///   ━━━ page strip ━━━                           at the same place
/// ```
///
/// - **The name over one context line** (`AuthorContextLine`, the mapping
///   the lists' band shares, #3036), the two centred on the face. The name
///   wears no friends mark here: the line under it says it.
/// - **Follow is on the face** (`SnapAuthorFollowBadge`): no word and no
///   glyph on the line, for a follower too, since the line says "Follows
///   you". The badge goes the moment a follow or a request lands, the face
///   closing with it (`BadgedFaceView`), and nothing on the line moves: the
///   name starts `faceGap` past the face with the badge or without it.
/// - **The age** (#3157, `TimeText`'s `.age`) ends that line, as in the
///   lists' band, and stays alive (`MinuteClock`).
/// - **Whole words** (#3157): what does not fit before the age is not drawn
///   ("5h"), never cut; the name shrinks by 15 % at most and only to fit
///   whole, else it keeps its size and ends with "…" (`fitWords`).
/// - **Changes cross-fade** (#2419's rule): a relation landing late fades
///   "@handle" into "Follows you" or "Friends"; following back turns
///   "Follows you" into "Friends" as the badge goes.
/// - **One element for VoiceOver**: "Noah Brandt, follows you, 5 hours ago",
///   drawn or not; then the badge, "Follow Noah Brandt".
/// - **Its sizes are in one place** (`Metrics`), for the owner to tune.
/// - **One answer for all** (`AuthorContextDrawing`): the screen binds the
///   line to the page's author (`AuthorMarkBinding`), and the line and the
///   badge never disagree.
/// - A tap on the face or the name opens the profile (#2145), the host's.
/// - **The actions at its end** (#3044, the default since #3060):
///   ♥ ☆ ↗ (the owner, 2026-12-21; 💬 is the toolbar's, #3090)
///   share the screen's right half with the sound's cover, which stands on
///   its right margin (#3157, `setActions`), centred on the face. They keep
///   their width; the name truncates before them.
final class SnapAuthorLineView: UIView, AuthorFollowDrawing, AuthorContextDrawing, TimeTicking {
    /// THE LINE'S SIZES, in one place (the owner, 2026-12-01: "a little
    /// bigger" than #2651's first line, 32 / 14 / 30 / 12 pt). The face sets
    /// the line's height; the two lines stand on its centre.
    enum Metrics {
        /// The face's side: the line's height at the default text size, and
        /// what is SEEN of an action beside it, from its icon's top to its
        /// digits' foot, and the cover's (#3157; 40 in #3151, matched to the
        /// actions' box).
        static let faceSide: CGFloat = 36
        /// Follow's badge on the face (#3151): half the face's side, the gap
        /// the face's cut leaves round it, and that cut's rounded tips.
        static let badge = BadgedFaceView.Geometry(diameter: faceSide, badgeSide: 18, gap: 2, tipRadius: 2.5)
        /// How far the badge goes past the face: on every post, drawn or not.
        static let badgeOverhang: CGFloat = 4
        /// The outer limits of what takes a touch for Follow, round the
        /// badge (the owner, 2026-12-24, over the whole face: a follow by
        /// mistake is worse than a missed one).
        static let followTouchSize = CGSize(width: 40, height: 39)
        /// How far that area goes under the face: past the badge, and well
        /// over the strip.
        static let followTouchDrop: CGFloat = Spacing.sm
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
        /// Face → name: the badge reaches 4 pt past the face, so the texts
        /// stand 8 pt from it (the owner, 2026-12-24) — and at the same
        /// place on a post with no badge.
        static let faceGap: CGFloat = Spacing.md
        /// The name → the actions (#3157): the first slot's own room before
        /// its icon is the rest of the gap.
        static let actionsGap: CGFloat = Spacing.xs
        /// What the sound's cover takes at the screen's right edge (#3157).
        static let coverRoom: CGFloat = Spacing.lg + SoundRecordGlass.Bare.side
        /// The smallest the name is drawn to stand whole (#3157).
        static let nameMinimumScale: CGFloat = 0.85
    }

    let avatarView = AvatarView(diameter: Metrics.faceSide, size: .avatar)
    /// The name, plain: no mark after it on this line (#3035).
    let nameLabel = FriendsNameLabel()
    /// Who the author is to the viewer (#3035).
    let contextLine = AuthorContextLineView()
    /// Follow, on the face (#3151).
    let followBadge = SnapAuthorFollowBadge(side: Metrics.badge.badgeSide)
    /// The face, cut round the badge while there is someone to follow.
    private(set) lazy var face = BadgedFaceView(face: avatarView, badge: followBadge, geometry: Metrics.badge)
    /// A tap on the face or the name.
    var onAuthorTapped: (() -> Void)?

    /// The two lines, one element for VoiceOver and one target for a tap.
    private let identity = UIStackView()
    /// The face and the two lines.
    private let stack = UIStackView()
    /// The post's actions at the trailing end (#3044), nil off the flag.
    private(set) var actions: SnapAuthorLineActions?
    /// Half an action's slot, from the group's end into the cover (#3157).
    private let halfSlot = UILayoutGuide()
    /// The post's date, the age's.
    private var publishedAt: Date?
    /// What the actions' presence switches: the stack's end before them, the
    /// group's own place.
    private var actionConstraints: [NSLayoutConstraint] = []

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
        // Both lines give way before the actions, which are never cut.
        identity.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contextLine.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        for view in [face, identity] { stack.addArrangedSubview(view) }
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = Metrics.faceGap
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        addLayoutGuide(halfSlot)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        avatarView.isUserInteractionEnabled = true
        identity.isUserInteractionEnabled = true
        avatarView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        identity.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(authorTapped)))
        identity.isAccessibilityElement = true
        identity.accessibilityTraits = .button
        identity.accessibilityHint = "Opens the profile."
        applyAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The actions at the line's end (#3044)

    /// Stands `group` — the page's actions — at the line's trailing end, over
    /// the screen's right half with the cover (#3157), or takes them away
    /// (nil). **One gap between the four, as seen** (the owner, 2026-12-24):
    /// a slot leaves half a gap on each side of its icon, so the group ends
    /// half a gap before the cover. That half is a sixth of the group's width
    /// less half an icon. On a screen too narrow for its three slots the
    /// group keeps their least width and starts a little before the middle.
    /// The group stays the page footer's: its taps, counts and states are
    /// bound there (`SnapPageFooter`).
    func setActions(_ group: SnapAuthorLineActions?) {
        guard group !== actions else { return }
        NSLayoutConstraint.deactivate(actionConstraints)
        actionConstraints = []
        if let old = actions, old.superview === self { old.removeFromSuperview() }
        actions = group
        defer { applyAccessibility() }
        guard let group else { return }
        group.translatesAutoresizingMaskIntoConstraints = false
        group.setContentCompressionResistancePriority(.required, for: .horizontal)
        group.setContentHuggingPriority(.required, for: .horizontal)
        addSubview(group)
        // The screen's: the page the line stands on (the line itself is inset
        // at both ends).
        let page: UIView = superview ?? self
        let fromTheMiddle = group.leadingAnchor.constraint(equalTo: page.centerXAnchor)
        fromTheMiddle.priority = .required - 1
        actionConstraints = [
            halfSlot.leadingAnchor.constraint(equalTo: group.trailingAnchor),
            halfSlot.widthAnchor.constraint(
                equalTo: group.widthAnchor, multiplier: 0.5 / CGFloat(SnapAuthorLineActions.Action.allCases.count)
            ),
            halfSlot.trailingAnchor.constraint(
                equalTo: page.trailingAnchor, constant: SnapAuthorLineActions.iconInkWidth / 2 - Metrics.coverRoom
            ),
            fromTheMiddle,
            group.widthAnchor.constraint(greaterThanOrEqualToConstant: SnapAuthorLineActions.leastWidth),
            // Centred on the face; the 44 pt targets reach past the line.
            group.centerYAnchor.constraint(equalTo: face.centerYAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: group.leadingAnchor, constant: -Metrics.actionsGap),
        ]
        NSLayoutConstraint.activate(actionConstraints)
    }

    /// The line as far as it shows while the reaction rail is up (#3216), all
    /// but the ♥ and its total.
    func dimBesideTheHeart(_ opacity: CGFloat) {
        stack.alpha = opacity
        actions?.dimBesideTheHeart(opacity)
    }

    // MARK: - What is seen of it, and the words' room (#3157)

    /// What the line's box keeps over its highest ink and under its lowest,
    /// what its gaps to the caption and to the strip are measured from. At the
    /// default text size the face's top and the badge's foot, which goes past
    /// the box; larger texts are taller than the face, and their capitals or
    /// their last baseline may take over. The badge counts on every post.
    var inkInsets: (top: CGFloat, bottom: CGFloat) {
        guard let nameFont = nameLabel.font, let contextFont = contextLine.font else { return (0, 0) }
        // As the labels are tall: on the screen's pixels.
        let scale = max(traitCollection.displayScale, 1)
        let words = [nameFont, contextFont].map { ceil($0.lineHeight * scale) / scale }.reduce(Metrics.lineGap, +)
        let besideTheFace = max(0, (words - Metrics.faceSide) / 2), besideTheWords = max(0, (Metrics.faceSide - words) / 2)
        return (
            top: min(besideTheFace, besideTheWords + nameFont.ascender - nameFont.capHeight),
            bottom: min(besideTheFace - Metrics.badgeOverhang, besideTheWords - contextFont.descender)
        )
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        fitWords()
    }

    /// The name and the words under it, in the room before the actions: from
    /// the actions' place, never from the texts', so it settles in one pass.
    private func fitWords() {
        let end = actions.map { $0.frame.minX - Metrics.actionsGap } ?? bounds.maxX
        let room = end - Metrics.faceSide - Metrics.faceGap
        guard room > 0 else { return }
        contextLine.wholeWordsWidth = room
        guard let font = nameLabel.font, let name = nameLabel.text else { return }
        func width(at scale: CGFloat) -> CGFloat {
            ceil((name as NSString).size(withAttributes: [.font: font.withSize(font.pointSize * scale)]).width)
        }
        // ⚠️ ONLY IF IT THEN STANDS WHOLE: left on, UIKit shrinks a name too
        // long for the smallest size and cuts it as well.
        let shrinks = width(at: 1) > room && width(at: Metrics.nameMinimumScale) <= room
        guard nameLabel.adjustsFontSizeToFitWidth != shrinks else { return }
        nameLabel.minimumScaleFactor = Metrics.nameMinimumScale
        nameLabel.adjustsFontSizeToFitWidth = shrinks
    }

    // MARK: - Touches

    /// THE LIMITS OF FOLLOW'S TOUCH (#3151), in the line's own box: round the
    /// badge, from the face's lower right to where the name begins, and
    /// `followTouchDrop` under the face, which leaves the strip its line.
    /// Hung on the face, so it has one size at every text size.
    var followTouchFrame: CGRect {
        let face = self.face.convert(self.face.bounds, to: self)
        let size = Metrics.followTouchSize
        return CGRect(
            x: face.maxX + Metrics.faceGap - size.width, y: face.maxY + Metrics.followTouchDrop - size.height,
            width: size.width, height: size.height
        )
    }

    /// Whether Follow, on the face and not on its way out, takes `point`.
    ///
    /// ⚠️ ON THE FACE THE NEARER TARGET WINS: the limits reach past the
    /// face's centre, and a tap in the middle of a face opens the profile.
    private func followTakes(_ point: CGPoint) -> Bool {
        guard face.showsBadge, followTouchFrame.contains(point) else { return false }
        let faceBox = face.convert(face.bounds, to: self)
        let badgeBox = followBadge.convert(followBadge.bounds, to: self)
        let toFace = hypot(point.x - faceBox.midX, point.y - faceBox.midY)
        guard toFace < faceBox.width / 2 else { return true }
        return hypot(point.x - badgeBox.midX, point.y - badgeBox.midY) <= toFace
    }

    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        if !isHidden, alpha > 0.01, isUserInteractionEnabled, followTakes(point) { return followBadge }
        let hit = super.hitTest(point, with: event)
        // The corner of the badge's square box, on the face's side of the line.
        guard hit?.isDescendant(of: followBadge) == true else { return hit }
        return avatarView.hitTest(convert(point, to: avatarView), with: event)
    }

    /// The actions' targets and Follow's reach past the line's height.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        if super.point(inside: point, with: event) || followTakes(point) { return true }
        guard let actions, !actions.isHidden else { return false }
        return actions.point(inside: convert(point, to: actions), with: event)
    }

    /// Draws `model`'s author: the face (the initials, the picture over
    /// them), the name and, until the relation is known, the handle under
    /// it, then the post's age. The line's relation and Follow come from the
    /// binding.
    func setAuthor(_ model: FeedItemDisplayModel, pipeline: ImagePipeline?) {
        nameLabel.text = model.authorName
        followBadge.personName = model.authorName
        publishedAt = model.publishedAt
        if publishedAt == nil { MinuteClock.shared.unfollow(self) } else { MinuteClock.shared.follow(self) }
        let age = model.age(now: MinuteClock.shared.now)
        contextLine.configure(line: .handle, handle: model.authorHandle ?? "", age: age?.short)
        spokenAge = age?.spoken
        applyAccessibility()
        // The next name's room is measured again.
        setNeedsLayout()
        avatarView.setMonogram(MonogramAvatarView.monogram(name: model.authorName, handle: model.authorHandle ?? ""))
        avatarView.setPicture(model.avatarURL, pipeline: pipeline)
    }

    /// The age as VoiceOver says it: "5 hours ago".
    private var spokenAge: String?

    /// The minute clock's tick (#3028): the age read again.
    func timeDidTick(now: Date) {
        guard let publishedAt else { return }
        contextLine.setAge(TimeText.string(publishedAt, as: .age, now: now))
        spokenAge = TimeText.spoken(publishedAt, as: .age, now: now)
        applyAccessibility()
    }

    @objc private func authorTapped() {
        onAuthorTapped?()
    }

    /// "Noah Brandt, follows you, 5 hours ago": the name and the line, one element —
    /// then Follow while it is on the face, and the actions shown (#3044):
    /// ♥ ☆ ↗.
    private func applyAccessibility() {
        identity.accessibilityLabel = contextLine.spokenIdentity(name: nameLabel.name, spokenAge: spokenAge)
        var elements: [Any] = [identity]
        if face.showsBadge { elements.append(followBadge) }
        // The group, not its elements: their frames are in ITS space, and here
        // they would be read in the line's, over the author (#3216).
        if let actions { elements.append(actions) }
        accessibilityElements = elements
    }

    // MARK: - AuthorFollowDrawing, AuthorContextDrawing

    /// No mark after the name on this line (#3035): the context line says
    /// "Friends".
    func drawAuthorMark(_ mark: PersonRelationMark, animated: Bool) {}

    /// The badge comes and goes on the face: by its spring when the change is
    /// seen, at once on a page filled afresh.
    func drawAuthorFollow(_ offer: AuthorFollowOffer, animated: Bool) {
        face.setBadgeShown(offer.showsButton(wording: .follow), animated: animated)
        applyAccessibility()
    }

    /// The line, in the badge's beat: nothing confirms a follow over media,
    /// so "Friends" and "Requested" land as the badge goes.
    func drawAuthorContext(_ line: AuthorContextLine, animated: Bool) {
        contextLine.setLine(line, animated: animated && window != nil)
        applyAccessibility()
    }

    var drawsAuthorMarkOnScreen: Bool { window != nil }
}
