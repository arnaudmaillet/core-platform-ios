import CoreModels
import DesignSystem
import MediaCore
import UIKit

/// The app's ONE person pill (#1277): a face, a name over who the person is
/// to the viewer (#3041, #3035's rule), drawn inside a bar item's glass.
///
/// ```
///   [ (MH) Marcus Holt ]      [ (TL) Tessa Lima ]     [ (RM) Rita Moreno ]
///          👥 Friends                Follows you              @rita.moreno
/// ```
///
/// It is the post page's toolbar pill, the conversation's bar and the text
/// composer's (through Feed's `SnapAuthorIdentityView`, which adds the swaps
/// between people), and the profile's navigation bar once its tray has
/// scrolled away. It DRAWS; who is shown, and what the relation is, stay
/// with each host.
///
/// - The face follows the avatar contract: the initials first, the picture
///   hydrating over them (`AvatarView`).
/// - It takes its content's width, at most its cap (`setWidthBudget`): the
///   name truncates first, the handle only once the name has nothing left to
///   give (`BarIdentityStyle`).
/// - The face is whole: no badge, no cutout (#2603), and the name wears no
///   mark (#3041): a PERSON's second line says who they are to the viewer —
///   "👥 Friends", "Follows you" or "@handle" (`AuthorContextLine`, the one
///   mapping; `AuthorContextLineView`, the one drawing, the media page's and
///   the lists' band's) — cross-faded when the relation lands or changes,
///   never a blur of the pill (`setContextLine`). A group's subtitle and the
///   post's sound (#2409) are plain words in its place (`setName`).
/// - Until a person is set it shows redaction bars, at a plausible floor
///   width (`coldWidth`), so the first person is a small glide, not a pop.
public final class PersonPill: UIView {
    /// The bar's item wrapper height on iOS 26 — the box the face centres in.
    public static let wrapperHeight: CGFloat = 36
    /// Called when the pill is tapped. Without one the pill takes no tap of
    /// its own: a host that fades it (a swap between people) keeps the tap
    /// on itself, where a faded pill cannot lose it.
    public var onTap: (() -> Void)? {
        didSet { tapRecognizer.isEnabled = onTap != nil }
    }
    private lazy var tapRecognizer = UITapGestureRecognizer(target: self, action: #selector(tapped))

    /// The face: the initials, the picture dissolved in over them (#943).
    public let avatar: AvatarView
    /// The face's place in the row (#2233): the person's avatar, or a
    /// group's picture over it (`setGroupAvatar`). A slot, so the avatar can
    /// hide under a group without the row collapsing its place — and hidden,
    /// never faded: a platter flattens a partial alpha.
    private let faceSlot = UIView()
    /// A group's picture, made the first time the pill shows a group.
    private var groupAvatar: GroupAvatarView?
    /// The bucket the face is decoded at, a group's faces included.
    private let faceSize: ImageBucket
    private let nameLabel = FriendsNameLabel()
    private let handleLabel = UILabel()
    /// The handle's line, which may scroll (#2409): it hosts `handleLabel`.
    private lazy var handleLine = PersonPillScrollingLine(label: handleLabel)
    /// A person's second line in `handleLine`'s place (#3041).
    private let contextLineView = AuthorContextLineView()
    /// Redacted stand-ins shown where the labels will be until the first
    /// person is set — the system placeholder idiom.
    private let namePlaceholder = PersonPill.makeRedactionBar(width: 96, height: 12)
    private let handlePlaceholder = PersonPill.makeRedactionBar(width: 64, height: 9)
    private let labelsStack = UIStackView()

    /// The widest the pill ever is, whatever the budget.
    private let ceiling: CGFloat
    /// The floor while the redaction bars show; nil for none.
    private let coldWidth: CGFloat?
    private var maxWidthConstraint: NSLayoutConstraint?
    /// The labels' end of the row, `Spacing.md` short of the pill's — none
    /// when the pill is its face alone.
    private var rowTrailingConstraint: NSLayoutConstraint?
    private var minWidthConstraint: NSLayoutConstraint?

    /// - Parameters:
    ///   - height: the pill's height, under its bar's own wrapper (999).
    ///   - ceiling: the widest it ever is.
    ///   - coldWidth: its floor while no person is set.
    public init(
        height: CGFloat = PersonPill.wrapperHeight,
        ceiling: CGFloat = .greatestFiniteMagnitude,
        coldWidth: CGFloat? = nil,
        faceSize: ImageBucket = .avatar
    ) {
        self.ceiling = ceiling
        self.coldWidth = coldWidth
        self.faceSize = faceSize
        avatar = AvatarView(diameter: AvatarImageView.bubbleDiameter, size: faceSize)
        super.init(frame: .zero)

        // Clear: with no picture (yet) the initials behind show through.
        avatar.picture.backgroundColor = .clear
        // The bars' one identity look (`BarIdentityStyle`): the name at a bar
        // item's title size over the handle, the name giving way first.
        BarIdentityStyle.apply(name: nameLabel, handle: handleLabel)
        // The person's line in the handle's type and ink, outranking the
        // name as the handle does: the name gives way first.
        contextLineView.font = handleLabel.font
        contextLineView.textColor = handleLabel.textColor
        contextLineView.setContentCompressionResistancePriority(
            handleLabel.contentCompressionResistancePriority(for: .horizontal), for: .horizontal
        )
        contextLineView.isHidden = true
        for label in [nameLabel, handleLabel, contextLineView] as [UIView] {
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0
            label.layer.shadowRadius = 3
            label.layer.shadowOffset = .zero
        }

        for view in [nameLabel, namePlaceholder, handleLine, contextLineView, handlePlaceholder] {
            labelsStack.addArrangedSubview(view)
        }
        labelsStack.axis = .vertical
        labelsStack.alignment = .leading
        // Any width the pill has beyond (or short of) its content — the cold
        // floor, the cap — is the labels area's: it is the one member that
        // gives way.
        labelsStack.setContentHuggingPriority(.defaultLow, for: .horizontal)
        labelsStack.setContentCompressionResistancePriority(UILayoutPriority(749), for: .horizontal)

        avatar.pin(to: faceSlot)
        let row = UIStackView(arrangedSubviews: [faceSlot, labelsStack])
        row.axis = .horizontal
        row.alignment = .center
        row.spacing = Spacing.sm
        // The face's leading inset matches its breathing in the wrapper, so it
        // sits evenly in the glass on three sides; the labels end the pill.
        let breathing = max(0, (Self.wrapperHeight - AvatarImageView.bubbleDiameter) / 2)
        let rowTrailing = row.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Spacing.md)
        rowTrailingConstraint = rowTrailing
        row.constrain(in: self) { parent in
            row.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: breathing)
            rowTrailing
            row.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }

        // 999, never required: the bar pins its wrapper with autoresizing
        // constraints on its first pass; a required height fights it.
        let heightConstraint = heightAnchor.constraint(equalToConstant: height)
        heightConstraint.priority = UILayoutPriority(999)
        heightConstraint.isActive = true
        // Before any budget: the ceiling, or a sane bar width without one.
        let maxWidth = widthAnchor.constraint(lessThanOrEqualToConstant: ceiling.isFinite ? ceiling : 220)
        maxWidth.isActive = true
        maxWidthConstraint = maxWidth
        if let coldWidth {
            let minWidth = widthAnchor.constraint(greaterThanOrEqualToConstant: coldWidth)
            minWidth.priority = UILayoutPriority(999)
            minWidthConstraint = minWidth
        }
        setRedacted(true)

        // ONE element (#1277): "Name, follows you" (#3041).
        isAccessibilityElement = true
        accessibilityTraits = .button
        tapRecognizer.isEnabled = false
        addGestureRecognizer(tapRecognizer)
        updateAccessibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - Person

    /// The name and the second line's words, as shown — the line itself
    /// once a person's is set (`setContextLine`). An empty handle leaves the
    /// name alone on the pill. Clears the redaction bars.
    public func setName(_ name: String, handle: String) {
        setRedacted(false)
        nameLabel.text = name
        handleLabel.text = handle
        handleLine.textDidChange()
        updateAccessibility()
    }

    /// The handle line alone.
    public func setHandle(_ handle: String) {
        handleLabel.text = handle
        handleLine.textDidChange()
        updateAccessibility()
    }

    /// Whether a second line longer than the room slides through it instead
    /// of truncating (#2409: the full-screen page's sound line).
    public var scrollsSecondLine: Bool {
        get { handleLine.scrolls }
        set { handleLine.scrolls = newValue }
    }

    /// Whether the second line is sliding now. Tests.
    public var isScrollingSecondLine: Bool { handleLine.scrollDistance != nil }

    /// The second line's frame in `space` — where a tap on it lands (#2409).
    public func secondLineFrame(in space: UICoordinateSpace) -> CGRect {
        handleLine.isHidden || labelsStack.isHidden ? .null : handleLine.convert(handleLine.bounds, to: space)
    }

    public var name: String? { nameLabel.text }
    public var handle: String? { handleLabel.text }

    // MARK: - A person's line (#3041)

    /// The person's line under the name; nil while the second line is plain
    /// words (a group's subtitle, the post's sound).
    public private(set) var contextLine: AuthorContextLine?

