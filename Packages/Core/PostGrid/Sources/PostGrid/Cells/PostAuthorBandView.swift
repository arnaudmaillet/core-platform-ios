import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import UIKit

/// The band a list row wears above its caption, in one of two shapes:
///
/// ```
///   identity                                   bare
///   ┌───────────────────────────────────┐      ┌───────────────────────────┐
///   │ (◯) Name                      ••• │      │                       ••• │
///   │     Follows you · 2h              │      └───────────────────────────┘
///   └───────────────────────────────────┘
/// ```
///
/// **Identity** is the disc, the display name over who the author is to the
/// viewer — "👥 Friends", "Follows you" or "@handle", #3035's mapping
/// (`AuthorContextLine`, #3036) — and the date after it: one line that says
/// who and when, so the row below the caption is free for what the viewer
/// can DO. **Bare** is what a card
/// wears where the identity would only repeat the screen: a profile's own
/// posts, already under that person's name. The overflow is what remains, on
/// a line the height of a pill — and when there is no overflow either (the
/// viewer's own posts), no line at all: the band collapses and the caption
/// starts at the card's top. The date then lives on the card's closing line.
///
/// The trailing end is the "..." and, just left of it, the author's Follow
/// (#2419) while the viewer doesn't follow them: `(◯) Name … (Follow) •••`.
/// It says "Follow" for a follower too (#3036): the line says "Follows you".
/// The name wears no friends mark: the line under it says "Friends".
/// Following is this button's. Repost
/// and save used to sit beside the "..." in a capsule, which gave every card
/// two clusters of controls — one at the top competing with the name, one at
/// the bottom with the counts. They are in the row's closing line now, with
/// the counts, where every control on a card lives.
///
/// ## Why it is a view and not a method on the cell
///
/// It is drawn TWICE, in two packages, and the two must be pixel-identical.
///
/// The row draws it. And a reveal draws it again — inside the destination, as a
/// transition prop, so that the window a viewer is holding shows the same
/// header the card does instead of a blank strip that the card's own header
/// then fades into. The whole point of that prop is that the swap at the
/// landing is the IDENTITY; two hand-written copies of one band would agree on
/// the day they were written and diverge from the first correction onward —
/// and they would diverge silently, because the only moment both are on screen
/// is the moment the transition is trying to make invisible.
///
/// So there is one band, configured from one model.
public final class PostAuthorBandView: UIView, TimeTicking {
    /// The band's disc: two lines tall, because that is what it sits beside —
    /// the display name over the handle.
    public static let avatarDiameter: CGFloat = 40
    /// The gap between the band and the caption under it: a step more than
    /// the card's padding, so the words breathe between the header above and
    /// the picture or the line below. 12 read as cramped once the band grew
    /// a bold name at the caption's own size.
    public static let captionGap: CGFloat = 16
    /// The height of a BARE band — the "..." control's own, which is the one
    /// height every pill on the card is.
    public static var bareHeight: CGFloat { PostMetaPillView.height }
    /// The width of the "..." control.
    public static var actionControlWidth: CGFloat { PostActionPillView.controlWidth }
    /// The air between the "..." glyph's INK and its control's trailing edge:
    /// the glyph is centred in a fixed width (`actionControlWidth`), so it is
    /// half of what the glyph's ink leaves of that width — read off the
    /// symbol's alignment rect, which is how the button lays the glyph.
    /// What a list's row hangs its band out by, so the "..." ink ends on
    /// the caption's column (#2289, `PostGridListRowCell.bandTrailingInset`).
    public static var menuInkTrailing: CGFloat {
        let configuration = PostActionPillView.glyphConfiguration(systemName: menuSymbol)
        guard let image = configuration.image else { return 0 }
        let drawn = configuration.preferredSymbolConfigurationForImage
            .flatMap { image.applyingSymbolConfiguration($0) } ?? image
        let insets = drawn.alignmentRectInsets
        let ink = drawn.size.width - insets.left - insets.right
        return max((PostActionPillView.controlWidth - ink) / 2, 0)
    }
    /// The "..." control's symbol.
    static let menuSymbol = AppSymbol.moreDots.rawValue
    /// How far below a card's top edge its caption begins, when the card wears
    /// a band of the given shape. The card's own top inset cancels — the band
    /// starts at `captionTopInset` and so does the caption inside a reveal's
    /// window — so what is left between them is the band and the gap.
    public static func captionOffset(showsIdentity: Bool) -> CGFloat {
        (showsIdentity ? avatarDiameter : bareHeight) + captionGap
    }
    /// The band's own height for a shape.
    public static func height(showsIdentity: Bool) -> CGFloat {
        showsIdentity ? avatarDiameter : bareHeight
    }

