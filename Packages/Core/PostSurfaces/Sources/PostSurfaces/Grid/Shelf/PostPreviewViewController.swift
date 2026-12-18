import CoreModels
import CoreNavigation
import DesignSystem
import EmoteKit
import LaunchArguments
import MediaCore
import MediaPlayback
import MediaUI
import PostGrid
import ThreadKit
import Transitions
import UIKit
import VoiceKitUI

/// What a long press on a For You row lifts: the post, bigger — the native
/// context-menu PREVIEW, the way a long press on a conversation in Messages
/// lifts the thread (`ConversationListViewController`'s `previewProvider`).
///
/// ```
///   ┌──────────────────────┐
///   │                      │   the post's picture at its own shape
///   │                      │   (held between 2:3 and 16:9), or the
///   │  Ana                 │   words on the card for a text post;
///   │  two lines of …      │   its author and caption over the foot
///   └──────────────────────┘
///   ┌──────────────────────┐
///   │ Open                 │   the menu (`PostShelfSection`)
///   │ View Profile         │
///   └──────────────────────┘
/// ```
///
/// A card's preview is its post; a friend's is the post a tap on their face
/// opens first, so the preview answers "what would I see" in both rows.
///
/// ⚠️ THE CLIP, PLAYING (the owner, 2026-10-17, #1318) — over its cover. The
/// tile under the lift is already playing this post from the shared pool, and
/// the preview JOINS that playback as one more surface
/// (`VideoPlaybackController.attachSurface(_:to:scope:)`): under the default
/// sample-buffer backing a second surface is an insertion, so the tile keeps
/// playing and simply carries on when the preview closes — the card the
/// flight takes off from if the preview is committed. A tile that was not
/// playing gets a playback of the preview's own, returned when it closes.
/// Without a pool (or for a photograph) the cover is the preview.
///
/// ⚠️ A PICTURE'S AUTHOR IS THE CARD'S BAND (#1498, the owner 2026-10-20):
/// over the media's foot, the card's own `PostAuthorBandView` at card size —
/// the 40 pt disc, the name over `@handle · date` — with the likes at its
/// trailing end, and the caption's two lines above it. It replaced the small
/// author line of the card's overlay, which said who but not when or how
/// liked. White words over a scrim and soft shadows, as on a card's media.
///
/// ⚠️ A TEXT POST'S PREVIEW IS ITS POST SCREEN, IN SMALL (#1498, the owner
/// 2026-10-20): the same author band, the caption, then its most popular
/// comments in the post screen's own rows (`CommentRowView`) — as many as
/// fit, never one cut in half; read-only, no composer. No comments: the
/// caption alone. Measured when it is made, so UIKit sizes the lift to it.
///
/// The caption is an `EmoteLabel` either way, so its emotes animate here too.
@MainActor
final public class PostPreviewViewController: UIViewController {
    public let post: GalleryPost
    private let imagePipeline: ImagePipeline
    private let videoPlayback: VideoPlaybackController?
    private let imageView = UIImageView()
    /// The clip, over the cover, once its first frame is in.
    private let videoView = VideoRenderView()
    /// Whether the preview runs a playback of its OWN (the tile had none to
    /// join), which it must hand back.
    private var ownsPlayback = false
    private var playTask: Task<Void, Never>?
    /// The cover on the media slot (#1505): the tile's picture is usually in
    /// memory and drawn at once; a late one wears the bone, then dissolves in.
    private lazy var cover = CoverSlot(view: imageView, size: .full)

    /// The shapes a picture previews between: a portrait clip is held at 2:3
    /// (a 9:16 frame would be taller than the space above the menu), a
    /// panorama at 16:9.
    static let aspectRange: ClosedRange<Double> = (2.0 / 3.0)...(16.0 / 9.0)

    /// The size UIKit is asked for at `width` — a hint it fits to the screen.
    static func preferredSize(for post: GalleryPost, width: CGFloat) -> CGSize {
        guard post.kind != .text else {
            // Words: a card a little wider than tall, room for the caption's
            // seven lines and the author under them.
            return CGSize(width: width, height: (width * 0.8).rounded())
        }
        let aspect = min(max(post.aspectRatio, aspectRange.lowerBound), aspectRange.upperBound)
        return CGSize(width: width, height: (width / aspect).rounded())
    }

