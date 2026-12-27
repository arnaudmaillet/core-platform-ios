import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// The map's row folded onto a selection (#2813, the owner 2026-12-09):
///
/// ```
/// [◉ avatar] [Léa        ] [All · 14] [France · 8] [Portugal · 4] … [×]
///            [@lea       ]  ← the chips scroll; the name follows them left
/// ```
///
/// - **The avatar** (the row's own bubble, `MapRowCell`) opens the person's
///   profile; its long press keeps its menu (#2757).
/// - **The name over the @username**, capped at `nameShare` of the room
///   between the avatar and the cross, so the first chip always peeks.
/// - **The chips**: "All · 14", then one per place, most recent first
///   (`MapRowChips`); a tap flies the camera to those posts.
/// - **The cross** closes: everyone again, the row at its old scroll.
/// - **A place** takes the same shape: [tile] [name] [Open place] [×].
///
/// ⚠️ THE NAME IS NOT IN THE CHIPS' SCROLL VIEW (§3): it follows the chips'
/// offset leftward and goes behind the avatar, fading; pulled right at the
/// start, the chips rubber-band and the name stays glued to the avatar
/// (`nameShift(chipsOffset:)`: the offset clamped at zero).
///
/// ⚠️ THE GLASS RULES: the avatar and the chips move by their FRAMES, never
/// by a transform; the chips and the cross come and go through the glass's
/// own materialisation, never faded. Only what is not glass fades (the
/// name).
final class MapRowFoldView: UIView, UIScrollViewDelegate {
    enum Subject: Equatable {
        case person(MapFavorite, isFriend: Bool)
        case place(MapFavoritePlace)

        var title: String {
            switch self {
            case .person(let person, _): person.title
            case .place(let place): place.name
            }
        }

        var handle: String? {
            if case .person(let person, _) = self { return person.handle }
            return nil
        }
    }

    /// The avatar (or tile): open their profile (or the place's page).
    var onOpen: (() -> Void)?
    /// The cross.
    var onClose: (() -> Void)?
    /// A chip.
    var onChip: ((MapRowChip) -> Void)?
    /// The avatar's long-press menu, the row's (#2757).
    var menu: UIMenu? {
        get { avatar.menu }
        set { avatar.menu = newValue }
    }

    // MARK: - Tunables

    /// The name block's widest, as a share of the room between the avatar
    /// and the cross: the first chip always peeks at rest.
    static let nameShare: CGFloat = 0.45
    static let chipHeight: CGFloat = 36
    static let closeSide: CGFloat = 40
    /// The avatar's slide: a soft spring with a little bounce (the owner,
    /// 2026-12-09: "plus organique et souple, avec un effet de spring" —
    /// the issue's "no overshoot" reversed).
    static let slide: TimeInterval = 0.55
    static let slideBounce: CGFloat = 0.18
    /// The cross comes in as the slide settles.
    static let closeDelay: TimeInterval = 0.12
    /// The chips come in this far apart, from this far right, each on a
    /// slightly livelier spring.
    static let chipStagger: TimeInterval = 0.05
    static let chipTravel: CGFloat = 56
    static let chipSpring: TimeInterval = 0.6
    static let chipBounce: CGFloat = 0.22
    /// The closing runs a touch faster, a little bounce on the landing.
    static let closing: TimeInterval = 0.45
    static let closingBounce: CGFloat = 0.12
    /// The edges' fades over the scrolling area.
    static let edgeFade: CGFloat = 12
    /// The room above and below the chips their glass stretches into under
    /// the finger: the scrolling area clips sideways only (the owner's
    /// recording, 2026-12-09: a grabbed chip was cut at its top).
    static let stretchRoom: CGFloat = 24

    // MARK: - Views

    let avatar = MapRowCell()
    private let nameBlock = UIView()
    /// The name and the @username in the danmaku's outlined letters (the
    /// owner, 2026-12-10): white, readable over any map.
    private let nameLabel = OutlinedLabel()
    private let handleLabel = OutlinedLabel()
    private let chipsScroll = UIScrollView()
    private let fadeMask = CAGradientLayer()
    private var chipButtons: [UIButton] = []
    private let closeButton = UIButton(type: .custom)

    private(set) var subject: Subject?
    private(set) var chips: [MapRowChip] = []
    /// Whether the fold is open (or opening).
    private(set) var isOpen = false
    /// The last thing VoiceOver was told. Tests.
    private(set) var lastAnnouncement: String?

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = false
        nameLabel.font = .appFont(forTextStyle: .headline)
        nameLabel.lineBreakMode = .byTruncatingTail
        handleLabel.font = .appFont(forTextStyle: .footnote)
        handleLabel.textColor = UIColor(white: 1, alpha: 0.85)
        handleLabel.lineBreakMode = .byTruncatingTail
        nameBlock.addSubview(nameLabel)
        nameBlock.addSubview(handleLabel)
        nameBlock.isAccessibilityElement = true
        nameBlock.accessibilityTraits = .staticText