    /// Everything the band draws, so a row and a transition prop are configured
    /// from one value rather than from two readings of a post. It lives in
    /// PostGridSeam, where the text reveal's origin carries it (#2380).
    public typealias Model = PostAuthorBandModel

    /// Fired when the viewer taps the identity — the disc, the name or the
    /// handle. `nil` on the reveal's prop, which is scenery and takes no
    /// touches.
    ///
    /// A person beside content (#2145, #2594): the tap pushes the author's
    /// profile, through `PersonOpening`.
    public var onAuthorTapped: (() -> Void)? {
        didSet { opening.open = onAuthorTapped }
    }

    /// Told on a tap on Follow or Follow back (#2419): the host follows,
    /// through the shared follow. The cell cannot see the follow.
    public var onFollowTapped: (() -> Void)? {
        get { followButton.onFollow }
        set { followButton.onFollow = newValue }
    }

    /// Told when the viewer cancels a pending request from Requested's menu.
    public var onCancelFollowRequest: (() -> Void)? {
        get { followButton.onCancelRequest }
        set { followButton.onCancelRequest = newValue }
    }

    /// The tap on the identity — the shared contract (#2145).
    private lazy var opening: PersonOpening = {
        let opening = PersonOpening(on: identityControl)
        // No person on a bare band, nor on one not configured yet.
        opening.hasPerson = { [weak self] in self?.model?.showsIdentity == true }
        return opening
    }()

    /// The rows the "..." offers, asked for at the moment it is pressed.
    ///
    /// A PROVIDER rather than a stored menu, because what a row can offer
    /// depends on state the cell does not own and that can move under it — a
    /// follow that was just undone, a reporting seam that resolved late.
    ///
    /// ⚠️ It is asked TWICE, and the first time is the whole reason the control
    /// is ever hidden. Whether a provider EXISTS says nothing: a surface hands
    /// one to every row that has an author, and it is the ANSWER that turns out
    /// to be empty — the viewer's own post, which nobody may report and nobody
    /// may unfollow. Visibility that tracked the provider left a "..." that
    /// opened an empty sheet. So the rows are asked for once here, to decide
    /// whether the control is drawn at all, and again when it is pressed, for
    /// what it says.
    public var menuActions: (() -> [PostCardMenuAction])? {
        didSet {
            menuButton.isHidden = menuActions?().isEmpty ?? true
            syncShape()
        }
    }

    /// Asks the provider again whether the "..." has rows — for a host whose
    /// answer changed after the band was configured (a profile learning it
    /// is the viewer's own, which turns Edit and Delete on).
    public func refreshMenuVisibility() {
        let shows = !(menuActions?().isEmpty ?? true)
        guard menuButton.isHidden == shows else { return }
        menuButton.isHidden = !shows
        syncShape()
    }

    /// Who the menu's author submenu is named after: the band's own author,
    /// with the face it draws.
    var menuAuthor: PostCardMenuAuthor? {
        guard let model, model.showsIdentity, !model.handle.isEmpty else { return nil }
        return PostCardMenuAuthor(handle: model.handle, face: face.shownPicture)
    }

    #if DEBUG
    /// Whether the "..." is drawn.
    var debugShowsMenu: Bool { !menuButton.isHidden }
    #endif

    /// What the band is currently drawing.
    public private(set) var model: Model?

    /// Fired when the band changes between drawing something and drawing
    /// nothing, so the row can close the gap it keeps under it.
    public var onShapeChange: (() -> Void)?

