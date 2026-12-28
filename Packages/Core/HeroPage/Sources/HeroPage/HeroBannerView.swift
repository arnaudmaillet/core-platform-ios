import DesignSystem
import MediaCore
import MediaPlayback
import MediaUI
import UIKit

/// The picture behind a hero header's identity block. It runs from the
/// absolute top of the screen (under the status bar and the transparent
/// navigation bar) to a little below the avatar; the header lays its content
/// on top of it.
///
/// Over the picture:
/// - the page's tone, climbing it from above the name to its foot
///   (`PageFadeView`): the picture melts into the page with no edge to see,
///   and the type on it stands on enough page to wear the page's ink;
/// - a subtle top scrim, so the status bar and navigation title survive a
///   bright sky.
///
/// `mediaContainer` holds the still, fed through `ImagePipeline`, and over it
/// a video banner's loop.
public final class HeroBannerView: UIView {
    private let mediaContainer = UIView()
    private let picture = HeroBannerPictureView()
    /// Over the media (and a loading bone), in this view's coordinates.
    private let pageFade = PageFadeView()
    private let topScrim = CAGradientLayer()
    /// How far down the top scrim reaches — the chrome's own height, set by
    /// the header (`chromeTopInset`).
    ///
    /// ⚠️ NOT A FIXED 160pt: the name can start a few points under the chrome
    /// (a place), and a longer scrim lays a sliver of black veil over it.
    public var topScrimHeight: CGFloat = 160 {
        didSet { if topScrimHeight != oldValue { setNeedsLayout() } }
    }

    private let imagePipeline: ImagePipeline
    /// THE banner contract (#1752) is the media's (`MediaSlot`, #1505), at a
    /// banner's size: a picture in memory draws in the configure pass; else
    /// nothing for `skeletonDelay`, then the skeleton (held at least
    /// `skeletonMinimum`), then the picture dissolved in. A failure shows the
    /// neutral backdrop, no bone. One bone for the profile's redaction and
    /// for the picture's load (`setRedacted`), so a first load hands over
    /// without a second flash. The banner keeps only what is a banner's: the
    /// focal cut, the fade, the video.
    private let slot: MediaSlot
    /// The ladder the picture arrives on.
    public var ladder: LoadingLadder { slot.ladder }
    /// The shimmer sheet in the media slot, under the fade — which melts it
    /// into the page exactly as it does real media, so the loading banner and
    /// the loaded one share every seam.
    private let bone = SkeletonBoneView(rounding: .fixed(0))
    private var currentImageURL: URL?
    /// Whether the picture has stopped changing: drawn, absent, or failed —
    /// anything but a fetch still on its way. The screen holds its push on it
    /// (`ProfileViewController.isSettledForPresentation`), so the shape and
    /// the picture a viewer first sees are the ones that stay.
    public private(set) var isPictureSettled = true
    /// Fires when `isPictureSettled` becomes true after a fetch.
    public var onPictureSettled: (() -> Void)?

    public init(imagePipeline: ImagePipeline, clock: LoadingLadder.Clock = .system) {
        self.imagePipeline = imagePipeline
        slot = MediaSlot(size: .full, bone: bone, clock: clock)
        super.init(frame: .zero)
        clipsToBounds = true
        // Neutral backdrop while media loads (or when the profile has none):
        // the fade melts it into the page, so "no banner" degrades quietly.
        // The media ground (#1771): the bone's own grey, so a banner reads
        // the same loading, missing or failed.
        backgroundColor = Surface.mediaGround

        mediaContainer.pin(to: self)
        bone.pin(to: mediaContainer)
        // The picture reaches ABOVE the banner by the most the parallax can
        // carry it down, so lagging behind the content never uncovers the
        // banner's floor at the top — see `setTravelled`.
        picture.pictureOutset.top = Self.parallaxReserve
        picture.pin(to: mediaContainer)
        // The video banner's loop (#944), over the still. Clear until its
        // first frame, so the still shows through rather than black.
        video.paintsOpaqueGround = false
        video.videoGravity = .resizeAspectFill
        video.isUserInteractionEnabled = false
        video.isHidden = true
        mediaContainer.addSubview(video)
        video.pin(to: mediaContainer)
        pageFade.tone = HeroPageGround.color
        pageFade.pin(to: self)

        topScrim.locations = [0, 1]
        topScrim.colors = [
            UIColor.black.withAlphaComponent(0.35).cgColor,
            UIColor.black.withAlphaComponent(0).cgColor
        ]
        layer.addSublayer(topScrim)

        ladder.setView(picture, for: .content)
        beginItem(nil)
        applyDressing()
    }

