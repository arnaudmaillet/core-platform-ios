import MediaCore
import CoreModels
import DesignSystem
import MediaUI
import PostSurfaces
import ThreadKit
import UIKit

/// The media attribution (mini circular cover + author name + audio line)
/// hosted as the *leading* item of the navigation controller's native
/// toolbar — the bottom-bar sibling of `SnapAuthorIdentityView`, and built on
/// the same contracts:
///
/// - FIXED width in the snap feed (`setFixedWidth`, read off the toolbar by
///   `SnapBarPillWidths`): the capsule never changes size from one post to
///   the next, and a long name or sound truncates inside it. Elsewhere (a
///   published text post's footer) it hugs its content under a small cap.
///   Either way the `.flexibleSpace()` item next to it owns the spacer role
///   natively.
/// - Rigidity flows one way: the cover is fixed (shared `bubbleDiameter`
///   circle), the labels compress first (749, one under UIKit's default), so
///   a long author name truncates instead of pushing the trailing actions.
/// - Page-fed, ONE VIEW IN ONE ITEM for the screen's life: a page that draws
///   something else blurs the old content out and the new in, inside the
///   item (`BarItemContentTransition`) — the identity pill's mechanism. The
///   glass platter never morphs.
final class SnapMediaAttributionView: UIView, TimeTicking {
    /// The bar-bubble invariant: every bubble on the feed's bars — back
    /// button, identity pill wrapper, and all three toolbar bubbles — renders
    /// 36pt tall (the bar item wrapper's own height on iOS 26), so the system
    /// glass capsules read as one family top and bottom.
    private static let height: CGFloat = 36
    /// The hugging cap, for a host that does not fix the width. The feed's
    /// fixed width is the toolbar's own room (`SnapBarPillWidths` —
    /// ⚠️ a toolbar short of room folds its trailing items into UIKit's own
    /// `•••`, it does not truncate anything).
    private static let defaultMaxWidth: CGFloat = 120
    private var maxWidthConstraint: NSLayoutConstraint?
    private var fixedWidthConstraint: NSLayoutConstraint?
    /// The pill's width in FIXED mode; nil while it hugs its content.
    private(set) var fixedWidth: CGFloat?

    /// A tap on the pill — the feed opens the sound sheet. Nil keeps it a label.
    var onTap: (() -> Void)?

    private let coverView = AvatarImageView()
    private let titleLabel = UILabel()
    private let trackLabel = UILabel()

    /// The post the cover task is loading for — compared on arrival so a fast
    /// page-past cannot land an image on the wrong pill.
    private var postID: PostID?
    /// What is actually on screen, so a repeat call can tell "same page again"
    /// from "same page, better data".
    private var renderedModel: FeedItemDisplayModel?
    private var renderedSound: SoundCredit = .unresolved
    private var renderedCover: Cover = .post
    private var renderedSoundLine: String?
    private var coverTask: Task<Void, Never>?
    /// The record's cover on the media slot (#1772): a bone on the dark
    /// ground while a remote cover loads, the slot's arrival when it lands.
    private lazy var coverSlot: CoverSlot = {
        let slot = CoverSlot(view: coverView, size: Self.coverBucket)
        slot.bone?.fill = Surface.skeletonOnDark
        return slot
    }()
    /// Everything the pill draws, edge-pinned: the one view a content change
    /// fades — a CONTAINER, because a platter flattens a label's own partial
    /// alpha to opaque.
    private let contentView = UIView()
    /// Blurs one attribution out and the next in, inside the one toolbar item.
    private lazy var contentTransition: BarItemContentTransition = {
        let transition = BarItemContentTransition(host: self, content: contentView)
        // Only a hugging pill has a new width to take.
        transition.remeasure = { [weak self] duration in
            guard let self, self.fixedWidth == nil else { return }
            BarItemRemeasure.run(self, duration: duration)
        }
        transition.didSettle = { [weak self] in self?.onContentSettled?() }
        return transition
    }()
    /// Once a content change has fully landed.
    var onContentSettled: (() -> Void)?