    /// A BARE band with no "..." to offer draws nothing at all, and is then
    /// no band: zero tall, so the caption starts at the card's top. A
    /// profile's own posts, on the viewer's own profile, are the case.
    public private(set) var isCollapsed = false

    /// How far below a card's top edge its caption begins under THIS band —
    /// the band's height plus its gap, or nothing when the band is nothing.
    public var captionOffset: CGFloat {
        guard let model, !isCollapsed else { return 0 }
        return Self.captionOffset(showsIdentity: model.showsIdentity)
    }

    private func syncShape() {
        let isBare = model.map { !$0.showsIdentity } ?? false
        let collapsed = isBare && menuButton.isHidden && standingLabel.isHidden
        guard collapsed != isCollapsed else { return }
        isCollapsed = collapsed
        bareHeightConstraint.constant = collapsed ? 0 : Self.bareHeight
        onShapeChange?()
    }

    /// The app's avatar (#943, #1750): the picture with its skeleton, the
    /// initials without one; an animated avatar plays by the rounds and
    /// rests on its still (#1358, #1424). Whole: the friends mark is the
    /// name's (#2603). The whole face is the identity control's.
    private let face = AvatarView(diameter: PostAuthorBandView.avatarDiameter, size: .avatar)
    /// The name, plain: the line under it says the relation (#3036).
    private let nameLabel = FriendsNameLabel()
    /// Who the author is to the viewer, then the age (#3036).
    private let contextLineView = AuthorContextLineView()
    private let menuButton = PostActionPillView.makeGlyphControl(systemName: menuSymbol, label: "More actions")
    /// The author's Follow, just left of the "..." (#2419): "Follow" for a
    /// follower, since the line says "Follows you" (#3036).
    private let followButton = AuthorFollowButton(wording: .follow)
    /// What moderation imposes on the viewer's own post (#3112), left of the
    /// "...", where Follow stands on anyone else's: never the two at once.
    private let standingLabel = PostStandingLabel(ground: .page)
    /// The trailing controls: Follow, then the "...". A stack, so a control
    /// that comes or goes closes its gap, and the name takes the room back.
    private let trailingControls = UIStackView()
    private let identityControl = UIControl()
    /// The identity's vertical claim on the band — released for a bare band,
    /// whose height is the control's rather than the disc's.
    private var identityHeightConstraints: [NSLayoutConstraint] = []
    private var bareHeightConstraint: NSLayoutConstraint!

    /// What a popover-shaped presentation should point at — the control the
    /// viewer actually pressed.
    public var menuAnchor: UIView { menuButton }