    /// - Parameter comments: a text post's top comments, most popular first
    ///   (the post screen's first page, prefetched) — the preview shows the
    ///   top-level ones that fit. Ignored for a picture.
    public init(
        post: GalleryPost, imagePipeline: ImagePipeline, width: CGFloat,
        videoPlayback: VideoPlaybackController? = nil, comments: [CommentEntry] = [],
        authorContext: AuthorContextLine = .handle
    ) {
        self.post = post
        self.authorContext = authorContext
        self.imagePipeline = imagePipeline
        self.videoPlayback = videoPlayback
        super.init(nibName: nil, bundle: nil)
        if post.kind == .text {
            textCard = TextCardPreview(
                post: post, comments: comments, width: width, imagePipeline: imagePipeline, authorContext: authorContext
            )
            preferredContentSize = textCard?.size ?? Self.preferredSize(for: post, width: width)
        } else {
            preferredContentSize = Self.preferredSize(for: post, width: width)
        }
    }

    /// A text post's preview — see the note on this type.
    private var textCard: TextCardPreview?
    /// The line under the author's name as the card that lifted knew it
    /// (#3036): the band in small says what the card's does.
    private let authorContext: AuthorContextLine

    @available(*, unavailable)
    required public init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override public func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        startClip()
    }

    override public func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        cover.reset()
        stopClip()
    }

    /// Joins the tile's playback of this post, or starts one of its own.
    private func startClip() {
        guard let videoPlayback, post.kind != .text, let url = post.videoURL else { return }
        if videoPlayback.attachSurface(videoView, to: url, scope: post.id.rawValue) { return }
        ownsPlayback = true
        let view = videoView
        let scope = post.id.rawValue
        playTask = Task { @MainActor in
            await videoPlayback.play(url, in: view, scope: scope)
        }
    }

    /// Leaves the playback as it found it: a joined surface detaches (the
    /// tile carries on), an own playback is stopped and its loan returned.
    private func stopClip() {
        playTask?.cancel()
        playTask = nil
        guard let videoPlayback else { return }
        if ownsPlayback {
            ownsPlayback = false
            videoPlayback.stop(videoView)
        } else {
            videoPlayback.detachSurface(videoView, reason: "preview closed")
        }
    }

    override public func viewDidLoad() {
        super.viewDidLoad()
        // ⚠️ THE LIFT IS DRAWN THROUGH A PORTAL (#1564): UIKit keeps this view
        // in a container at alpha 0, so every emote in it read as unseen and
        // stayed a blank square. Its emotes are on show while it is.
        EmoteVisibility.treatAsOnShow(view)
        let isText = post.kind == .text
        view.backgroundColor = isText
            ? PostGridListRowCell.cardFillColor
            : PostGridTileCell.fillColor(for: post)
        view.clipsToBounds = true
        imageView.contentMode = .scaleAspectFill
        imageView.clipsToBounds = true
        imageView.pin(to: view)
        if videoPlayback != nil, !isText, post.videoURL != nil {
            videoView.isUserInteractionEnabled = false
            videoView.pin(to: view)
        }
        if let textCard {
            textCard.install(in: view)
        } else if isText {
            let overlay = PostCardCaptionOverlay(post: post, placement: .onCard, imagePipeline: imagePipeline)
            overlay.pin(to: view)
        } else {
            installMediaFoot()
        }

        guard !isText, let url = post.thumbnailURL else { return }
        cover.load(url, pipeline: imagePipeline, item: post.id)
    }

    // MARK: - A picture's foot (#1498)

    /// The scrim under the words: clear at its top, dark at the foot.
    private let footScrim = PreviewFootScrimView()
    /// The caption's two lines, white, over the scrim.
    private let captionLabel = EmoteLabel()
    /// The card's author band, at card size.
    private let band = PostAuthorBandView()
    /// The likes, closing the band's line.
    private let likes = PostLikeReadoutView(ground: .media, font: PostPreviewViewController.likeFont)

    /// Between the foot's words and the preview's edges.
    static let footInset: CGFloat = 16
    /// Between the caption and the band under it.
    static let captionToBand: CGFloat = 10
    /// The likes' type: the band's handle line, a step up.
    static let likeFont = UIFont.scaledFont(forTextStyle: .subheadline, weight: .semibold)

    private func installMediaFoot() {
        footScrim.isUserInteractionEnabled = false
        view.addSubview(footScrim)

        captionLabel.font = .scaledFont(forTextStyle: .footnote, weight: .medium)
        captionLabel.textColor = .white
        captionLabel.textEntityStyle = .emphasis
        captionLabel.numberOfLines = PostCardCaptionOverlay.mediaCaptionLines
        captionLabel.lineBreakMode = .byTruncatingTail
        captionLabel.text = post.caption
        captionLabel.isHidden = post.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        view.addSubview(captionLabel)

        // The card's band, drawn in the dark style over the picture: its
        // `.label` / `.secondaryLabel` ink reads white on the scrim.
        band.overrideUserInterfaceStyle = .dark
        band.configure(
            with: PostAuthorBandView.Model(post: post).withContextLine(authorContext), imagePipeline: imagePipeline
        )
        band.isUserInteractionEnabled = false
        view.addSubview(band)

        likes.setCount(post.reactionCount)
        likes.isUserInteractionEnabled = false
        view.addSubview(likes)

        for ink in [captionLabel, band, likes] as [UIView] {
            ink.layer.shadowColor = UIColor.black.cgColor
            ink.layer.shadowOpacity = 0.45
            ink.layer.shadowRadius = 3
            ink.layer.shadowOffset = .zero
        }
    }

    override public func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        guard band.superview != nil else { return }
        let bounds = view.bounds
        let inset = Self.footInset
        let bandHeight = PostAuthorBandView.height(showsIdentity: true)
        let likeSize = likes.isHidden ? .zero : likes.fittedSize
        likes.frame = CGRect(
            x: bounds.maxX - inset - likeSize.width,
            y: bounds.maxY - inset - bandHeight / 2 - likeSize.height / 2,
            width: likeSize.width, height: likeSize.height
        )
        let bandTrailing = likes.isHidden ? bounds.maxX - inset : likes.frame.minX - 8
        band.frame = CGRect(x: inset, y: bounds.maxY - inset - bandHeight,
                            width: max(0, bandTrailing - inset), height: bandHeight)
        let captionWidth = max(0, bounds.width - 2 * inset)
        let captionHeight = captionLabel.isHidden ? 0
            : captionLabel.sizeThatFits(CGSize(width: captionWidth, height: .greatestFiniteMagnitude)).height
        captionLabel.frame = CGRect(
            x: inset, y: band.frame.minY - Self.captionToBand - captionHeight,
            width: captionWidth, height: captionHeight
        )
        // From a little above the words to the foot.
        let top = (captionLabel.isHidden ? band.frame.minY : captionLabel.frame.minY) - 40
        footScrim.frame = CGRect(x: 0, y: max(0, top), width: bounds.width, height: bounds.maxY - max(0, top))
    }

    #if DEBUG
    /// A text post's preview, for a test (#1498).
    var debugTextCard: TextCardPreview? { textCard }
    /// The foot's pieces, for a test (#1498).
    var debugBand: PostAuthorBandView { band }
    public var debugLikes: PostLikeReadoutView { likes }
    var debugCaption: UILabel { captionLabel }
    var debugShowsCover: Bool { imageView.image != nil }
    /// The clip's surface and whether the preview owns its playback (#1318).
    var debugVideoView: VideoRenderView { videoView }
    public var debugOwnsPlayback: Bool { ownsPlayback }
    #endif
}