    @available(*, unavailable)
    public required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: - The video banner (#944)

    private let video = VideoRenderView()
    /// The banner's loop, nil for a still banner.
    public private(set) var videoURL: URL?
    public private(set) var isVideoPlaying = false

    /// Names the banner's loop — or none. A new one stops the old.
    public func setVideoURL(_ url: URL?, pool: VideoPlaybackController?) {
        guard url != videoURL else { return }
        setVideoPlaying(false, pool: pool)
        videoURL = url
    }

    /// Plays the loop over the still — muted, on the shared pool — or stops
    /// it, the still showing again. The host decides when (on show, the
    /// banner on screen, motion allowed).
    public func setVideoPlaying(_ playing: Bool, pool: VideoPlaybackController?) {
        guard playing != isVideoPlaying else { return }
        guard playing, let url = videoURL, let pool else {
            if isVideoPlaying { pool?.stop(video) }
            isVideoPlaying = false
            video.isHidden = true
            return
        }
        isVideoPlaying = true
        video.isHidden = false
        Task { [weak self] in
            // Stopped before the task ran: never start a player nobody shows.
            guard let self, isVideoPlaying, videoURL == url else { return }
            await pool.play(url, in: video, peakBitRate: 1_500_000, scope: Self.playbackScope)
        }
    }

    public static let playbackScope = "profile.banner"

    #if DEBUG
    public var debugVideoView: VideoRenderView { video }
    #endif

    public func setImageURL(_ url: URL?) {
        // The answer to `awaitImage` is the same item, its bone kept
        // (`MediaSlot.begin`).
        guard slot.isAwaiting || url != currentImageURL || picture.image == nil else { return }
        currentImageURL = url
        picture.image = nil
        applyDressing()
        focusTask?.cancel()
        let token = beginItem(url)

        isPictureSettled = url == nil
        // Synchronously from the cache when it can (the slot draws a warm hit
        // in this pass); a fetch dissolves over the neutral backdrop, the
        // loudest pop on the screen otherwise.
        slot.load(url, using: imagePipeline) { [weak self] image, transition in
            guard let self else { return }
            // A picture taller than the banner is cut where its subject is
            // likely to be (`BannerFocalCrop`): by its ratio now, by its faces
            // once Vision has looked.
            let focus = BannerFocalCrop.focusY(aspect: image.size.width / image.size.height)
            let shown = cut(image, focusY: focus)
            guard ladder.isCurrent(token) else { return }
            picture.image = shown
            applyDressing(animated: transition != .none)
            // The ladder's arrival: in this pass when warm, else dissolved in
            // once the bone has had its minimum.
            ladder.show(.content, token: token, warm: transition == .none)
            if shown !== image { refineFocus(of: image, for: url) }
            // A warm hit settles in this pass, with nothing to announce: only
            // a fetch tells `onPictureSettled`.
            if transition == .none { isPictureSettled = true } else { settle() }
        } failed: { [weak self] in
            // A failure settles too: the neutral backdrop is what stays, no
            // bone; the same URL configured again retries (`picture.image`
            // is still nil).
            self?.settle()
        }
    }

    /// A banner that may exist and is not known yet (a place whose posts are
    /// on their way, the owner 2026-10-26): the skeleton holds its place.
    /// `setImageURL` answers it on the same item — the URL loads under the
    /// bone already there; nil leaves the backdrop.
    public func awaitImage() {
        // Still waiting (a reconfigure meanwhile): the same item.
        guard !slot.isAwaiting else { return }
        focusTask?.cancel()
        currentImageURL = nil
        picture.image = nil
        applyDressing()
        slot.awaitPicture()
        if isRedacted { ladder.show(.skeleton, token: slot.token, warm: true) }
        applyRedaction()
        isPictureSettled = true
    }

    /// A new item on the slot — the bone kept up, without a new delay, when
    /// it was already showing (the slot's rule) or the profile is redacted.
    @discardableResult
    private func beginItem(_ item: AnyHashable?) -> LoadingLadder.Token {
        let token = slot.begin(item)
        if item == nil {
            // No banner: nothing is coming, so no bone may follow — settled
            // on the (empty) content rung, which the ladder never backs down
            // from.
            ladder.show(.content, token: token, warm: true)
        } else if isRedacted {
            ladder.show(.skeleton, token: token, warm: true)
        }
        applyRedaction()
        return token
    }

    /// `image` cut for the banner, or `image` itself when it is wide enough to
    /// show whole.
    private func cut(_ image: UIImage, focusY: CGFloat) -> UIImage {
        let frame = HeroBannerFormat.pictureCut(on: UIScreen.main.bounds.size)
        guard BannerFocalCrop.needsCut(image, targetAspect: frame.aspect) else { return image }
        return BannerFocalCrop.cropped(image, targetAspect: frame.aspect, focusY: focusY, anchor: frame.anchor)
    }

    /// The cut by the picture's faces, when Vision finds any: dissolved in
    /// over the ratio's cut, if the two differ enough to see.
    private var focusTask: Task<Void, Never>?

    private func refineFocus(of image: UIImage, for url: URL?) {
        focusTask?.cancel()
        let byRatio = BannerFocalCrop.focusY(aspect: image.size.width / image.size.height)
        focusTask = Task { @MainActor [weak self] in
            guard let focus = await BannerFocalCrop.faceFocusY(in: image),
                  !Task.isCancelled, let self, self.currentImageURL == url,
                  abs(focus - byRatio) > 0.04 else { return }
            let cut = self.cut(image, focusY: focus)
            UIView.transition(with: self.picture, duration: 0.25, options: .transitionCrossDissolve) {
                self.picture.image = cut
            }
        }
    }

    private func settle() {
        guard !isPictureSettled else { return }
        isPictureSettled = true
        onPictureSettled?()
    }

    /// The status bar's scrim comes with the picture, in its dissolve.
    ///
    /// ⚠️ NO PICTURE (loading, or failed): a FLAT grey — the bone, or the
    /// backdrop — with no scrim over it, as an emote's skeleton (the owner,
    /// 2026-10-27). The page's fade stands over it all the same.
    private func applyDressing(animated: Bool = false) {
        let dressed = picture.image != nil
        let apply = { self.topScrim.opacity = dressed ? 1 : 0 }
        if animated, window != nil {
            UIView.animate(withDuration: 0.25, delay: 0, options: [.allowUserInteraction, .beginFromCurrentState], animations: apply)
        } else {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            apply()
            CATransaction.commit()
        }
        if dressed != hasPicture {
            hasPicture = dressed
            onPicturePresenceChange?()
        }
    }

    /// Whether a picture is drawn: the bar's title reads white over one.
    public private(set) var hasPicture = false
    /// Fires when `hasPicture` changes.
    public var onPicturePresenceChange: (() -> Void)?

    /// How much slower than the content the picture climbs: it keeps this
    /// share of the travel, so the identity block slides up OVER it rather
    /// than the two moving as one flat sheet.
    public static let parallaxShare: CGFloat = 0.4
    /// How far the parallax may carry the picture down before it would
    /// uncover the banner's top — the picture is given this much extra
    /// height above the banner. 200pt of travel is more than the banner
    /// stays on screen for.
    public static let parallaxReserve: CGFloat = 80

    /// The scroll, as the picture experiences it: it lags the content by
    /// `parallaxShare`, sliding UNDER the fade, which stays with the type.
    /// Nothing on a pull down: the stretch there is the banner's own.
    public func setTravelled(_ travelled: CGFloat) {
        picture.pictureShift = min(max(0, travelled) * Self.parallaxShare, Self.parallaxReserve)
    }

    /// The view whose top the banner rests on — the header — wherever the
    /// banner itself stands: a pull-down's stretch is how far above it the
    /// banner reaches. Nil: its own superview.
    weak var restingTopReference: UIView?

    /// Where the banner melts into the page, in this view's own points from
    /// its RESTING top (the header's) — set by the header from where the name
    /// actually landed, at rest and all along a climb. It stands with no
    /// picture too: the loading grey, and a failure's, melt as the picture
    /// will (#3210).
    public func setPageFade(_ span: PageFade.Span) {
        pageFade.span = span
    }

    #if DEBUG
    public var debugHasPicture: Bool { picture.image != nil }
    /// Whether the banner's bone shows (the redaction's or the load's).
    public var debugShowsBone: Bool { !bone.isHidden && bone.alpha > 0 }
    /// Whether the scrim is drawn (not over a flat, pictureless banner).
    public var debugIsDressed: Bool { topScrim.opacity > 0 }
    /// The page's fade over the picture.
    public var debugPageFade: PageFade.Span? { pageFade.span }
    /// Where the picture covers, in this view's space.
    public var debugPictureCover: CGRect { picture.convert(picture.debugPictureCover, to: self) }
    /// How far the picture has been carried down by the parallax.
    public var debugPictureShift: CGFloat { picture.pictureShift }
    #endif

    // MARK: - Redaction

    private var isRedacted = false

    /// Skeleton state while the profile itself loads: the banner's bone, at
    /// once. Alpha-only, so a reveal inside an animation block cross-fades —
    /// unless the picture is still on its way, when the same bone stays as
    /// the load's (one bone, never a second flash).
    public func setRedacted(_ redacted: Bool) {
        isRedacted = redacted
        applyRedaction()
    }

    private func applyRedaction() {
        if isRedacted {
            bone.isHidden = false
            bone.alpha = 1
        } else if ladder.rung != .skeleton {
            bone.alpha = 0
        }
    }

    public override func layoutSubviews() {
        super.layoutSubviews()
        // A pull-down stretches the banner ABOVE the header's top, where it
        // rests (`HeroHeaderView.anchorBanner`): the picture and the fade
        // keep their resting layout and the picture only zooms — see
        // `HeroBannerPictureView`. Set here, before they lay out in this pass.
        let restingTop = restingTopReference.flatMap { reference in
            superview.map { reference.convert(CGPoint.zero, to: $0).y }
        } ?? 0
        // NEGATIVE when the banner's top stands below the header's, as it holds
        // the screen's top while the page climbs (`HeroHeaderView
        // .holdBannerTop`): the picture and the fade keep the header's resting
        // layout, clipped by the banner.
        let stretch = restingTop - frame.minY
        picture.stretch = stretch
        pageFade.stretch = stretch
        // Sublayer frames don't follow Auto Layout; keep them in step without
        // the implicit CALayer animation smearing during rotation/resize.
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        topScrim.frame = CGRect(x: 0, y: 0, width: bounds.width, height: min(topScrimHeight, bounds.height))
        CATransaction.commit()
    }
}