    public init() {
        super.init(frame: .zero)

        // The name at the CAPTION's size, semibold; the handle and the date a
        // step below it, secondary. Three registers on a card — who, in bold;
        // when and where, quiet; what they said, in the caption's plain body
        // — and the name is the one that used to be smaller than the words
        // under it, which flattened the card into one grey block of type.
        nameLabel.font = UIFont.scaledFont(forTextStyle: .body, weight: .semibold)
        nameLabel.adjustsFontForContentSizeCategory = true
        nameLabel.textColor = .label
        nameLabel.lineBreakMode = .byTruncatingTail

        contextLineView.font = .appFont(forTextStyle: .footnote)
        contextLineView.textColor = .secondaryLabel
        // One element for VoiceOver: "Noah Brandt, follows you, 3 days ago".
        nameLabel.isAccessibilityElement = false
        identityControl.isAccessibilityElement = true

        let identity = UIStackView(arrangedSubviews: [nameLabel, contextLineView])
        identity.axis = .vertical
        identity.alignment = .leading
        identity.spacing = 1
        // A CONTROL around the disc and the two labels, not a tap gesture on
        // them.
        //
        // The band lives inside a collection view cell whose whole face opens
        // the post. A `UITapGestureRecognizer` on a subview does not reliably
        // stop that — the collection view's selection is driven by its own
        // touch handling, and both would fire, opening the post *and* pushing
        // the profile. A `UIControl` consumes the touch, which is the same
        // reason an ordinary button inside a cell has never selected its row.
        //
        // Its tap and hold are the shared contract's (`opening`, #2145): a
        // tap the card, a hold the profile. Recognizers on the control, so
        // the control stays the hit view.
        // The contents are made INERT so the control itself is the hit view.
        //
        // Forwarding up the responder chain from a hit subview is not enough
        // here: the band sits inside a collection view, and a scroll view
        // decides whether to delay and whether to cancel a touch by asking what
        // the hit view IS — a control gets the touch immediately, anything else
        // is held and can be cancelled out from under it. This is the same
        // reason `UIButton` disables interaction on its own image and title.
        face.isUserInteractionEnabled = false
        identity.isUserInteractionEnabled = false
        nameLabel.isUserInteractionEnabled = false
        contextLineView.isUserInteractionEnabled = false

        // The menu IS the button's action — no touch-up handler, so there is no
        // frame in which the control is pressed and nothing has appeared.
        menuButton.showsMenuAsPrimaryAction = true
        // UNCACHED and deferred: the rows are asked for when the menu opens,
        // not when the cell is configured. A cached menu would offer to
        // unfollow someone the viewer unfollowed a moment ago from the same
        // row — the same reason the profile's "..." defers its own moderation
        // group.
        menuButton.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                guard let self, let actions = menuActions?() else { return completion([]) }
                // ONE menu with the long press's (#1498): the author rows
                // under "@handle", the band's own face as its image.
                completion(PostCardMenu.sections(for: actions, author: menuAuthor))
            }
        ])
        // ⚠️ THE "..." OUTRANKS THE IDENTITY HORIZONTALLY.
        //
        // A name and a handle are the compressible half of this band: they
        // already truncate by tail, and a long one must give way rather than
        // push the control off the card. Required resistance on the control
        // plus low resistance on the labels is what decides that — without
        // both, the labels' default 750 wins some layouts and the button is
        // clipped.
        nameLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        contextLineView.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        identityControl.addSubview(face)
        identityControl.addSubview(identity)
        addSubview(identityControl)
        // The controls keep their size: the name truncates first (#2419).
        menuButton.setContentCompressionResistancePriority(.required, for: .horizontal)
        trailingControls.addArrangedSubview(standingLabel)
        trailingControls.addArrangedSubview(followButton)
        trailingControls.addArrangedSubview(menuButton)
        trailingControls.axis = .horizontal
        trailingControls.alignment = .top
        trailingControls.spacing = Spacing.xs
        addSubview(trailingControls)
        face.translatesAutoresizingMaskIntoConstraints = false
        identity.translatesAutoresizingMaskIntoConstraints = false
        identityControl.translatesAutoresizingMaskIntoConstraints = false
        trailingControls.translatesAutoresizingMaskIntoConstraints = false
        identityHeightConstraints = [
            identityControl.topAnchor.constraint(equalTo: topAnchor),
            identityControl.bottomAnchor.constraint(equalTo: bottomAnchor)
        ]
        bareHeightConstraint = heightAnchor.constraint(equalToConstant: Self.bareHeight)
        NSLayoutConstraint.activate([
            identityControl.leadingAnchor.constraint(equalTo: leadingAnchor),
            // The control ends where the IDENTITY ends, not where the band
            // does: the tappable region is the person, and the empty run
            // between a short name and the "..." belongs to the card.
            identityControl.trailingAnchor.constraint(
                lessThanOrEqualTo: trailingControls.leadingAnchor, constant: -Spacing.sm
            ),

            face.leadingAnchor.constraint(equalTo: identityControl.leadingAnchor),
            face.topAnchor.constraint(equalTo: identityControl.topAnchor),
            face.bottomAnchor.constraint(equalTo: identityControl.bottomAnchor),

            identity.leadingAnchor.constraint(equalTo: face.trailingAnchor, constant: Spacing.sm),
            identity.centerYAnchor.constraint(equalTo: face.centerYAnchor),
            identity.trailingAnchor.constraint(equalTo: identityControl.trailingAnchor),

            trailingControls.trailingAnchor.constraint(equalTo: trailingAnchor),
            // ⚠️ TOP-ALIGNED, and it is the CARD's corner that decides that.
            //
            // Centred on the disc, the control sat below the card's top-right
            // arc. Hung from the band's top edge it lands inset from that
            // corner by exactly what the band is inset by. As tall as a pill,
            // which on a bare band is the band itself.
            trailingControls.topAnchor.constraint(equalTo: topAnchor),
            menuButton.heightAnchor.constraint(equalToConstant: PostMetaPillView.height),
            standingLabel.heightAnchor.constraint(equalToConstant: PostStandingLabel.height),
            // Follow at the band's pill height, the "..."'s (#2419).
            followButton.heightAnchor.constraint(equalToConstant: PostMetaPillView.height)
        ])
        NSLayoutConstraint.activate(identityHeightConstraints)
        menuButton.isHidden = true
        _ = opening
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The line under the name (#3036)

    /// What the line under the name says: the author's relation, as the
    /// host's binding draws it. The handle for a bare band, the viewer's own
    /// post, a relation not known yet, or a host with no follow.
    public var contextLine: AuthorContextLine { contextLineView.line }

    /// Says `line` under the name: cross-faded when `animated` and on screen
    /// (#2419's rule), at once otherwise — and, when Follow back was just
    /// tapped, as "✓ Following" folds ("Follows you" becomes "Friends" in
    /// that beat). A bare band says nothing.
    public func setContextLine(_ line: AuthorContextLine, animated: Bool) {
        let shown = model?.showsIdentity == true ? line : .handle
        model = model?.withContextLine(shown)
        followButton.atFold { [weak self] in
            guard let self else { return }
            contextLineView.setLine(shown, animated: animated)
            applyAccessibility()
        }
    }

    // MARK: - The author's own (#3112)

    /// Says what moderation imposes on the viewer's own post, or nothing: what
    /// the host's binding read of the app's store.
    public func setStanding(_ standing: PostStanding?, of post: PostID?) {
        model = model?.withStanding(standing)
        guard standing != standingLabel.standing || standingLabel.isHidden != (standing == nil) else { return }
        standingLabel.show(standing, of: post)
        syncShape()
        setNeedsLayout()
    }

    // MARK: - Follow (#2419)

    /// What the band offers beside its "...": the host's binding's answer.
    public var followOffer: AuthorFollowOffer { followButton.offer }

    /// Offers `offer` beside the "...": animated when the change is seen on
    /// screen (the button coming in, "✓ Following" then the fold), at once
    /// otherwise. A bare band offers nothing.
    public func setFollowOffer(_ offer: AuthorFollowOffer, animated: Bool) {
        let shown = model?.showsIdentity == true ? offer : .none
        model = model?.withFollowOffer(shown)
        followButton.show(shown, animated: animated)
        // The band lays out the name against the controls: theirs changed.
        setNeedsLayout()
    }

    #if DEBUG
    /// The author's Follow. Tests.
    var debugFollowButton: AuthorFollowButton { followButton }
    /// The name's and the "..."'s frames in the band. Tests.
    var debugNameFrame: CGRect { nameLabel.convert(nameLabel.bounds, to: self) }
    var debugMenuFrame: CGRect { menuButton.convert(menuButton.bounds, to: self) }
    /// Whether the name is cut by its ellipsis. Tests.
    var debugNameIsTruncated: Bool {
        nameLabel.intrinsicContentSize.width > nameLabel.bounds.width + 0.5
    }
    /// The name's label. Tests.
    var debugNameLabel: FriendsNameLabel { nameLabel }
    /// The line under the name. Tests.
    var debugContextLine: AuthorContextLineView { contextLineView }
    /// What VoiceOver reads for the identity. Tests.
    var debugSpokenIdentity: String? { identityControl.accessibilityLabel }
    /// Whether anything is drawn on the face — a badge, a mask: never
    /// (#2603). Tests.
    var debugFaceIsMarked: Bool { face.layer.mask != nil }
    /// The identity's tap. Tests.
    var debugOpening: PersonOpening { opening }
    #endif

    public func configure(with model: Model, imagePipeline: ImagePipeline?) {
        self.model = model
        // A stand-in copies the row's reading; a row's own binding comes after.
        standingLabel.show(model.standing, of: nil)
        // The age stays alive while it counts from the post (#3028).
        if model.publishedAt == nil { MinuteClock.shared.unfollow(self) } else { MinuteClock.shared.follow(self) }

        let showsIdentity = model.showsIdentity
        identityControl.isHidden = !showsIdentity
        if showsIdentity {
            bareHeightConstraint.isActive = false
            NSLayoutConstraint.activate(identityHeightConstraints)
        } else {
            NSLayoutConstraint.deactivate(identityHeightConstraints)
            bareHeightConstraint.isActive = true
        }
        syncShape()

        nameLabel.text = model.name
        contextLineView.configure(line: showsIdentity ? model.contextLine : .handle, handle: model.handle, age: model.age)
        applyAccessibility()
        face.setMonogram(model.monogram)
        // Decoded at the avatar's bucket, not at 1200 px (#894); a post card's
        // author is large enough to play an animated avatar when the rounds
        // pick it (#1358, #1424). The same face again (a re-dated stand-in
        // with no pipeline) keeps the picture it has.
        face.setPicture(showsIdentity ? model.avatarURL : nil, pipeline: imagePipeline)
        // The Follow the model carries (#2419), as the line: a prop copying
        // the row's reading draws the row's.
        followButton.personName = model.name
        followButton.show(showsIdentity ? model.followOffer : .none, animated: false)
    }

    /// Swaps the age on the band's second line, and nothing else.
    ///
    /// ⚠️ **NOT A RECONFIGURE.** A stand-in re-dated to the row's reading (see
    /// `PostGridListRowCell.overrideAgeText`) went through `configure` with no
    /// pipeline — which clears the picture and has nothing to load it back
    /// with. The card a text post's dismissal flies home on wore the author's
    /// INITIALS for the whole flight and the landing hold, and swapped to the
    /// photograph when the real row took over: the avatar "reloading" on every
    /// return, for a picture that was in the cache all along.
    public func setAge(_ age: String) {
        guard let model else { return }
        self.model = model.withAge(age)
        MinuteClock.shared.unfollow(self)
        renderAge()
    }

    /// The minute clock's tick (#3028): the age read again, the line redrawn
    /// only when its words changed.
    public func timeDidTick(now: Date) {
        guard let model else { return }
        let aged = model.aged(at: now)
        guard aged != model else { return }
        self.model = aged
        renderAge()
    }

    /// The age after the line, and nothing else.
    private func renderAge() {
        guard let model else { return }
        contextLineView.setAge(model.age)
        applyAccessibility()
    }

    /// "Noah Brandt, follows you, 3 days ago": the identity as one element,
    /// the age heard whole, not "3d" (#3028).
    private func applyAccessibility() {
        guard let model, model.showsIdentity else {
            identityControl.accessibilityLabel = nil
            return
        }
        let spokenAge = model.publishedAt.map { TimeText.spoken($0, as: .age) }
        identityControl.accessibilityLabel = contextLineView.spokenIdentity(name: model.name ?? "", spokenAge: spokenAge)
    }

    /// Whether the band is drawing the author's picture (rather than their
    /// initials) — for tests.
    var isShowingPicture: Bool { face.shownPicture != nil }

    /// Draws the "..." without wiring it.
    ///
    /// For the reveal's PROPS — the destination's borrowed band and the
    /// dismissal's stand-in card. They are scenery: interaction is off, so
    /// nothing can be pressed, but they must show what the card shows or the
    /// control pops in at the landing, which is the one frame the whole
    /// transition exists to make invisible.
    public func showMenuControlAsScenery() {
        menuButton.isHidden = false
        syncShape()
    }

    /// Drops any in-flight picture load. Called from the row's reuse.
    public func cancelPendingWork() {
        face.reset()
    }
}