/// The preview's foot scrim (#1498): clear at its top, 55 % black at the foot.
private final class PreviewFootScrimView: UIView {
    override class var layerClass: AnyClass { CAGradientLayer.self }

    override init(frame: CGRect) {
        super.init(frame: frame)
        guard let gradient = layer as? CAGradientLayer else { return }
        gradient.colors = [UIColor.black.withAlphaComponent(0).cgColor, UIColor.black.withAlphaComponent(0.55).cgColor]
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }
}

/// A text post's preview (#1498): the author band, the caption, then the top
/// comments that fit — laid out by frames, measured once at `width`.
@MainActor
final class TextCardPreview {
    /// Between the words and the card's edges.
    static let inset: CGFloat = 16
    /// Between the band and the caption, and the caption and the rule.
    static let gap: CGFloat = 12
    /// The caption's lines at most: the post screen shows it whole, a lift
    /// shows enough to read.
    static let captionLines = 8
    /// The tallest the lift is, as a share of its width — room for the menu
    /// under it on any phone.
    static let maxHeightShare: CGFloat = 1.35
    /// Between two comments.
    static let rowSpacing: CGFloat = 8
    /// The caption's type: the post screen's body.
    static let captionFont = UIFont.scaledFont(forTextStyle: .body, weight: .regular)