    /// Draws a PERSON's second line (#3041, #3035's rule): `line` for
    /// `handle` (without its "@") — "👥 Friends", "Follows you" or
    /// "@handle". A change of line for the same handle cross-fades when
    /// `animated` and on screen (#2419's rule); anything else is drawn at
    /// once. Nil gives the place back to the words `setName` set.
    public func setContextLine(_ line: AuthorContextLine?, handle: String, animated: Bool) {
        let shown = contextLine != nil
        contextLine = line
        if let line {
            if shown, handle == contextLineView.handle {
                contextLineView.setLine(line, animated: animated)
            } else {
                contextLineView.configure(line: line, handle: handle, age: nil)
            }
        }
        applySecondLine()
        updateAccessibility()
    }

    /// The words, or the person's line, under the name.
    private func applySecondLine() {
        let showsLine = contextLine != nil && !isRedacted
        contextLineView.isHidden = !showsLine
        handleLine.isHidden = isRedacted || contextLine != nil
    }

    /// Whether the redaction bars show: no person set yet.
    public private(set) var isRedacted = true

    private func setRedacted(_ redacted: Bool) {
        isRedacted = redacted
        nameLabel.isHidden = redacted
        namePlaceholder.isHidden = !redacted
        applySecondLine()
        handlePlaceholder.isHidden = !redacted
        // The stand-in bars need a gap of their own; label line-heights carry
        // it once hydrated.
        labelsStack.spacing = redacted ? 5 : 0
        applyWidthFloor()
    }

    // MARK: - Width

    /// Caps the pill's width — the room its bar leaves it, under its ceiling.
    /// It takes its intrinsic width, at most this, and truncates past it.
    /// Returns whether the cap changed, so a host can ask its bar for a pass.
    @discardableResult
    public func setWidthBudget(_ budget: CGFloat?) -> Bool {
        widthBudget = budget
        return applyCap()
    }

    /// The room the bar leaves the pill (`setWidthBudget`).
    private var widthBudget: CGFloat?

    /// Whether the pill stands AT its budget, past its ceiling (#2409): the
    /// full-screen page's followed author, stretched to the repost. The
    /// budget is then its width — the room its bar leaves it, read off the
    /// bar's measured platters, as the toolbar pill's fixed width always was
    /// (`SnapBarPillWidths`).
    ///
    /// ⚠️ A WIDTH, NOT A STRETCH: a view that asks for the bar's free width
    /// at the lowest priority (`StretchedBarLabel`) loses to the labels'
    /// stack, which hugs its widest line above that priority — measured on
    /// the simulator (2026-11-25), the pill stayed at its content's width.
    /// Returns whether the cap changed.
    @discardableResult
    public func setStretches(_ stretches: Bool) -> Bool {
        guard stretches != self.stretches else { return false }
        self.stretches = stretches
        let changed = applyCap()
        applyStretch()
        return changed
    }

    public private(set) var stretches = false

    /// The stretched width, at the cap (999: the bar's first pass pins its
    /// wrapper, as for the height).
    private lazy var stretchWidth: NSLayoutConstraint = {
        let width = widthAnchor.constraint(equalToConstant: 0)
        width.priority = UILayoutPriority(999)
        return width
    }()

    private func applyStretch() {
        let cap = widthCap
        stretchWidth.constant = cap.isFinite ? cap : 0
        stretchWidth.isActive = stretches && cap.isFinite
    }

    private func applyCap() -> Bool {
        let roof = stretches ? .greatestFiniteMagnitude : ceiling
        let target = min(roof, widthBudget ?? roof)
        guard target > 0, target.isFinite, maxWidthConstraint?.constant != target else { return false }
        maxWidthConstraint?.constant = target
        applyWidthFloor()
        applyFaceOnly()
        if stretches { applyStretch() }
        return true
    }

    /// The narrowest a pill is drawn (#1924, the owner): its face alone, in
    /// a circle — the bar's bubble around the avatar.
    public static let faceOnlyWidth: CGFloat = AvatarImageView.bubbleDiameter

    /// The cap under which the labels give way altogether: the face, the
    /// gap past it and the pill's end, and room for a few letters. Squeezed
    /// below it, the row crushed the face into an oval.
    static var faceOnlyThreshold: CGFloat {
        faceOnlyWidth + Spacing.sm + Spacing.md + 32
    }

    /// Whether the pill shows its face alone, its cap too narrow for a name.
    public var showsFaceOnly: Bool { labelsStack.isHidden }

    private func applyFaceOnly() {
        let faceOnly = widthCap < Self.faceOnlyThreshold
        guard faceOnly != labelsStack.isHidden else { return }
        labelsStack.isHidden = faceOnly
        rowTrailingConstraint?.constant = faceOnly ? 0 : -Spacing.md
        updateAccessibility()
    }

    /// The widest the pill is drawn now.
    public var widthCap: CGFloat { maxWidthConstraint?.constant ?? ceiling }