    init() {
        super.init(frame: .zero)

        // The shared bar-surface circle: same diameter as the identity
        // avatars, perfectly round by construction.
        // The media's ground on dark (#1771): what a failed cover leaves.
        coverView.backgroundColor = Surface.mediaGroundOnDark
        coverView.widthAnchor.constraint(equalToConstant: AvatarImageView.bubbleDiameter).isActive = true
        coverView.heightAnchor.constraint(equalToConstant: AvatarImageView.bubbleDiameter).isActive = true

        titleLabel.font = UIFont.scaledFont(forTextStyle: .footnote, weight: .semibold)
        titleLabel.textColor = .label
        trackLabel.font = .appFont(forTextStyle: .caption2)
        trackLabel.textColor = .secondaryLabel

        // The toolbar is transparent over arbitrary media; shadows keep the
        // text legible without a background (same treatment as the identity
        // pill above).
        for label in [titleLabel, trackLabel] {
            label.layer.shadowColor = UIColor.black.cgColor
            label.layer.shadowOpacity = 0.5
            label.layer.shadowRadius = 3
            label.layer.shadowOffset = .zero
        }

        let labelsStack = UIStackView(arrangedSubviews: [titleLabel, trackLabel])
        labelsStack.axis = .vertical
        labelsStack.alignment = .leading
        labelsStack.setContentCompressionResistancePriority(UILayoutPriority(749), for: .horizontal)

        let row = UIStackView(arrangedSubviews: [coverView, labelsStack])
        row.axis = .horizontal
        row.spacing = Spacing.sm
        row.alignment = .center
        // The cover's uniform breathing inside the item wrapper, matching the
        // identity pill's inset math on the opposite bar.
        let breathing = max(0, (Self.height - AvatarImageView.bubbleDiameter) / 2)
        contentView.pin(to: self)
        row.constrain(in: contentView) { parent in
            row.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: breathing)
            row.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -Spacing.sm)
            row.centerYAnchor.constraint(equalTo: parent.centerYAnchor)
        }
        // 999, never required: the bar wraps custom items in its own
        // fixed-height container via autoresizing constraints; anything
        // required loses to that with a console break.
        let height = heightAnchor.constraint(equalToConstant: Self.height)
        height.priority = UILayoutPriority(999)
        height.isActive = true
        let maxWidth = widthAnchor.constraint(lessThanOrEqualToConstant: Self.defaultMaxWidth)
        maxWidth.isActive = true
        maxWidthConstraint = maxWidth

        let press = UILongPressGestureRecognizer(target: self, action: #selector(pressed(_:)))
        press.minimumPressDuration = 0
        press.cancelsTouchesInView = false
        addGestureRecognizer(press)
        isAccessibilityElement = true
        accessibilityTraits = .button
    }

    /// The app's one press: shrink and dim while held, act on a lift inside.
    @objc private func pressed(_ gesture: UILongPressGestureRecognizer) {
        // Only a post with a sound opens anything.
        guard onTap != nil, renderedSoundLine != nil else { return setPressed(false) }
        let inside = bounds.insetBy(dx: -12, dy: -12).contains(gesture.location(in: self))
        switch gesture.state {
        case .began, .changed:
            setPressed(inside)
        case .ended:
            setPressed(false)
            if inside { onTap?() }
        default:
            setPressed(false)
        }
    }

    private func setPressed(_ pressed: Bool) {
        UIView.animate(withDuration: pressed ? 0.12 : 0.22, delay: 0,
                       usingSpringWithDamping: 0.8, initialSpringVelocity: 0,
                       options: [.allowUserInteraction, .beginFromCurrentState]) {
            self.transform = pressed ? CGAffineTransform(scaleX: 0.95, y: 0.95) : .identity
            self.alpha = pressed ? 0.7 : 1
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Pins the pill to `width`, or lets it hug its content again with nil —
    /// the author pill's `setFixedWidth`, same rules: set before the item is
    /// handed over (the frame is written while there is no bar), and changed
    /// on an installed pill only with the toolbar's own geometry, which asks
    /// the bar for a pass. Returns whether anything changed.
    @discardableResult
    func setFixedWidth(_ width: CGFloat?) -> Bool {
        guard width != fixedWidth else { return false }
        fixedWidth = width
        if let width {
            if let fixedWidthConstraint {
                fixedWidthConstraint.constant = width
            } else {
                // 999, never required — the bar-bubble doctrine.
                let constraint = widthAnchor.constraint(equalToConstant: width)
                constraint.priority = UILayoutPriority(999)
                fixedWidthConstraint = constraint
            }
            fixedWidthConstraint?.isActive = true
        } else {
            fixedWidthConstraint?.isActive = false
        }
        maxWidthConstraint?.isActive = width == nil
        if superview == nil {
            frame.size = systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        } else {
            BarItemRemeasure.run(self, duration: nil)
        }
        return true
    }

    /// The SHADOW only — the identity pill's rule, for the same reason: the
    /// colours are semantic and come from the toolbar's theme.
    func setOverMedia(_ overMedia: Bool) {
        for label in [titleLabel, trackLabel] {
            label.layer.shadowOpacity = overMedia ? 0.5 : 0
        }
    }

    /// Shows `model`'s attribution. A page change blurs the content across and
    /// reloads the cover (guarded against fast page-past); the same CONTENT is
    /// a no-op.
    ///
    /// ⚠️ The guard compares the MODEL, not its id, and that is the whole
    /// difference between a pill that fills in and one that does not. A page
    /// opened from a grid is shown twice from one id — the projection the grid
    /// handed over, then the entry the network returns — so an id-keyed
    /// early-out reads the second call as "same post, nothing to do" and keeps
    /// the projection's anonymous author for the life of the screen. The
    /// purpose of the guard is unharmed: a re-settle on an unchanged page still
    /// skips the transition and the cover refetch, because an unchanged page
    /// has an unchanged model.
    /// What the second line says about the post's sound.
    enum SoundCredit: Equatable {
        /// Nobody asked: the model's own derived line, or its meta line.
        case unresolved
        /// The post plays this — a tap opens it.
        case sound(String)
        /// The post plays nothing, and the line says so.
        case none
    }

    /// What the round cover shows.
    enum Cover: Equatable {
        /// The post's own picture — its thumbnail, or the author's avatar.
        case post
        /// The sound's artwork: the cover of the song or original sound.
        case artwork(URL)
        /// A sound with no artwork of its own: a note, never somebody's photo.
        case note
    }

    /// The second line `sound` puts under `model`'s name, read at `now`.
    private static func line(for model: FeedItemDisplayModel, sound: SoundCredit, now: Date = Date()) -> String {
        switch sound {
        case .sound(let line): line
        case .none: "No audio"
        // Derived attribution until the BFF carries track metadata; non-audio
        // posts fall back to the handle/time meta line, its age alive (#3028).
        case .unresolved: model.audioText ?? model.metaText(now: now)
        }
    }

    /// Whether the second line carries the post's age: the meta line.
    private static func showsAge(_ model: FeedItemDisplayModel, sound: SoundCredit) -> Bool {
        if case .unresolved = sound { return model.audioText == nil && model.publishedAt != nil }
        return false
    }

    /// The pill as VoiceOver reads it: the age spoken whole ("3 minutes ago").
    private static func spokenLabel(for model: FeedItemDisplayModel, sound: SoundCredit, now: Date) -> String {
        let line = showsAge(model, sound: sound) ? model.spokenMetaText(now: now) : line(for: model, sound: sound, now: now)
        return "\(model.authorName), \(line)"
    }

    /// The minute clock's tick (#3028): the meta line's age read again, the
    /// line redrawn only when its words changed.
    func timeDidTick(now: Date) {
        guard let model = renderedModel, Self.showsAge(model, sound: renderedSound) else { return }
        let line = Self.line(for: model, sound: renderedSound, now: now)
        guard line != trackLabel.text else { return }
        trackLabel.text = line
        accessibilityLabel = Self.spokenLabel(for: model, sound: renderedSound, now: now)
        shownContentKey = Self.contentKey(for: model, sound: renderedSound, cover: renderedCover)
    }

    /// The picture the round cover draws, nil for the note.
    static func coverURL(for model: FeedItemDisplayModel, cover: Cover) -> URL? {
        switch cover {
        case .note: nil
        case .artwork(let artwork): artwork
        // The media's thumbnail, else the author's avatar.
        case .post: model.thumbnailURL ?? model.avatarURL
        }
    }

    /// Everything the pill DRAWS for this post, as one string: the name, the
    /// sound line, whether a tap opens anything, and the cover.
    ///
    /// It is what the snap feed compares before transitioning. Two pages that
    /// draw the same pill (one person's posts set to one song with its own
    /// artwork) change nothing on the bar; anything that draws differently
    /// blurs across. A post's own id is deliberately NOT in it: the cover
    /// already carries the post whenever the post is what it shows.
    static func contentKey(
        for model: FeedItemDisplayModel, sound: SoundCredit = .unresolved, cover: Cover = .post
    ) -> String {
        let tappable = if case .sound = sound { "tap" } else { "-" }
        let picture = switch cover {
        case .note: "note"
        case .artwork, .post: coverURL(for: model, cover: cover)?.absoluteString ?? "blank"
        }
        return [model.authorName, line(for: model, sound: sound), tappable, picture].joined(separator: "|")
    }

    /// `contentKey` of what the pill shows now; nil before its first post.
    private(set) var shownContentKey: String?

    /// Decodes `model`'s cover into the pipeline ahead of need — the next
    /// page's — so the pill's swap to it is drawn with it.
    static func warmCover(
        for model: FeedItemDisplayModel, cover: Cover, pipeline: ImagePipeline
    ) {
        guard let url = coverURL(for: model, cover: cover),
              !url.isFileURL, !pipeline.isDecoded(url, size: coverBucket) else { return }
        Task { @MainActor in
            _ = try? await pipeline.image(for: url, size: coverBucket)
        }
    }

    /// - Parameter animated: whether a change blurs across
    ///   (`BarItemContentTransition`); false, or a pill not in a window, swaps
    ///   in one frame. The pill's STATE (what a tap opens, what the cover
    ///   fetch is for) is the new post at once; only the drawing waits for the
    ///   transition's midpoint.
    func setPost(
        _ model: FeedItemDisplayModel, sound: SoundCredit = .unresolved, cover: Cover = .post,
        pipeline: ImagePipeline, animated: Bool = true
    ) {
        let soundLine: String? = if case .sound(let line) = sound { line } else { nil }
        guard model != renderedModel || sound != renderedSound || cover != renderedCover else { return }
        let isNewPost = model.id != renderedModel?.id
        renderedModel = model
        renderedSound = sound
        renderedCover = cover
        shownContentKey = Self.contentKey(for: model, sound: sound, cover: cover)
        renderedSoundLine = soundLine
        let now = MinuteClock.shared.now
        let line = Self.line(for: model, sound: sound, now: now)
        let spoken = Self.spokenLabel(for: model, sound: sound, now: now)
        if Self.showsAge(model, sound: sound) { MinuteClock.shared.follow(self) } else { MinuteClock.shared.unfollow(self) }
        postID = model.id
        let url = Self.coverURL(for: model, cover: cover)
        let id = model.id

        contentTransition.perform(animated: animated) {
            // A new post's record starts upright; the same one keeps its angle.
            // At the swap, not before: the old cover must not snap upright
            // while it is blurring out.
            if isNewPost { self.resetSpin() }
            self.titleLabel.text = model.authorName
            self.trackLabel.text = line
            self.accessibilityLabel = spoken
            self.accessibilityHint = soundLine == nil ? nil : "Opens the sound"
            // The cover through the slot, at the swap (#1772): one in memory
            // is drawn in this pass — the blur's new still pictures it — and a
            // remote one arrives on the media's ladder after the swap.
            switch cover {
            case .note:
                self.coverSlot.reset()
                self.coverSlot.apply(Self.noteImage)
            case .artwork, .post:
                if let url, !url.isFileURL {
                    self.coverSlot.load(url, pipeline: pipeline, item: id)
                } else {
                    self.coverSlot.reset()
                    // A file read once already is in memory: drawn now.
                    if let url, let kept = pipeline.cachedImage(for: url, size: Self.coverBucket) {
                        self.coverSlot.apply(kept)
                    }
                }
            }
        }

        coverTask?.cancel()
        // ⚠️ A FILE is read as it is (#680): the mock pipeline paints a colour
        // for any URL it does not recognise, a file among them. Kept in the
        // pipeline's memory, so the sound bubble and the next swap read it
        // without touching the disk again.
        guard cover != .note, let url, url.isFileURL,
              pipeline.cachedImage(for: url, size: Self.coverBucket) == nil else { return }
        readFileCover(url, for: id, pipeline: pipeline)
    }

    /// A file cover, read off the main thread and handed to the slot once the
    /// pill shows its post.
    private func readFileCover(_ url: URL, for id: PostID, pipeline: ImagePipeline) {
        coverTask = Task { [weak self] in
            let image = await Task.detached(priority: .userInitiated) {
                UIImage(contentsOfFile: url.path)?.preparingForDisplay()
            }.value
            guard let image else { return }
            pipeline.store(image, for: url)
            guard let self, self.postID == id else { return }
            // Onto the NEW post's content: mid-blur, the old cover is still
            // what the live view draws.
            self.contentTransition.afterSwap { [weak self] in
                guard let self, self.postID == id else { return }
                self.coverSlot.apply(image)
            }
        }
    }

    /// Turns the cover like a record while the post's media plays, and stops
    /// it where it is when it does not.
    func setSpinning(_ spinning: Bool) {
        coverView.layer.setRecordSpinning(spinning)
    }

    private func resetSpin() {
        coverView.layer.removeAllAnimations()
        coverView.layer.speed = 1
        coverView.layer.timeOffset = 0
        coverView.layer.beginTime = 0
    }

    #if DEBUG
    /// The picture the cover draws now.
    var debugCoverImage: UIImage? { coverView.image }
    #endif

    /// The bucket a remote cover is decoded at: `SnapSoundFace.coverBucket`,
    /// shared with the sound bubble (#894, #2380).
    static let coverBucket = SnapSoundFace.coverBucket

    /// A white note on the cover's own dark ground: `SnapSoundFace.noteImage`.
    static var noteImage: UIImage { SnapSoundFace.noteImage }

}