        chipsScroll.showsHorizontalScrollIndicator = false
        chipsScroll.alwaysBounceHorizontal = true
        chipsScroll.clipsToBounds = true
        chipsScroll.delegate = self
        fadeMask.startPoint = CGPoint(x: 0, y: 0.5)
        fadeMask.endPoint = CGPoint(x: 1, y: 0.5)
        chipsScroll.layer.mask = fadeMask

        // ⚠️ NO IMAGE OUTSIDE THE CONFIGURATION: with its glass gone the
        // button fell back to it, a tinted (red) cross left over the chips
        // as the row unfolded (the owner's recording, 2026-12-09).
        closeButton.accessibilityLabel = "Close"
        closeButton.addAction(UIAction { [weak self] _ in self?.onClose?() }, for: .primaryActionTriggered)
        avatar.onTap = { [weak self] in self?.onOpen?() }

        // The name under the avatar: it slides in from behind it.
        addSubview(nameBlock)
        addSubview(chipsScroll)
        addSubview(avatar)
        addSubview(closeButton)
        accessibilityElements = [avatar, nameBlock, chipsScroll, closeButton]
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Geometry (pure)

    /// How far the name moves left for the chips' `offset`: as far as they
    /// do, never right — at the start's rubber band it stays glued to the
    /// avatar (§3).
    static func nameShift(chipsOffset offset: CGFloat) -> CGFloat {
        max(0, offset)
    }

    /// The name's opacity once it has moved `shift` of its `width`.
    static func nameAlpha(shift: CGFloat, width: CGFloat) -> CGFloat {
        guard width > 0 else { return 1 }
        return max(0, min(1, 1 - shift / width))
    }

    /// The name block's width for a name and handle of these widths in
    /// `room` (the space between the avatar and the cross): theirs, at most
    /// `nameShare` of it.
    static func nameWidth(fitting natural: CGFloat, room: CGFloat) -> CGFloat {
        min(ceil(natural), max(0, room * nameShare))
    }

    /// The avatar's frame once folded: the row's leading margin.
    var restingAvatarFrame: CGRect {
        CGRect(
            x: Spacing.lg, y: (bounds.height - MapRowCell.side) / 2, width: MapRowCell.side, height: MapRowCell.side
        )
    }

    private var closeFrame: CGRect {
        CGRect(
            x: bounds.width - Spacing.lg - Self.closeSide, y: (bounds.height - Self.closeSide) / 2,
            width: Self.closeSide, height: Self.closeSide
        )
    }

    /// The scrolling area: from the avatar's trailing edge to the cross.
    private var chipsFrame: CGRect {
        let minX = restingAvatarFrame.maxX + Spacing.sm
        return CGRect(x: minX, y: 0, width: max(0, closeFrame.minX - Spacing.sm - minX), height: bounds.height)
    }

    /// The name block's width now.
    private(set) var nameWidth: CGFloat = 0

    // MARK: - Content

    /// Shows `subject` (unanimated: `open` animates).
    private func setSubject(_ subject: Subject, unseen: Bool, ringLeft: Double, menu: UIMenu?) {
        self.subject = subject
        setAvatar(unseen: unseen, ringLeft: ringLeft)
        self.menu = menu
        nameLabel.text = subject.title
        handleLabel.text = subject.handle.map { "@\($0)" }
        handleLabel.isHidden = subject.handle == nil
        nameBlock.accessibilityLabel = ([subject.title] + (subject.handle.map { ["@\($0)"] } ?? []))
            .joined(separator: ", ")
        avatar.debugBubble.accessibilityHint = {
            if case .place = subject { return "Opens the place" }
            return "Opens the profile"
        }()
        // A place: one chip, its page.
        if case .place = subject {
            setChips([MapRowChip(id: Self.openPlaceID, title: "Open place", posts: [])], animated: false)
        } else {
            setChips([], animated: false)
        }
        chipsScroll.contentOffset = .zero
    }

    /// The avatar as the subject's bubble, its unseen ring kept (the owner,
    /// 2026-12-09: "l'avatar doit garder le contour s'il en a un") — as much
    /// of it as is left (#2934).
    private func setAvatar(unseen: Bool, ringLeft: Double) {
        switch subject {
        case .person(let person, let friend)?:
            avatar.configure(
                .person(person, isFriend: friend), selected: true, unseen: unseen, ringLeft: ringLeft,
                pipeline: imagePipeline
            )
        case .place(let place)?:
            avatar.configure(.place(place), selected: true, pipeline: imagePipeline)
        case nil:
            break
        }
    }

    /// The place's one chip.
    static let openPlaceID = "open-place"