    let band = PostAuthorBandView()
    let likes = PostLikeReadoutView(ground: .card, font: PostPreviewViewController.likeFont)
    let caption = EmoteLabel()
    /// A voice post's caption (#2208, behind `-voice-posts`): the shared
    /// voice component, full size, under the band — the caption's words under
    /// it. Bound to the post's voice, so a voice playing on the card shows
    /// here where it is. Framed at the lift's inner width, the neutral panel
    /// spans it (#2241).
    let voice = VoicePostCaptionView()
    /// A showcase's card (#2216, behind `-channels`): the shared embed card,
    /// full size, under the author's words. Display only — UIKit's preview
    /// takes no touches; Join is the card's, on the list and the post page.
    let embed = PostEmbedView()
    let rule = UIView()
    /// The comments shown — those that fit, in order.
    private(set) var rows: [CommentRowView] = []
    /// Where each piece sits.
    private var frames: [UIView: CGRect] = [:]
    /// The card's measured size.
    private(set) var size: CGSize = .zero

    init(
        post: GalleryPost, comments: [CommentEntry], width: CGFloat, imagePipeline: ImagePipeline,
        showsVoice: Bool = VoicePosts.areDrawn, voiceHub: VoicePlaybackHub? = nil,
        showsEmbed: Bool = PostEmbeds.areDrawn, authorContext: AuthorContextLine = .handle
    ) {
        let inset = Self.inset
        let inner = max(0, width - 2 * inset)
        var y = inset

        // The line under the author's name, as the card says it (#3036).
        band.configure(
            with: PostAuthorBandView.Model(post: post).withContextLine(authorContext), imagePipeline: imagePipeline
        )
        band.isUserInteractionEnabled = false
        likes.setCount(post.reactionCount)
        let bandHeight = PostAuthorBandView.height(showsIdentity: true)
        let likeSize = likes.fittedSize
        frames[likes] = CGRect(x: width - inset - likeSize.width, y: y + (bandHeight - likeSize.height) / 2,
                               width: likeSize.width, height: likeSize.height)
        let bandTrailing = likes.isHidden ? width - inset : width - inset - likeSize.width - 8
        frames[band] = CGRect(x: inset, y: y, width: max(0, bandTrailing - inset), height: bandHeight)
        y += bandHeight + Self.gap

        // A showcase's card outranks a voice (#2216), as on the list's card.
        let embedSize = Self.embedSize(for: post, showsEmbed: showsEmbed)
        if embedSize == nil, let size = Self.voiceSize(for: post, showsVoice: showsVoice), let spoken = post.voice {
            if let voiceHub { voice.hub = voiceHub }
            voice.show(
                postID: post.id.rawValue, url: spoken.url, duration: spoken.duration, levels: spoken.waveform,
                author: post.authorName, size: size
            )
            let voiceHeight = ceil(voice.systemLayoutSizeFitting(
                CGSize(width: inner, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height)
            frames[voice] = CGRect(x: inset, y: y, width: inner, height: voiceHeight)
            y += voiceHeight + (post.caption.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? 0 : Self.gap)
        }

        caption.font = Self.captionFont
        caption.textColor = .label
        caption.textEntityStyle = .link
        caption.numberOfLines = Self.captionLines
        caption.lineBreakMode = .byTruncatingTail
        caption.text = post.caption
        let captionHeight = ceil(caption.sizeThatFits(CGSize(width: inner, height: .greatestFiniteMagnitude)).height)
        frames[caption] = CGRect(x: inset, y: y, width: inner, height: captionHeight)
        y += captionHeight

        if let embedSize, let shown = post.embed {
            embed.show(shown, size: embedSize, pipeline: imagePipeline)
            embed.isUserInteractionEnabled = false
            let top = captionHeight > 0 ? y + Self.gap : y
            let embedHeight = ceil(embed.systemLayoutSizeFitting(
                CGSize(width: inner, height: UIView.layoutFittingCompressedSize.height),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height)
            frames[embed] = CGRect(x: inset, y: top, width: inner, height: embedHeight)
            y = top + embedHeight
        }

        let maxHeight = (width * Self.maxHeightShare).rounded()
        let now = Date()
        let topLevel = comments.map { CommentDisplayModel(entry: $0, now: now) }.filter { !$0.isReply }
        if !topLevel.isEmpty {
            rule.backgroundColor = .separator
            let ruleY = y + Self.gap
            var rowY = ruleY + 1 + Self.gap / 2
            for model in topLevel {
                let row = CommentRowView(installsContextMenu: false)
                // A voice comment's voice (#2309) drawn at rest: a preview
                // plays nothing.
                row.bindsVoicePlayback = false
                row.configure(with: model, imagePipeline: imagePipeline)
                row.isUserInteractionEnabled = false
                let height = ceil(row.systemLayoutSizeFitting(
                    CGSize(width: inner, height: UIView.layoutFittingCompressedSize.height),
                    withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
                ).height)
                // Never one cut in half: a row that does not fit ends the list.
                guard rowY + height + inset <= maxHeight else { break }
                frames[row] = CGRect(x: inset, y: rowY, width: inner, height: height)
                rows.append(row)
                rowY += height + Self.rowSpacing
            }
            if !rows.isEmpty {
                frames[rule] = CGRect(x: inset, y: ruleY, width: inner, height: 0.5)
                y = rowY - Self.rowSpacing
            }
        }
        size = CGSize(width: width, height: min(maxHeight, ceil(y + inset)))
    }

    /// The size a lift gives a voice post's caption: full, for a text post
    /// that speaks with the switch on (#2208). Pure.
    static func voiceSize(for post: GalleryPost, showsVoice: Bool) -> VoicePostDisplay.Size? {
        showsVoice && post.kind == .text && post.voice != nil ? .full : nil
    }

    /// The size a lift gives a showcase's embed: full, under the words, for
    /// a text post with one and the switch on (#2216). Pure.
    static func embedSize(for post: GalleryPost, showsEmbed: Bool) -> PostEmbeds.Size? {
        post.kind == .text && PostEmbeds.shown(post.embed, drawn: showsEmbed) != nil ? .full : nil
    }

    /// Puts every piece in `view`, at its measured frame.
    func install(in view: UIView) {
        var head: [UIView] = voice.isHidden ? [band, likes, caption] : [band, likes, voice, caption]
        if !embed.isHidden { head.append(embed) }
        let tail: [UIView] = rows.isEmpty ? [] : [rule]
        for piece in head + tail + rows {
            piece.translatesAutoresizingMaskIntoConstraints = true
            piece.frame = frames[piece] ?? .zero
            view.addSubview(piece)
        }
    }
}

/// A committed lift, captured AS UIKit COMMITS IT (#1543): where the flight
/// that opens its post takes off.
///
/// ⚠️ CAPTURED, NEVER LOOKED UP LATER. Measured 2026-10-22 on iOS 27: a `.pop`
/// commit runs the animator's completion BEFORE the run loop's next turn, the
/// one the post opens on. A lift looked up when the flight asked for its
/// origin was already gone, and the flight left from the tile.
///
/// ⚠️ AND NEVER THE PREVIEW CONTROLLER'S OWN VIEW. UIKit keeps it in a
/// container at alpha 0, at (0, 0) on one lift and (-402, 0) on the next, and
/// draws it through a portal in the context menu's platter, which a later
/// sibling of that container holds — at (16, 78) for the same lift. The
/// platter is the first view of the lift's own size in the containers added
/// after the lift's (or of its shape, shrunk — `drawing(of:in:)`);
/// nothing private is named.
///
/// ⚠️ AND IT STAYS ON SCREEN UNTIL THE CARD IS. Opening the feed costs about
/// 250 ms before the flight's first frame (`-zoom-profile`: the screen's
/// build, then ~80 ms before the first commit), and UIKit's fade of the lift
/// is over in ~115 ms: filmed at 60 fps, three frames showed neither. A tap
/// on a tile hides that cost behind the tile; here a still of the lift holds
/// its place over everything until the flight conceals its source — once
/// the card is drawing (`ZoomAnimator`'s first-frame handoff) — or the
/// capture expires.
@MainActor
final public class PreviewLaunch {
    /// How long the capture answers: the flight's departure asks within a
    /// frame or two of the commit; a close, much later, must land on the tile.
    static public let lifetime: CFTimeInterval = 1
    /// The lift's rounding, on a continuous curve: UIKit draws it, and names
    /// it nowhere. Measured 2026-10-22 on iOS 27 (a text card's lift at 3x):
    /// the edge goes straight ~33 pt from the corner, 1.53 × 22.
    static public let cornerRadius: CGFloat = 22

    /// The last lift committed, for a surface that opens the post without
    /// being handed it — a window opening out of it (`TextRevealInstaller`).
    private static weak var latest: PreviewLaunch?

    /// The lift `postID` was committed from, while its capture answers.
    static public func pending(for postID: PostID, now: CFTimeInterval = CACurrentMediaTime()) -> PreviewLaunch? {
        guard let latest, latest.postID == postID, now < latest.expiry else { return nil }
        return latest
    }

    public let postID: PostID
    /// Whether the post is words, which a window shows in place.
    private let isText: Bool
    private let frameInWindow: CGRect
    private weak var window: UIWindow?
    private weak var lift: UIView?
    private weak var drawing: UIView?
    /// The still holding the lift's place — see the note on this type.
    private var hold: UIView?
    private let expiry: CFTimeInterval

    /// Nil when the lift is not on screen, or UIKit's drawing of it cannot be
    /// found — the tile is then the honest origin.
    init?(_ preview: PostPreviewViewController, now: CFTimeInterval = CACurrentMediaTime()) {
        guard let lift = preview.viewIfLoaded, let window = lift.window,
              let found = Self.drawing(of: lift, in: window) else {
            #if DEBUG
            Self.logMiss(preview)
            #endif
            return nil
        }
        #if DEBUG
        // `-preview-launch-miss`: the card's path, to film it.
        if LaunchArgument.previewLaunchMiss.isPassed() { return nil }
        #endif
        let drawing = found.view
        postID = preview.post.id
        isText = preview.post.kind == .text
        frameInWindow = drawing.convert(drawing.bounds, to: window)
        #if DEBUG
        if Self.logs { print("[preview-launch] capture (\(found.match)) at \(frameInWindow), lift \(lift.bounds.size)") }
        #endif
        self.window = window
        self.lift = lift
        self.drawing = drawing
        expiry = now + Self.lifetime
        // The lift's own view: the platter's portal snapshots blank.
        if let still = lift.snapshotView(afterScreenUpdates: true) {
            still.frame = frameInWindow
            still.isUserInteractionEnabled = false
            window.addSubview(still)
            hold = still
            // A post that never opens must not leave the still behind — one
            // a window opened from (`takeStill`) is its own.
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.lifetime) { [weak still, weak window] in
                if let still, still.superview === window { still.removeFromSuperview() }
            }
        }
        Self.latest = self
    }

    /// The commit of a tap on a lift (#1543): the post opens out of it when
    /// UIKit's drawing of it is found, and otherwise goes back into its card
    /// and opens from there — on the run loop's next turn either way. The
    /// host keeps what this answers, for the menu's dismissal and the
    /// flight's origin. `postID` nil takes the lift whatever its post (a
    /// friend's face lifts their latest).
    ///
    /// ⚠️ NEVER ON THE ANIMATOR'S COMPLETION (#1888): filmed on a device,
    /// the lift was back in its card at once, then the page stood at rest
    /// ~0.9 s before the open. The card's path waited on UIKit's completion,
    /// which came 1055 ms after the commit (simulator, `-preview-launch-log`).
    static public func commit(
        _ animator: UIContextMenuInteractionCommitAnimating, opening postID: PostID?,
        open: @escaping @MainActor () -> Void
    ) -> PreviewLaunch? {
        let preview = animator.previewViewController as? PostPreviewViewController
        // ⚠️ NOT FOR WORDS (#3019): a text post opens with the stack's own
        // push, which leaves from nothing, so the lift goes back into its card
        // as UIKit takes it and no still holds its place over the push.
        let launch = preview.flatMap {
            $0.post.kind != .text && (postID == nil || $0.post.id == postID) ? PreviewLaunch($0) : nil
        }
        animator.preferredCommitStyle = .dismiss
        #if DEBUG
        if logs, launch == nil {
            let committed = CACurrentMediaTime()
            animator.addCompletion { print(String(format: "[preview-launch] card's path: UIKit's completion at +%.0f ms", (CACurrentMediaTime() - committed) * 1000)) }
        }
        #endif
        DispatchQueue.main.async { open() }
        return launch
    }

    /// Where the lift was, in `space` — nil once the capture has expired.
    public func frame(in space: UICoordinateSpace, now: CFTimeInterval = CACurrentMediaTime()) -> CGRect? {
        guard now < expiry, let window else { return nil }
        return window.convert(frameInWindow, to: space)
    }

    /// Where the menu's dismissal takes the lift: where it already is, so it
    /// fades out IN PLACE under the flight leaving from it.
    ///
    /// ⚠️ Measured 2026-10-22 (iOS 27, 30 fps film): with the tile as the
    /// target — and with `.pop`, which follows the same target — UIKit carried
    /// the lift back into its card, and the card stood there for four frames
    /// before the flight jumped up to the lift's place. A collection view's
    /// nil target means the cell, so the target is a clear view of the lift's
    /// size, centred on it.
    public func dismissalTarget(now: CFTimeInterval = CACurrentMediaTime()) -> UITargetedPreview? {
        guard now < expiry, let window else { return nil }
        let blank = UIView(frame: CGRect(origin: .zero, size: frameInWindow.size))
        let parameters = UIPreviewParameters()
        parameters.backgroundColor = .clear
        return UITargetedPreview(
            view: blank, parameters: parameters,
            target: UIPreviewTarget(container: window, center: CGPoint(x: frameInWindow.midX, y: frameInWindow.midY))
        )
    }

    /// The window a post opens through, leaving from this lift: its frame,
    /// its corner, and its still as what the window starts as — handed over,
    /// so it goes on holding the lift's place inside the opening.
    public func revealLaunch(now: CFTimeInterval = CACurrentMediaTime()) -> RevealLaunch? {
        guard now < expiry, window != nil else { return nil }
        return RevealLaunch(
            frame: { [weak self] space in self?.frame(in: space) },
            cornerRadius: Self.cornerRadius,
            pageFit: isText ? .clipped : .covering,
            makeStandIn: { [weak self] in self?.takeStill() }
        )
    }

    /// The still, taken out of the window for the window opening from it.
    private func takeStill() -> UIView? {
        guard let hold, let window else { return nil }
        self.hold = nil
        // The page's own ground (`SnapFeedViewController.resolvedGround`), at
        // a text page's level: the window it is drawn in is on the base one.
        let ground: UIColor = isText ? ScreenGroundRule.current.color(.systemBackground, on: .content) : .black
        return LiftStandInView(still: hold, at: frameInWindow, in: window, ground: ground)
    }

    /// Hides the lift wherever it is drawn: the card flying out of it is the
    /// lift now, and UIKit's own fade of it must not draw over the card.
    public func conceal() {
        lift?.alpha = 0
        drawing?.alpha = 0
        hold?.removeFromSuperview()
        hold = nil
    }

    #if DEBUG
    /// Whether the still is holding the lift's place.
    var debugIsHolding: Bool { hold?.window != nil }
    #endif

    #if DEBUG
    static let logs = LaunchArgument.previewLaunchLog.isPassed()

    /// `-preview-launch-log` (#1888): why no capture — no window, or no
    /// view of the lift's size after its container (with the sizes met).
    private static func logMiss(_ preview: PostPreviewViewController) {
        guard logs else { return }
        guard let lift = preview.viewIfLoaded else { return print("[preview-launch] miss: no view") }
        guard let window = lift.window else { return print("[preview-launch] miss: no window") }
        let held = window.subviews.firstIndex { lift.isDescendant(of: $0) }
        var lines: [String] = ["[preview-launch] miss: lift \(lift.bounds.size) held at \(held.map(String.init) ?? "nil") of \(window.subviews.count)"]
        func walk(_ view: UIView, depth: Int) {
            guard depth < 6 else { return }
            lines.append(String(repeating: "  ", count: depth)
                + "\(type(of: view)) \(view.bounds.size) alpha \(view.alpha) hidden \(view.isHidden)")
            view.subviews.forEach { walk($0, depth: depth + 1) }
        }
        for (index, view) in window.subviews.enumerated() where index >= (held ?? 0) { walk(view, depth: 1) }
        print(lines.joined(separator: "\n"))
    }
    #endif

    /// How UIKit's drawing of a lift was told apart (`drawing(of:in:)`).
    enum Match: Equatable {
        /// At the lift's own size, after the lift's container.
        case exact
        /// At the lift's shape but smaller: a platter UIKit shrank to fit
        /// the menu.
        case scaled
    }

    /// The view UIKit draws `lift` in, and how it was told apart.
    ///
    /// ⚠️ NOT ONLY AT THE LIFT'S EXACT SIZE (#1888): on a device (iOS
    /// 27.0.1, filmed 2026-10-29) a Following card's lift took the card's
    /// path where the simulator finds its drawing; why is not known yet
    /// (`-preview-launch-log` prints it). Breadth first, the platter before
    /// a piece inside it, and only after the lift's container: its own size,
    /// then its shape at a smaller size. Nothing private is named.
    ///
    /// ⚠️ NEVER THE SCENE'S OTHER WINDOWS: tried, a view of the lift's shape
    /// elsewhere was taken for it — a wrong origin is worse than the card.
    static func drawing(of lift: UIView, in window: UIWindow) -> (view: UIView, match: Match)? {
        let size = lift.bounds.size
        guard size.width > 0, size.height > 0,
              let held = window.subviews.firstIndex(where: { lift.isDescendant(of: $0) })
        else { return nil }
        let after = Array(window.subviews[(held + 1)...])
        if let view = firstDrawn(in: after, where: { isSized($0, as: size) }) { return (view, .exact) }
        if let view = firstDrawn(in: after, where: { isShaped($0, as: size) }) { return (view, .scaled) }
        return nil
    }

    private static func firstDrawn(in roots: [UIView], where matches: (UIView) -> Bool) -> UIView? {
        var queue = roots[...]
        while let view = queue.popFirst() {
            if !view.isHidden, view.alpha > 0.01, matches(view) { return view }
            queue.append(contentsOf: view.subviews)
        }
        return nil
    }

    private static func isSized(_ view: UIView, as size: CGSize) -> Bool {
        abs(view.bounds.width - size.width) < 0.5 && abs(view.bounds.height - size.height) < 0.5
    }

    /// The lift's proportions within a point, at 40 to 100 % of its width:
    /// never a container wider than the lift, never a small icon.
    private static func isShaped(_ view: UIView, as size: CGSize) -> Bool {
        let scale = view.bounds.width / size.width
        guard scale >= 0.4, scale <= 1 else { return false }
        return abs(view.bounds.height - size.height * scale) < 1
    }
}

/// The lift's still as a window's stand-in (#1543): it stays WHERE THE LIFT
/// WAS while the window grows around it on the page's ground, clipped to
/// the window's corner, and the page fades in over it.
///
/// ⚠️ On the page's ground, not clear: a clear window showed the list
/// through it for ~0.4 s, the lift sitting still on top, until the page's
/// fade-in — nothing seemed to open (filmed 2026-10-22).
///
/// ⚠️ Never the still itself: a reveal sets its stand-in's frame to the
/// window's, and a snapshot stretches to its frame — the lift's words
/// swelled with the window (filmed 2026-10-22).
@MainActor
final class LiftStandInView: UIView, RevealStandInShaping {
    private let still: UIView
    private let stillFrame: CGRect
    private weak var space: UIWindow?

    init(still: UIView, at frame: CGRect, in window: UIWindow, ground: UIColor) {
        self.still = still
        stillFrame = frame
        space = window
        super.init(frame: frame)
        backgroundColor = ground
        clipsToBounds = true
        layer.cornerCurve = .continuous
        isUserInteractionEnabled = false
        still.removeFromSuperview()
        addSubview(still)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layoutSubviews() {
        super.layoutSubviews()
        // In the window's space, where the lift was; this view's own origin
        // when it is not in one yet.
        guard let space, window != nil else {
            still.frame = CGRect(origin: .zero, size: stillFrame.size)
            return
        }
        still.frame = convert(stillFrame, from: space)
    }

    func setCornerRadius(_ radius: CGFloat) { layer.cornerRadius = radius }

    func setContentOpacity(_ alpha: CGFloat) { still.alpha = alpha }
}