    /// The cold floor holds while the redaction bars show, and never under a
    /// cap narrower than it, which it would otherwise out-argue.
    private func applyWidthFloor() {
        guard let coldWidth else { return }
        minWidthConstraint?.isActive = isRedacted && widthCap >= coldWidth
    }

    // MARK: - A group (#2233)

    /// Draws a group's picture in the face's place (#2233) — its photo, its
    /// members' faces cut apart, or its initials (`GroupAvatarView`), the
    /// same component as its inbox row, so the two always agree. Nil gives
    /// the face back to the person's avatar. A group's name wears no mark.
    ///
    /// The same content again changes nothing; new faces or a photo update
    /// the picture in place, the faces already drawn kept — no flash.
    public func setGroupAvatar(_ content: GroupAvatarContent?, pipeline: ImagePipeline?) {
        guard let content else {
            groupAvatar?.setContent(nil, pipeline: nil)
            groupAvatar?.isHidden = true
            avatar.isHidden = false
            return
        }
        let view = groupAvatar ?? makeGroupAvatar()
        view.isHidden = false
        view.setContent(content, pipeline: pipeline)
        avatar.isHidden = true
    }

    /// The group drawn in the face's place, nil for a person.
    public var groupAvatarContent: GroupAvatarContent? {
        guard let groupAvatar, !groupAvatar.isHidden else { return nil }
        return groupAvatar.content
    }

    /// The group's picture view, nil before the pill first showed a group.
    /// Tests.
    public var debugGroupAvatar: GroupAvatarView? { groupAvatar }

    private func makeGroupAvatar() -> GroupAvatarView {
        let view = GroupAvatarView(diameter: AvatarImageView.bubbleDiameter, size: faceSize)
        // The pill is the one element: it says the group's name.
        view.isAccessibilityElement = false
        view.pin(to: faceSlot)
        groupAvatar = view
        return view
    }

    #if DEBUG
    /// The name's label. Tests.
    public var debugNameLabel: FriendsNameLabel { nameLabel }
    /// The person's line (#3041). Tests.
    public var debugContextLine: AuthorContextLineView { contextLineView }
    /// Whether anything is drawn on or round the face — a badge, a ring, a
    /// mask: never (#2082, #2603). Tests.
    public var drawsAnythingOnTheFace: Bool {
        avatar.layer.borderWidth > 0 || avatar.layer.mask != nil || subviews.count > 1
    }
    #endif

    // MARK: - Look

    /// The labels' SHADOW, for a pill floating over an arbitrary photo with
    /// no background of its own. The colours are semantic and resolve from
    /// the bar's theme; the friends glyph wears its line's (#2656).
    public func setOverMedia(_ overMedia: Bool) {
        for label in [nameLabel, handleLabel, contextLineView] as [UIView] {
            label.layer.shadowOpacity = overMedia ? 0.5 : 0
        }
    }

    // MARK: - Interaction

    @objc private func tapped() { onTap?() }

    private func updateAccessibility() {
        let name = nameLabel.text.map { _ in nameLabel.spokenName } ?? ""
        // A person: "Noah Brandt, follows you" (`AuthorContextLine.spoken`).
        guard contextLine == nil else {
            accessibilityLabel = contextLineView.spokenIdentity(name: name, spokenAge: nil)
            return
        }
        accessibilityLabel = [name, handleLabel.text ?? ""].filter { !$0.isEmpty }.joined(separator: ", ")
    }

    private static func makeRedactionBar(width: CGFloat, height: CGFloat) -> UIView {
        let bar = UIView()
        bar.backgroundColor = UIColor.white.withAlphaComponent(0.3)
        bar.layer.cornerRadius = height / 2
        bar.layer.cornerCurve = .continuous
        // Below the width cap: a narrow pill shortens the bar rather than
        // being widened by it.
        let length = bar.widthAnchor.constraint(equalToConstant: width)
        length.priority = .defaultHigh
        length.isActive = true
        bar.heightAnchor.constraint(equalToConstant: height).isActive = true
        return bar
    }

    #if DEBUG
    /// The lines the pill shows, top to bottom.
    public var debugShownLines: [String] {
        guard !labelsStack.isHidden else { return [] }
        var second: String?
        if !contextLineView.isHidden {
            second = contextLineView.text
        } else if !handleLine.isHidden {
            second = handleLabel.text
        }
        return [nameLabel.isHidden ? nil : nameLabel.text, second].compactMap { $0 }.filter { !$0.isEmpty }
    }
    public var debugNameFont: UIFont { nameLabel.font }
    public var debugHandleFont: UIFont { handleLabel.font }
    /// The face's and the name's frames in the pill's space.
    public var debugGeometry: (face: CGRect, name: CGRect) {
        layoutIfNeeded()
        return (avatar.convert(avatar.bounds, to: self), nameLabel.convert(nameLabel.bounds, to: self))
    }
    #endif
}