    /// Decodes the avatar.
    var imagePipeline: ImagePipeline?

    /// The chips, once the person's posts are known: the visible ones come
    /// in from the right, a little apart (§4.5).
    func setChips(_ chips: [MapRowChip], animated: Bool) {
        self.chips = chips
        chipButtons.forEach { $0.removeFromSuperview() }
        chipButtons = chips.map { chip in
            let button = UIButton(type: .custom)
            var configuration = UIButton.Configuration.glass()
            configuration.title = chip.id == Self.openPlaceID ? chip.title : chip.label
            configuration.cornerStyle = .capsule
            configuration.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 14, bottom: 0, trailing: 14)
            button.configuration = window == nil ? nil : configuration
            button.accessibilityLabel = chip.id == Self.openPlaceID ? chip.title : "\(chip.title), \(chip.count) posts"
            button.addAction(UIAction { [weak self] _ in self?.onChip?(chip) }, for: .primaryActionTriggered)
            chipsScroll.addSubview(button)
            return button
        }
        chipsScroll.accessibilityElements = chipButtons
        setNeedsLayout()
        layoutIfNeeded()
        if let all = chips.first(where: { $0.id == MapRowChip.allID }), let subject {
            announce("\(subject.title) selected, \(all.count) posts")
        }
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return }
        let visible = chipsScroll.bounds
        for (index, button) in chipButtons.enumerated() where button.frame.intersects(visible) {
            let final = button.frame
            let configuration = button.configuration
            button.frame = final.offsetBy(dx: Self.chipTravel, dy: 0)
            button.configuration = nil
            UIView.animate(
                springDuration: Self.chipSpring, bounce: Self.chipBounce, initialSpringVelocity: 0,
                delay: Double(index) * Self.chipStagger, options: [.allowUserInteraction, .beginFromCurrentState]
            ) {
                button.frame = final
                button.configuration = configuration
            }
        }
    }

    private func announce(_ text: String) {
        lastAnnouncement = text
        UIAccessibility.post(notification: .announcement, argument: text)
    }

    // MARK: - Opening and closing

    /// Folds onto `subject`, its avatar sliding from `start` (its place in
    /// the row, in this view's space) to the leading margin (§4).
    /// Interruptible: a close mid-way reverses from where things are.
    func open(
        _ subject: Subject, unseen: Bool = false, ringLeft: Double = 1, menu: UIMenu?, from start: CGRect,
        animated: Bool
    ) {
        setSubject(subject, unseen: unseen, ringLeft: ringLeft, menu: menu)
        isOpen = true
        isHidden = false
        layoutIfNeeded()
        let finalAvatar = restingAvatarFrame
        let finalName = nameBlock.frame
        materialise(closeButton, glass: false)
        let motion = animated && !UIAccessibility.isReduceMotionEnabled
        avatar.frame = motion ? start : finalAvatar
        // The name starts behind the avatar's trailing edge and follows it.
        nameBlock.frame = motion ? finalName.offsetBy(dx: start.maxX - finalAvatar.maxX, dy: 0) : finalName
        nameBlock.alpha = 0
        let reveal = {
            self.avatar.frame = finalAvatar
            self.nameBlock.frame = finalName
            self.nameBlock.alpha = 1
        }
        guard animated else {
            reveal()
            materialise(closeButton, glass: true)
            return
        }
        UIView.animate(
            springDuration: Self.slide, bounce: Self.slideBounce, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: reveal
        )
        UIView.animate(
            springDuration: Self.slide, bounce: Self.slideBounce, initialSpringVelocity: 0, delay: Self.closeDelay,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            self.materialise(self.closeButton, glass: true)
        }
    }

    /// Unfolds back, the avatar sliding to `end` (its place in the row at the
    /// row's old scroll), faster than the opening; `done` once it's there.
    func close(
        to end: CGRect, unseen: Bool = false, ringLeft: Double = 1, animated: Bool, done: @escaping () -> Void
    ) {
        isOpen = false
        // The ring as the row's bubble now wears it: seen meanwhile, it fades
        // out as the avatar slides back, so the two match on landing.
        setAvatar(unseen: unseen, ringLeft: ringLeft)
        // The name and the chips go at once (the owner, 2026-12-09:
        // "instantanément"); the avatar alone slides home.
        nameBlock.alpha = 0
        chipButtons.forEach { $0.isHidden = true }
        let motion = animated && !UIAccessibility.isReduceMotionEnabled
        let fold = {
            self.avatar.frame = motion ? end : self.avatar.frame
            self.materialise(self.closeButton, glass: false)
        }
        let finish = { (_: Bool) in
            // A reopening meanwhile owns the view again.
            guard !self.isOpen else { return }
            self.isHidden = true
            done()
        }
        guard animated else {
            fold()
            finish(true)
            return
        }
        UIView.animate(
            springDuration: Self.closing, bounce: Self.closingBounce, initialSpringVelocity: 0, delay: 0,
            options: [.allowUserInteraction, .beginFromCurrentState], animations: fold, completion: finish
        )
    }

    /// A glass button comes or goes through its own materialisation.
    private func materialise(_ button: UIButton, glass: Bool) {
        guard glass else {
            button.configuration = nil
            button.alpha = 1
            button.isUserInteractionEnabled = false
            return
        }
        var configuration = UIButton.Configuration.glass()
        configuration.image = AppSymbol.closeMark.image(role: .control)
        configuration.cornerStyle = .capsule
        button.configuration = configuration
        button.isUserInteractionEnabled = true
    }

    // MARK: - Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        let chipsArea = chipsFrame
        chipsScroll.frame = chipsArea.insetBy(dx: 0, dy: -Self.stretchRoom)
        let scrollHeight = chipsScroll.frame.height
        if !isAnimatingFrames { closeButton.frame = closeFrame }
        // The labels reach past the text by the outline's ink margin; the
        // block is the text's own box.
        let ink = OutlinedText.inkMargin
        let natural = max(nameLabel.intrinsicContentSize.width, handleLabel.intrinsicContentSize.width) - ink * 2
        nameWidth = Self.nameWidth(fitting: natural, room: chipsArea.width)
        let lineHeight = nameLabel.font.lineHeight
        let handleHeight = handleLabel.isHidden ? 0 : handleLabel.font.lineHeight
        let blockHeight = lineHeight + handleHeight
        nameLabel.frame = CGRect(x: -ink, y: -ink, width: nameWidth + ink * 2, height: lineHeight + ink * 2)
        handleLabel.frame = CGRect(
            x: -ink, y: lineHeight - ink, width: nameWidth + ink * 2, height: handleHeight + ink * 2
        )
        // The chips: after a spacer as wide as the name block.
        var x = nameWidth + Spacing.sm
        for button in chipButtons {
            let width = button.configuration == nil
                ? button.titleLabel?.intrinsicContentSize.width ?? 60
                : button.sizeThatFits(CGSize(width: .greatestFiniteMagnitude, height: Self.chipHeight)).width
            button.frame = CGRect(
                x: x, y: (scrollHeight - Self.chipHeight) / 2, width: max(width, Self.chipHeight),
                height: Self.chipHeight
            )
            x += button.frame.width + Spacing.sm
        }
        chipsScroll.contentSize = CGSize(width: max(x - Spacing.sm, chipsArea.width), height: scrollHeight)
        if !isAnimatingFrames {
            avatar.frame = restingAvatarFrame
            placeName(blockHeight: blockHeight)
        }
        updateFade()
    }

    /// Set while `open`/`close` move frames: layout leaves those alone.
    private var isAnimatingFrames: Bool { avatar.layer.animationKeys()?.isEmpty == false }

    private func placeName(blockHeight: CGFloat? = nil) {
        let shift = Self.nameShift(chipsOffset: chipsScroll.contentOffset.x)
        let height = blockHeight ?? nameBlock.bounds.height
        nameBlock.frame = CGRect(
            x: chipsFrame.minX - shift, y: (bounds.height - height) / 2, width: nameWidth, height: height
        )
        if isOpen { nameBlock.alpha = Self.nameAlpha(shift: shift, width: nameWidth) }
    }

    /// Soft edges on both sides of the scrolling area (§3).
    private func updateFade() {
        fadeMask.frame = chipsScroll.bounds
        let width = max(chipsScroll.bounds.width, 1)
        let edge = Double(min(Self.edgeFade / width, 0.5))
        fadeMask.colors = [UIColor.clear, .black, .black, .clear].map(\.cgColor)
        fadeMask.locations = [0, NSNumber(value: edge), NSNumber(value: 1 - edge), 1]
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        fadeMask.frame = scrollView.bounds
        CATransaction.commit()
        placeName()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        // Glass materialises on a window only (#46).
        guard window != nil, !chips.isEmpty, chipButtons.first?.configuration == nil else { return }
        setChips(chips, animated: false)
    }

    #if DEBUG
    /// The chips' scroller, the name block and the chips. Tests.
    var debugChipsScroll: UIScrollView { chipsScroll }
    var debugNameBlock: UIView { nameBlock }
    var debugChipButtons: [UIButton] { chipButtons }
    var debugCloseButton: UIButton { closeButton }
    /// Whether every chip is out of sight (the close). Tests.
    var debugChipsHidden: Bool { chipButtons.allSatisfy(\.isHidden) }
    /// Whether the cross draws a glyph: only inside its glass. Tests.
    var debugCloseShowsGlyph: Bool {
        closeButton.configuration?.image != nil || closeButton.image(for: .normal) != nil
    }
    #endif
}
