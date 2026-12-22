import CoreVideo
import DesignSystem
import LaunchArguments
import MediaCore
import MediaPlayback
import MediaUI
import PostGrid
import UIKit

/// The post's media surface: an image view for photos and a
/// `VideoRenderView` for videos, hosted full-bleed as one standalone piece.
/// Playback is never re-hosted here — its clock and ownership are the
/// caller's, driven into `renderView`.
///
/// The surfaces are FULL-BLEED IN BOTH STATES, at identity, with square
/// corners. Engaging the comments layers a readability treatment and the
/// stream OVER this view; it does not move, scale, crop, round, or stop.
/// (A slight scale-down and a screen-concentric corner rounding rode the
/// engagement for a while, meant to read as the post stepping back. At a
/// 6pt pullback it read as a phantom layer sliding under the content
/// instead, so the engagement now touches this view's geometry not at all.)
///
/// (It used to dock into an 88pt tile — a uniform
/// transform plus an animated center-crop mask, plus its own glass card.
/// That machinery is gone with the tile, and so is the doctrine it forced:
/// while the engagement owned the media's transform, every path that reset
/// that transform had to branch on `isCommentsEngaged`, and the ones that
/// forgot produced a frozen full-bleed center crop that nothing could heal.
/// Identity throughout means there is no state to strand.)
///
/// The card owns the surfaces' MOTION (the Ken Burns drift); the cell
/// orchestrates WHEN — playback activation, the drift's active/engaged
/// gating — since those are lifecycle decisions the surface can't see.
/// Text-only posts leave both surfaces hidden.
final class SnapMediaCardView: UIView {
    /// The photo surface (also the Ken Burns drift target). Exposed so the
    /// cell can load an image into it; the card owns its transform.
    let imageView = UIImageView()
    /// The video playback surface — the caller drives its external
    /// `VideoPlaybackController` into this (playback ownership stays out
    /// of the card by construction).
    ///
    /// ⚠️ RE-POINTED, not re-parented, at three places: a landing adopts the
    /// flight's surface, a cancelled grab reclaims a donated one, and a
    /// carousel page turn hosts its page's own. Anything hung off the OLD
    /// object is stranded by each of those, which is why the picture signal
    /// below lives on the card and is moved here rather than being installed
    /// on a surface once.
    private(set) var renderView: VideoRenderView = {
        let view = VideoRenderView()
        #if DEBUG
        view.debugLabel = "feed"
        #endif
        return view
    }() {
        didSet {
            guard oldValue !== renderView else { return }
            oldValue.onPictureAvailabilityChange = nil
            installPictureObserver(on: renderView)
            // The band follows whichever surface this card draws with.
            if oldValue.frameCompanion === liveBackdrop { oldValue.frameCompanion = nil }
            renderView.frameCompanion = liveBackdrop
            // Whatever surface this card is handed — a landing's, a reclaimed
            // donation, a page's — draws the way THIS card draws.
            applyFraming()
        }
    }

    // MARK: - Framing

    /// How this card draws a SINGLE picture — fill, fit on its blurred
    /// extension, or fit on black — decided by `SnapMediaAspect` on the
    /// picture's shape. A collection's pages decide their own
    /// (`MediaCarouselView.pageFraming`).
    ///
    /// ⚠️ IT TRAVELS WITH THE CARD, NOT WITH THE SURFACE. A `VideoRenderView`
    /// is not this card's for life: a landing adopts a grid tile's, and a
    /// dismissal donates one back to a grid that FILLS. So the gravity is
    /// stamped on every surface as it arrives here (`applyFraming`), and the
    /// cell hands one back at fill on its way out (`SnapFeedCell
    /// .donateLiveRenderView`) — a letterboxed video in a mosaic tile is what
    /// forgetting either half looks like.
    private(set) var framing: MediaFraming = .fill

    /// The shape the post DECLARED for this picture, until the picture can say
    /// for itself — see `setDeclaredAspect`.
    private var declaredAspect: CGSize?

    /// The poster handed to the playback surface, kept because the surface
    /// does not say which picture it was given and a video page's backdrop is
    /// made from it.
    private var posterImage: UIImage?

    /// The blurred extension of the picture a `.fitBlurred` card draws in the
    /// bands — below both surfaces, full-bleed, hidden otherwise.
    ///
    /// A still for a photo. For a PLAYING clip it is redrawn from the clip's
    /// own decoded frames (`liveBackdrop`), starting from — and falling back
    /// to — the blurred poster.
    ///
    /// ⚠️ NOT A SECOND SURFACE under a system blur, which was weighed and
    /// declined: a blur over a moving picture is a full-screen pass on every
    /// composited frame, a second surface steals the render slot under
    /// `-avplayer-render`, and the hero hands over ONE surface per page at
    /// every seam. The live band reads the frame the renderer already holds
    /// instead, and composites one 40-pixel image as the still did.
    private let backdropView = UIImageView()

    /// The band's live half — see `LiveMediaBackdrop` for the design and its
    /// numbers. It is the companion of whichever surface the card draws with
    /// (`renderView`, re-pointed at every hero seam), and its source is the
    /// CARD (below), which knows whether that surface is still its own.
    lazy var liveBackdrop: LiveMediaBackdrop = {
        let live = LiveMediaBackdrop(target: backdropView)
        live.source = self
        return live
    }()

    /// Whether the cell lets this card's band play: the page is the one on
    /// screen, and its clip is the one being watched.
    private var wantsLiveBackdrop = false

    /// Lets the band follow the clip, or holds it on the frame it has — see
    /// `LiveMediaBackdrop.setActive`. The cell calls this exactly where it
    /// starts and stops feeding the playhead, which is the same question.
    func setLiveBackdropActive(_ active: Bool) {
        wantsLiveBackdrop = active
        SnapPageSignposts.measure(.backdrop) { updateLiveBackdrop() }
    }

    /// A clip's band, behind it or as the bar's mirror (#3012); a collection's: `collectionClipFeedsMirror`.
    func updateLiveBackdrop() {
        let shows = framing == .fitBlurred || (framing == .fill && liveBackdrop.mirror != nil)
        liveBackdrop.setActive(wantsLiveBackdrop && feedsLiveBand(single: shows) && !renderView.isHidden)
        syncBarMirrorPages()
    }

    /// The picture's shape as far as anything can tell right now: what is
    /// drawn (a clip's natural size, a photo's pixels), else what was
    /// declared, else — last — the poster's pixels.
    ///
    /// ⚠️ THE POSTER COMES AFTER THE DECLARED SHAPE, never before it. A clip's
    /// poster is a THUMBNAIL, and thumbnails are routinely cropped: the mock
    /// corpus serves 168×168 squares for 9:16 clips. Trusted first, it framed
    /// every portrait clip as a square (`.fitBlurred`) until the first frame
    /// said otherwise — and flew its hero as a square page window.
    var framingAspect: CGSize? {
        func valid(_ size: CGSize?) -> CGSize? {
            guard let size, size.width > 0, size.height > 0 else { return nil }
            return size
        }
        if !renderView.isHidden, let video = valid(renderView.nativeVideoSize) { return video }
        return valid(imageView.image?.size) ?? declaredAspect ?? valid(posterImage?.size)
    }

    /// Where the picture is drawn in the card's bounds: the whole card when it
    /// fills (or a collection, whose pages frame themselves), else the fitted
    /// rect between the bands — what the comments sheet shrinks whole (#2087).
    var drawnPictureRect: CGRect {
        guard !showsCollection, framing.fits, let aspect = framingAspect,
              bounds.width > 0, bounds.height > 0 else { return bounds }
        let scale = min(bounds.width / aspect.width, bounds.height / aspect.height)
        let size = CGSize(width: aspect.width * scale, height: aspect.height * scale)
        return CGRect(
            x: bounds.midX - size.width / 2, y: bounds.midY - size.height / 2,
            width: size.width, height: size.height
        )
    }

    /// The picture uncut, in the card's bounds: `drawnPictureRect`, but past
    /// the bounds on two sides for a single picture that fills the card — the
    /// card crops it to its own shape — so the comments sheet can show its
    /// whole width (#2087). A collection's is the card's own.
    var wholePictureRect: CGRect { wholePictureRect(in: bounds) }

    /// `wholePictureRect` for the card laid out over `page` (its bounds'
    /// coordinates): fitted in it, or filling it past two of its sides.
    func wholePictureRect(in page: CGRect) -> CGRect {
        guard !showsCollection, let aspect = framingAspect, page.width > 0, page.height > 0 else { return page }
        let fit = min(page.width / aspect.width, page.height / aspect.height)
        let fill = max(page.width / aspect.width, page.height / aspect.height)
        let scale = framing.fits ? fit : fill
        let size = CGSize(width: aspect.width * scale, height: aspect.height * scale)
        return CGRect(
            x: page.midX - size.width / 2, y: page.midY - size.height / 2,
            width: size.width, height: size.height
        )
    }

    /// The backdrop being drawn, nil when there is none.
    var backdropImage: UIImage? { backdropView.isHidden ? nil : backdropView.image }

    /// The declared shape (the attachment's wire dimensions, or a grid tile's
    /// own), used until the picture can be measured. Nil when nothing was
    /// declared: a guessed square would pick a framing the picture may undo.
    func setDeclaredAspect(_ aspect: CGSize?) {
        declaredAspect = aspect.flatMap { $0.width > 0 && $0.height > 0 ? $0 : nil }
        applyFraming()
    }

    /// Re-decides the framing from what the card has now, and draws it.
    ///
    /// Cheap and idempotent — every input that can change the answer calls it
    /// (a picture, a poster, a declared shape, a surface, a first frame).
    private func applyFraming() {
        // ⚠️ A COLLECTION'S PAGES OWN THEIR FRAMING, surface gravity included
        // (`CarouselPageView.applyFraming`). The watched page's surface IS
        // `renderView`, so stamping the card's single-picture answer on it here
        // would fight the page that hosts it.
        guard !showsCollection else {
            if !collectionClipFeedsMirror { liveBackdrop.returnToStill() } // a playing page's mirror goes on (#3012)
            liveBackdrop.setStill(collectionMirrorStill)
            backdropView.isHidden = true
            updateLiveBackdrop()
            // Its pages re-decide instead — a first frame is when a clip page
            // learns its natural size.
            carousel?.refreshFraming()
            return
        }
        framing = framingAspect.map(SnapMediaAspect.presentation(for:)) ?? .fill
        imageView.contentMode = framing.contentMode
        renderView.videoGravity = framing.videoGravity
        // A clip's poster is framed to the clip's own rect, not fitted on its
        // own (cropped) shape — see `VideoRenderView.posterAspect`.
        renderView.posterAspect = framing.fits ? framingAspect : nil
        applyGround(to: renderView)
        if framing != .fitBlack, let still = imageView.image ?? posterImage {
            // ⚠️ THROUGH THE LIVE BAND, never onto the view: this runs on every
            // first frame and every poster, and a band that is playing must
            // not be put back to the poster by a re-decision that changed
            // nothing. The band keeps the still for when it stops.
            liveBackdrop.setStill(MediaBackdrop.blurred(still))
            backdropView.isHidden = framing != .fitBlurred // filling: the bar's mirror alone (#3012)
        } else {
            liveBackdrop.returnToStill()
            liveBackdrop.setStill(nil)
            backdropView.isHidden = true
        }
        updateLiveBackdrop()
    }

    /// The surface whose opaque ground this card switched off, if any — so it
    /// is the only one ever switched back on.
    private weak var groundClearedSurface: VideoRenderView?

    /// ⚠️ A FITTED CLIP'S BANDS ARE THE BACKDROP'S, not the surface's. A
    /// playback surface paints an opaque black ground behind its layer
    /// (`VideoRenderView.paintsOpaqueGround`), and it is full-bleed over the
    /// backdrop — so a fitted clip showed black bands over a perfectly good
    /// blur, filmed as the flight landing blurred and the page cutting to
    /// black. Cleared while the card fits; put back only on a surface this
    /// card cleared, so a filling page — and a flight card's surface, which
    /// arrives with its ground already off — is left exactly as it came.
    private func applyGround(to view: VideoRenderView) {
        if framing.fits {
            view.paintsOpaqueGround = false
            groundClearedSurface = view
        } else if groundClearedSurface === view {
            restoreGround(of: view)
        }
    }

    /// Puts back a ground this card switched off — for a surface leaving the
    /// page for a grid that fills (`SnapFeedCell.donateLiveRenderView`).
    func restoreGround(of view: VideoRenderView) {
        guard groundClearedSurface === view else { return }
        view.paintsOpaqueGround = true
        groundClearedSurface = nil
    }

    /// The framing the picture in front of the viewer is drawn with — the
    /// current page's for a collection. What a hero composes.
    var currentFraming: MediaFraming {
        showsCollection ? (carousel?.currentPageFraming ?? .fill) : framing
    }

    /// The shape `currentFraming` was decided on, nil when there was none.
    var currentFramingAspect: CGSize? {
        showsCollection ? carousel?.currentPageAspect : framingAspect
    }

    /// The backdrop drawn around the picture in front of the viewer, if any.
    var currentBackdrop: UIImage? {
        showsCollection ? carousel?.currentPageBackdrop : backdropImage
    }

    /// The surface's picture signal, routed through the card: the first frame
    /// is also the first moment a clip's natural size is known, and the card's
    /// framing may depend on it.
    private func installPictureObserver(on view: VideoRenderView) {
        view.onPictureAvailabilityChange = { [weak self] ready in
            guard let self else { return }
            if ready {
                SnapPageSignposts.measure(.firstFrame) { self.applyFraming() }
            } else {
                // The surface is back on its poster: so is a playing band.
                self.liveBackdrop.sourceStoppedDrawing()
            }
            self.onPictureAvailabilityChange?(ready)
        }
    }

    /// "There is a picture on the surface now" — **held by the CARD**, and that
    /// is the whole of it.
    ///
    /// It is the page's only edge for retiring the loading spinner, and it used
    /// to be installed directly on `renderView` at bind. A hero landing then
    /// adopts the flight's surface, `restoreRenderView` re-points `renderView`
    /// at that object and detaches the one the closure was installed on — so
    /// the page's only "there is a picture now" signal stayed wired to a view
    /// that would never announce again, while the surface the viewer was
    /// actually watching announced to nobody.
    ///
    /// Measured, not deduced: 19 cold opens from a map marker, 11 of them stuck
    /// a spinner over playing video, and in every stuck run the card's own
    /// surface printed no readiness line at all while a differently-labelled
    /// adopted one printed its first frame with `super=SnapMediaCardView`.
    /// Correlation with the retirement was perfect in both directions.
    ///
    /// The surface's own callback is the card's (`installPictureObserver`),
    /// which forwards here — the card needs the same edge for its framing.
    var onPictureAvailabilityChange: ((Bool) -> Void)?

    init() {
        super.init(frame: .zero)
        // ⚠️ CLEAR UNTIL THERE IS MEDIA — see `configure(kind:)`. A text page
        // is a LIGHT page and this card is in its hierarchy with both surfaces
        // hidden, so an unconditional ground here paints the text page black.
        backgroundColor = .clear
        // A fitted picture leaves bands, and on `.fitBlack` they are this
        // card's black ground (`configure(kind:)`); on `.fitBlurred` they are
        // the backdrop, first in the stack.
        backdropView.contentMode = .scaleAspectFill
        backdropView.clipsToBounds = true
        backdropView.isHidden = true
        backdropView.pin(to: self)
        imageView.contentMode = .scaleAspectFill
        installPictureObserver(on: renderView)
        renderView.frameCompanion = liveBackdrop
        imageView.clipsToBounds = true
        imageView.pin(to: self)
        renderView.pin(to: self)
        picture.ladder.onLand = { [weak self] rung, transition in
            self?.pictureLanded(rung, transition)
        }
        // Last, so it starts above both pictures — and hidden, so it costs a
        // laid-out view and nothing else until a viewer stops something.
        singleMark.pin(to: self)
    }

    /// Re-installs the video surface after a hero flight borrowed it.
    ///
    /// Removing the view drops its pinning constraints with it, so the restore
    /// has to re-pin rather than just re-add. Ordering matters as much: it goes
    /// back above the photo surface, where it started.
    func restoreRenderView(_ view: VideoRenderView) {
        // ⚠️ A COLLECTION's surface belongs to a PAGE, and this is the landing
        // path — the point where a flight hands its live layer back. Re-pinning
        // it to the card would put a full-bleed video over the carousel, which
        // is right for a single attachment and wrong for every page of a
        // collection but the one being watched.
        if showsCollection {
            if view !== renderView {
                renderView.detachForReplacement()
                renderView.removeFromSuperview()
                renderView = view
            }
            // ⚠️ The adopted view IS this page's surface from here on.
            //
            // Without this the page kept pointing at the surface the landing
            // just replaced, so the next page change hosted a dead view and
            // re-minted one for the page the viewer was already watching — two
            // surfaces for one clip, and the live layer among the discarded.
            pageSurfaces[currentPage] = view
            // Without animation — see `VideoRenderView.settleGeometry`.
            view.settleGeometry {
                view.transform = .identity
                hostRenderViewOnCurrentPage()
                hostRetainedSurfaces()
            }
            return
        }
        guard view.superview !== self else { return }
        // A LANDING hands over the other side's surface, not the one this card
        // started with — the view travels tile -> flight card -> page (and back
        // on a dismissal) so the layer is never re-created. Adopt it as this
        // card's own and drop the surface it replaces.
        if view !== renderView {
            renderView.detachForReplacement()
            renderView.removeFromSuperview()
            renderView = view
        }
        // ⚠️ IN ONE UNANIMATED LAYOUT. The surface arrives at its flight size
        // (the clip's native aspect, posed by transform); put back at this
        // card's bounds, its content sublayer slid there over 0.25 s from the
        // top-left — the landing jump filmed on a framed post. See
        // `VideoRenderView.settleGeometry`.
        view.settleGeometry {
        view.transform = .identity
        // Installed by FRAME, not by constraints, and that is the whole fix for
        // the landing flash. `pin(to:)` sets
        // `translatesAutoresizingMaskIntoConstraints = false`, which discards
        // the view's concrete frame until the next layout pass; the transient
        // bounds reset `AVPlayerLayer.isReadyForDisplay` to false for ~170ms,
        // measured, exactly on the completion frame. The takeoff path installs
        // by frame and never resets — this now matches it.
        view.translatesAutoresizingMaskIntoConstraints = true
        view.frame = bounds
        view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        insertSubview(view, aboveSubview: imageView)
        // Stamped here as well as in `renderView`'s observer, because a surface
        // that comes back to the card it left fires no `didSet` — and it was
        // flown in between, where gravity is nobody's business but may have
        // been set by the grid it passed through.
        applyFraming()
        }
        #if DEBUG
        probeLandingSurface(view)
        #endif
    }

    #if DEBUG
    /// `-landing-surface-probe`: the adopted surface's geometry and running
    /// animations over the 300 ms after a landing hands it over (#539).
    private func probeLandingSurface(_ view: VideoRenderView) {
        guard LaunchArgument.landingSurfaceProbe.isPassed() else { return }
        func describe(_ label: String) {
            let layer = view.layer
            let keys = layer.animationKeys()?.joined(separator: ",") ?? "-"
            let subs = (layer.sublayers ?? []).map { sub in
                "\(type(of: sub)) f=\(NSCoder.string(for: sub.frame))"
                    + " pres=\(sub.presentation().map { NSCoder.string(for: $0.frame) } ?? "-")"
                    + " anim=[\(sub.animationKeys()?.joined(separator: ",") ?? "-")]"
            }.joined(separator: " | ")
            print("[landing-surface] \(label) frame=\(NSCoder.string(for: view.frame))"
                + " pres=\(layer.presentation().map { NSCoder.string(for: $0.frame) } ?? "-")"
                + " xf=\(NSCoder.string(for: view.transform)) anchor=\(NSCoder.string(for: layer.anchorPoint))"
                + " gravity=\(view.debugVideoGravity) anim=[\(keys)] hidden=\(view.isHidden) alpha=\(view.alpha)"
                + " super=\(view.superview.map { String(describing: type(of: $0)) } ?? "nil") subs: \(subs)")
        }
        describe("t0")
        for delay in [0.016, 0.05, 0.1, 0.2, 0.3] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { describe("t+\(delay)") }
        }
    }
    #endif

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The card is HIT-TRANSPARENT except where its surfaces actually are.
    /// It hosts the surfaces full-bleed, so without this its own frame
    /// would eat every touch on the cell. Returning nil for a self-hit
    /// makes only the surfaces hittable. (Still load-bearing after the
    /// dock's removal, for a new reason: the card now sits BENEATH the
    /// engaged stream rather than above it, and a full-bleed view that
    /// answers every point would still claim the background taps the
    /// chrome's own canvas rule is there to release.)
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        let hit = super.hitTest(point, with: event)
        return hit === self ? nil : hit
    }

    // MARK: - Content

    /// Selects the surface for the post's kind and clears any prior frame.
    func configure(kind: MediaKind, hasMedia: Bool = true) {
        // ⚠️ THE LAST RUNG, OWNED HERE. The ladder a post's picture is drawn as
        // is `live media -> sprite sheet -> thumbnail -> black`, and this view
        // had no ground at all: the black under a decoding video came from
        // `SnapFeedCell.contentView`, three levels up, and only by coincidence
        // of colour — that cell is `.systemBackground` for a post with no media
        // URL, an arbitrary fill under `setRevealGroundTint`, and `.clear` for
        // the length of a masked reveal. A card that owns its own ground cannot
        // be undermined by any of them.
        //
        // Set HERE and not at init, and only for a post that HAS media: a text
        // page keeps this card in its hierarchy with both surfaces hidden, and
        // a text page is light. Pinned by `SnapPageRenderSpecTests`.
        backgroundColor = hasMedia ? .black : .clear
        imageView.isHidden = kind != .image
        renderView.isHidden = kind != .video
        imageView.image = nil
        imageView.transform = .identity
        renderView.setPoster(nil)
        posterImage = nil
        cancelPicture()
        // A recycled card's band was the last post's clip.
        liveBackdrop.returnToStill()
        // A recycled card must not frame a new post by the last one's shape;
        // the cell declares this post's right after (`setDeclaredAspect`).
        declaredAspect = nil
        applyFraming()
        logMediaState("configure(kind: \(kind))")
    }

    func setImage(_ image: UIImage?) {
        imageView.image = image
        applyFraming()
        logMediaState(image == nil ? "setImage(nil)" : "setImage(image)")
    }

    // MARK: - The picture on the media slot (#1505)

    /// The picture's media contract: its load, its arrival. NO bone: a
    /// full-screen media loads under the centred loader (the owner,
    /// 2026-10-27 — `setLoading`, decided by the cell's `SnapMediaWait`), and
    /// a clip's stream buffering is the bar's pulse, not a loader.
    private(set) lazy var picture = MediaSlot(size: .full, bone: nil)
    /// Told when a picture lands or fails — the page's "is there a picture
    /// here" answer, which the loader follows, changes with it.
    var onPictureLoadingChange: (() -> Void)?

    /// Loads the page's single picture — the photograph for `.image`, the
    /// poster for `.video` — on the media slot. `failed` is told of a
    /// missing or broken one.
    func loadPicture(_ url: URL?, kind: MediaKind, pipeline: ImagePipeline?, failed: (() -> Void)? = nil) {
        setPictureFailed(false)
        retryPicture = { [weak self] in self?.loadPicture(url, kind: kind, pipeline: pipeline, failed: failed) }
        let token = picture.begin(url)
        let draw: (UIImage) -> Void = { [weak self] image in
            switch kind {
            case .image: self?.setImage(image)
            case .video: self?.setPoster(image)
            }
        }
        // ⚠️ A GRID TILE'S DECODE STANDS IN (#1505). Tiles decode their cover at
        // their drawn size, so the page a flight lands on finds a 512 px decode
        // in memory and not its own: drawn now — never a loader over the
        // picture the flight just carried — the full picture replacing it a
        // beat later.
        picture.load(url, using: pipeline, standIn: { [weak self] image in
            guard let self else { return }
            draw(image)
            picture.ladder.show(.preview, token: token, warm: true)
        }) { [weak self] image, transition in
            guard let self else { return }
            // Cut in over the black, as a full-screen picture always has.
            draw(image)
            picture.ladder.show(.content, token: token, warm: transition == .none)
        } failed: { [weak self] in
            // A photograph that will not come says so, with a way to try again
            // (#1767) — the loader would otherwise come back for good. A clip's
            // poster is not its media: the clip may still play, and its own
            // wait is the bar's.
            if kind == .image { self?.setPictureFailed(true) }
            self?.onPictureLoadingChange?()
            failed?()
        }
    }

    /// Drops the picture's load — a recycled or rebound page.
    func cancelPicture() {
        picture.cancel()
        picture.begin(nil)
        retryPicture = nil
        setPictureFailed(false)
    }

    // MARK: - A picture that failed (#1767)

    /// Loads the single picture again, as it was asked.
    private var retryPicture: (() -> Void)?
    private var isSinglePictureFailed = false

    /// Whether the page's picture failed for good — its photograph, or the
    /// collection page in front of the viewer. The centred loader stops and
    /// the failure mark offers Try Again.
    var isPictureFailed: Bool {
        if showsCollection { return carousel?.isCoverFailed(onPage: currentPage) ?? false }
        return isSinglePictureFailed
    }

    /// The quiet "couldn't load" over the black, with Try Again: the shared
    /// empty state, in the page's dark.
    private lazy var failureView: EmptyStateView = {
        let view = EmptyStateView()
        view.overrideUserInterfaceStyle = .dark
        view.isHidden = true
        view.pin(to: self)
        return view
    }()
    private var isFailureViewBuilt = false

    private func setPictureFailed(_ failed: Bool) {
        isSinglePictureFailed = failed
        refreshFailureView()
    }

    /// Shows or hides the failure mark for what the viewer is looking at now.
    func refreshFailureView() {
        let failed = isPictureFailed
        guard failed || isFailureViewBuilt else { return }
        isFailureViewBuilt = true
        if failed {
            failureView.configure(
                symbolName: AppSymbol.emptyFrame.name(role: .mark), title: "Couldn't load this photo",
                actionTitle: "Try Again", actionHandler: { [weak self] in self?.retryFailedPicture() }
            )
            bringSubviewToFront(failureView)
        }
        failureView.isHidden = !failed
    }

    private func retryFailedPicture() {
        if showsCollection {
            carousel?.retryCover(onPage: currentPage)
        } else {
            retryPicture?()
        }
        refreshFailureView()
        onPictureLoadingChange?()
    }

    #if DEBUG
    /// Whether the failure mark shows.
    var debugShowsPictureFailure: Bool { isFailureViewBuilt && !failureView.isHidden }
    /// Fails the single picture as the pipeline would.
    func debugFailPicture() {
        setPictureFailed(true)
        onPictureLoadingChange?()
    }
    #endif

    /// Whether the page shows a picture of its media: the photograph; a
    /// clip's poster or its frames; a collection page's cover or frames. What
    /// the centred loader waits on — a clip buffering behind its poster is
    /// the bar's pulse, not a loader (the owner, 2026-10-27).
    var showsPicture: Bool {
        if showsCollection {
            return carousel?.cover(onPage: currentPage) != nil || renderView.hasFrame
        }
        if !imageView.isHidden { return imageView.image != nil }
        return posterImage != nil || renderView.hasFrame
    }

    /// A rung landed: the picture arrived.
    private func pictureLanded(_ rung: LoadingLadder.Rung, _ transition: LoadingLadder.Transition) {
        onPictureLoadingChange?()
    }

    // MARK: - The wait

    /// Says the page is waiting for its media.
    ///
    /// A thumbnail that is still loading and a thumbnail that IS the post look
    /// exactly alike, and a clip's poster looks like a photograph — so a page
    /// mid-fetch was indistinguishable from a page that had arrived. This is
    /// the difference, and it sits over the media area rather than over the
    /// chrome: it belongs to the picture that is missing.
    private lazy var spinner: AppLoaderView = {
        let view = AppLoaderView(size: .medium)
        // The branded loader (#1329) wears its own tones, whatever the
        // ground — the post's photograph or black, never the page's theme.
        view.hidesWhenStopped = true
        view.translatesAutoresizingMaskIntoConstraints = false
        addSubview(view)
        NSLayoutConstraint.activate([
            view.centerXAnchor.constraint(equalTo: centerXAnchor),
            view.centerYAnchor.constraint(equalTo: centerYAnchor),
            view.widthAnchor.constraint(equalToConstant: 24),
            view.heightAnchor.constraint(equalToConstant: 24)
        ])
        return view
    }()

    /// Whether the spinner is up. Built lazily, so asking before anything ever
    /// waited must not create it.
    private var isSpinning = false

    /// Which PAGE of a collection is announcing a wait, when one is.
    ///
    /// ⚠️ THE WAIT BELONGS TO A MEDIA, NOT TO THE POST — the same rule the
    /// stopped mark already follows, and the play/pause glyph with it. Centred
    /// on the card, the spinner stayed put while the pictures moved under it:
    /// swiping off a page that was still loading left its announcement hanging
    /// over the picture that had already arrived, which says the opposite of
    /// the truth on both pages at once. On the page, it scrolls away with the
    /// media it is about.
    ///
    /// A single photograph or clip has no pages to belong to, so that case
    /// keeps the card's own spinner and `isSpinning` answers for it.
    private var loadingPage: Int?

    func setLoading(_ loading: Bool) {
        if showsCollection {
            setCollectionLoading(loading)
            return
        }
        guard loading != isSpinning else { return }
        isSpinning = loading
        if loading {
            // ⚠️ ABOVE EVERYTHING, and re-stated on every show: the carousel is
            // inserted over `imageView` after this view is built, so a spinner
            // added once would sit UNDER a collection's pages.
            bringSubviewToFront(spinner)
            spinner.startAnimating()
        } else {
            spinner.stopAnimating()
        }
        logMediaState(loading ? "setLoading(true)" : "setLoading(false)")
    }

    /// The wait on a collection, which is a wait on ONE of its pages.
    ///
    /// ⚠️ THE OLD PAGE'S SPINNER COMES DOWN when the wait moves. The host
    /// decides this for the page in front of the viewer and for no other, so a
    /// spinner left on a page nobody is deciding for is bookkeeping that
    /// outlives its subject — the fault `retirePausedMarksOffScreen` is written
    /// against, one file over. Riding out of the box is right; staying lit out
    /// there is not.
    private func setCollectionLoading(_ loading: Bool) {
        let page = currentPage
        guard loadingPage != (loading ? page : nil) else { return }
        if let previous = loadingPage, previous != page || !loading {
            carousel?.setLoading(false, onPage: previous)
        }
        loadingPage = loading ? page : nil
        if loading { carousel?.setLoading(true, onPage: page) }
        logMediaState(loading ? "setLoading(true, page: \(page))" : "setLoading(false)")
    }

    /// Read by `SnapMediaLoaderSpecTests`.
    var isShowingLoader: Bool { showsCollection ? loadingPage != nil : isSpinning }

    #if DEBUG
    /// WHERE the wait is drawn — the view itself, so a spec can prove it rides
    /// its page rather than the card.
    func visibleLoader(onPage page: Int) -> UIView? {
        showsCollection
            ? carousel?.visibleLoader(onPage: page)
            : (isSpinning ? spinner : nil)
    }
    #endif

    // MARK: - Collections

    /// Fired continuously as a collection scrolls, in fractional pages — what
    /// the page strip draws from. See `MediaCarouselView.onScrollPosition`.
    var onScrollPosition: ((CGFloat) -> Void)?

    /// Fired as the viewer pages a collection, so the chrome can move its
    /// indicator. The card knows where the pages are; it does not know where the
    /// indicator lives.
    var onPageChanged: ((Int) -> Void)?

    /// Shows a collection's pages instead of the single photo surface.
    ///
    /// `.page` style: full-bleed, no peek. The card's carousel peeks because
    /// nothing else on a card says a post has more than one photograph; here the
    /// screen IS the photograph, a stripe of the next one down the side would be
    /// a defect, and the indicator over the comment band carries the message.
    ///
    /// The photo surface is hidden rather than removed. It is the Ken Burns
    /// drift target and the hero landing's surface, and both of those reach for
    /// it by identity — a collection is a different presentation of the media,
    /// not a different card.
    /// - Parameter headAspect: the head page's declared shape
    ///   (`FeedItemDisplayModel.headAspectRatio`); every later page declares
    ///   its own `aspectRatio`, which the wire fills from its dimensions. The
    ///   head's `MediaPage.aspectRatio` is the historical 1 and is not read.
    func showCollection(_ pages: [GalleryPost.MediaPage], imagePipeline: ImagePipeline,
                        headAspect: CGSize? = nil) {
        let carousel = carousel ?? makeCarousel()
        carousel.isHidden = false
        carousel.configure(with: pages, imagePipeline: imagePipeline)
        carousel.setDeclaredAspects(pages.indices.map { index in
            index == 0
                ? headAspect
                : (pages[index].aspectRatio > 0 ? CGSize(width: pages[index].aspectRatio, height: 1) : nil)
        })
        // A recycled carousel keeps whatever the last post left lit, and these
        // are different pictures entirely.
        carousel.clearLoaders()
        loadingPage = nil
        imageView.isHidden = true
        renderView.isHidden = true
        applyFraming()
        #if DEBUG
        if LaunchArgument.carouselAudit.isPassed() {
            print("[audit] hide by showCollection")
        }
        #endif
    }

    /// Back to a single surface. Called for every non-collection post, because a
    /// recycled cell keeps whatever the last one built.
    func hideCollection() {
        carousel?.isHidden = true
        carousel?.cancelPendingWork()
        // The wait belonged to a page, and there are no pages now.
        carousel?.clearLoaders()
        loadingPage = nil
        // Every page's claim on a surface ends with the collection. The players
        // behind them are the caller's to stop — see the call site, which
        // releases and stops before asking for this.
        pageSurfaces.removeAll()
        // ⚠️ And the card takes its own surface back.
        //
        // After a collection, `renderView` is whichever page the viewer stopped
        // on, hanging inside a carousel that is now hidden. A single-attachment
        // post rebound into this cell would draw into a view nobody can see —
        // the surface is pinned to the card at `init` and only a hero landing
        // ever re-pins it, so nothing else would have put it back.
        if renderView.superview !== self {
            renderView.removeFromSuperview()
            renderView.pin(to: self)
        }
        applyFraming()
    }

    /// The stopped mark for a SINGLE attachment — one picture, one mark.
    ///
    /// A collection's marks live on its pages (`MediaCarouselView`), because
    /// there the mark has to travel with the picture it belongs to. Here the
    /// picture is the card, so the card holds it.
    /// ⚠️ Built with the card, not on first use. A mark minted at the moment
    /// of the tap has no frame until the next layout pass, so it crossfades in
    /// at zero size and jumps — a first-appearance-only defect, which is the
    /// kind a spec catches once and a viewer meets every time.
    private let singleMark = PausedClipMarkView()

    /// Shows or hides the mark on the picture the viewer is looking at.
    func setPausedMark(_ visible: Bool, animated: Bool = true) {
        if showsCollection {
            carousel?.setPausedMark(visible, onPage: currentPage, animated: animated)
        } else {
            if visible { bringSubviewToFront(singleMark) }
            singleMark.setVisible(visible, animated: animated)
        }
    }

    /// The mark's share while the side list's move carries it to the
    /// post's tile and back (#1580): its opacity, the mark kept up.
    func setPausedMarkShare(_ share: CGFloat) {
        visiblePausedMark?.alpha = share
    }

    /// Whether the picture in front of the viewer wears the mark.
    var showsPausedMark: Bool { visiblePausedMark != nil }

    /// The mark being drawn on the current picture, if any.
    var visiblePausedMark: UIView? {
        showsCollection
            ? carousel?.visiblePausedMark(onPage: currentPage)
            : (singleMark.isShowing ? singleMark : nil)
    }

    /// The mark a given PAGE is wearing, whether or not the viewer is on it —
    /// the question a spec asks to prove the mark stayed with its page.
    func visiblePausedMark(onPage page: Int) -> UIView? {
        showsCollection ? carousel?.visiblePausedMark(onPage: page) : visiblePausedMark
    }

    /// Takes every mark down — the post's pictures are all playing, or the card
    /// is being handed a different post entirely.
    func clearPausedMarks() {
        singleMark.setVisible(false, animated: false)
        for page in 0..<max(0, pageCount) {
            carousel?.setPausedMark(false, onPage: page)
        }
    }

    /// Which page a collection is showing, for a hero flight and for the chrome
    /// to re-assert after a rebind.
    var currentPage: Int { carousel?.currentPage ?? 0 }

    /// Whether a collection is what this card is drawing.
    var showsCollection: Bool { !(carousel?.isHidden ?? true) }

    /// Freezes the media pages for the length of a dismissal — see
    /// `MediaCarouselView.setScrollEnabled`.
    func setCarouselScrollEnabled(_ enabled: Bool) {
        carousel?.setScrollEnabled(enabled)
    }

    /// The picture the current page is showing — a page's cover, which for a
    /// clip is its poster.
    ///
    /// Handed to the playback surface before a play so the surface has
    /// something to show while the stream buffers. See the caller: an EMPTY
    /// poster is what makes `play` hide the surface on its way through.
    var currentPageCover: UIImage? { carousel?.renderedCover }

    /// The still this card is drawing, WHICHEVER layout it is in.
    ///
    /// Deliberately not folded into `currentPageCover` above, whose nil for a
    /// single-media post is load-bearing: its caller hands the result to a
    /// playback surface as a poster, and an empty poster is what makes `play`
    /// hide the surface on its way through. This is the other question — "what
    /// picture is on screen" — asked by a presenter's flight home, which has to
    /// dissolve that picture away when it is landing somewhere else.
    ///
    /// ⚠️ A VIDEO PAGE ANSWERS THIS, and the reason it once did not was never
    /// about video.
    ///
    /// `configure(kind:)` empties this image view for `.video` and routes the
    /// poster to the surface instead, so the single-attachment branch below
    /// returned nil — not because a player's frames are unreachable, but
    /// because the picture had moved to the one place this was not looking.
    /// A video page inside a CAROUSEL never had the gap, which is what gave it
    /// away.
    ///
    /// So the surface is asked too: `currentStill` is the decoded frame it is
    /// showing, or the poster it is showing before one arrives. A page that
    /// dismisses toward a marker now carries the picture the viewer was
    /// actually looking at, instead of leaving the window to clip the live page.
    ///
    /// Still nil for a TEXT page, which has no picture of any kind — that nil
    /// is meaningful and every caller is written around it.
    var renderedStill: UIImage? {
        if showsCollection {
            // ⚠️ AND A COLLECTION'S VIDEO PAGE IS THE SAME QUESTION. Its
            // `renderedCover` is that page's THUMBNAIL — the right answer for a
            // still page and a frame-0 freeze for a playing one, which now
            // matters more than it did: a non-nil still makes the stand-in an
            // opaque replacement for the page, so the wrong picture is not a
            // degraded blend any more, it is the whole window.
            //
            // Only an EXISTING surface is asked. `surface(forPage:)` mints one,
            // and minting a playback surface to read a picture off it would
            // start a second decode for a page nobody is going to watch.
            if let frame = currentPageSurface?.currentStill { return frame }
            return carousel?.renderedCover
        }
        return imageView.image ?? renderView.currentStill
    }

    /// The stream the current PAGE carries, nil when it is a still or when this
    /// card is not drawing a collection at all.
    var currentPageVideoURL: URL? {
        showsCollection ? carousel?.currentPageVideoURL : nil
    }

    /// How many pages the collection has.
    var pageCount: Int { showsCollection ? (carousel?.pageCount ?? 0) : 0 }

    /// Readies a surface for a page the viewer is not on: minted, given THAT
    /// page's cover to show while the stream fills, and hung on the page.
    ///
    /// The poster is the load-bearing part. A surface hosted with none is a
    /// black rectangle over the photograph until the first frame lands, which
    /// is a worse defect than the delay this exists to remove.
    func prepareSurface(forPage page: Int) -> VideoRenderView {
        let view = surface(forPage: page)
        view.setPoster(carousel?.cover(onPage: page))
        view.translatesAutoresizingMaskIntoConstraints = true
        view.isHidden = false
        carousel?.host(view, onPage: page)
        return view
    }

    /// The pages carrying a stream — the retention window's domain.
    var videoPageIndices: [Int] {
        showsCollection ? (carousel?.videoPageIndices ?? []) : []
    }

    /// The stream on a given page, for a caller reconciling a retained clip
    /// against what its surface is actually holding.
    func videoURL(onPage page: Int) -> URL? { carousel?.videoURL(onPage: page) }

    /// Moves the playback surface onto the page the viewer is looking at.
    ///
    /// ⚠️ `renderView` is THE WATCHED PAGE'S surface, and everything that makes
    /// a hero flight carry live video works by identity on it: the flight
    /// attaches a sibling alongside it, a dismissal donates it, a landing adopts
    /// it, a cancelled grab reclaims it. That is why the retained neighbours are
    /// separate objects that never fly — the flying one is only ever the one
    /// under the viewer, and it is re-pointed between page changes rather than
    /// re-parented from page to page.
    func hostRenderViewOnCurrentPage() {
        guard let carousel, !carousel.isHidden else { return }
        renderView = surface(forPage: currentPage)
        renderView.translatesAutoresizingMaskIntoConstraints = true
        renderView.isHidden = false
        carousel.host(renderView, onPage: currentPage)
    }

    // MARK: - Retained clips

    /// A surface for every clip this card is keeping warm, keyed by page.
    ///
    /// ⚠️ ONE PER PAGE, and that is the whole of the frozen-frame behaviour. A
    /// single surface walked from page to page means the page it leaves falls
    /// back to its poster — the cut reported as "the thumbnail comes back". A
    /// page that keeps its own surface keeps its last decoded frame and its
    /// playhead, so coming back is free and looks like nothing happened.
    ///
    /// Bounded by `CarouselRetentionWindow`, never by the size of the gallery.
    private var pageSurfaces: [Int: VideoRenderView] = [:]

    /// The surface for a page, minted on first use.
    /// The surface the page on screen is ALREADY rendering into, if any.
    ///
    /// Deliberately not `surface(forPage:)` below, which mints one: a caller
    /// asking "what is drawing right now" must not start a second decode by
    /// asking.
    var currentPageSurface: VideoRenderView? {
        guard showsCollection, let page = carousel?.currentPage else { return nil }
        return pageSurfaces[page]
    }

    func surface(forPage page: Int) -> VideoRenderView {
        if let existing = pageSurfaces[page] { return existing }
        // The first page to ask inherits the card's OWN surface rather than
        // minting a second one: a single-attachment post and a collection whose
        // page is a clip are the same picture, and a landing that adopted the
        // card's view before the carousel existed must still find it.
        //
        // The condition is "is the card's surface still unclaimed", not "is
        // this page zero" — after the window drops a page and the viewer
        // returns to it, page identity says nothing about who holds what.
        let claimed = pageSurfaces.values.contains { $0 === renderView }
        let view = claimed ? VideoRenderView() : renderView
        #if DEBUG
        view.debugLabel = "feed-p\(page)"
        #endif
        pageSurfaces[page] = view
        return view
    }

    /// The pages currently holding a surface.
    var surfacedPages: [Int] { pageSurfaces.keys.sorted() }

    /// Keeps the named pages' surfaces and gives up every other, reporting the
    /// ones dropped so the caller can end their playback.
    ///
    /// ⚠️ The card does not stop players — it does not own the pool. It reports
    /// what it let go of and the cell ends those, which is the same division
    /// that keeps playback ownership out of this file by construction.
    /// - Parameter sparing: a surface to keep whatever the window says, or nil.
    ///
    ///   ⚠️ EXPLICIT, because as an implicit rule it was an off-by-one. This
    ///   used to spare `renderView` unconditionally — but the window is applied
    ///   before `renderView` is re-pointed, so what it actually spared was the
    ///   page the viewer had just LEFT. One clip beyond the budget survived
    ///   every page change, and the bound the whole design rests on was not a
    ///   bound. Caught by restoring the regression, not by reading the code:
    ///   the falsifying run reported two players where the disabled window
    ///   should have allowed one.
    @discardableResult
    func retainSurfaces(onPages pages: [Int],
                        sparing: VideoRenderView? = nil) -> [VideoRenderView] {
        let kept = Set(pages)
        var dropped: [VideoRenderView] = []
        for (page, view) in pageSurfaces where !kept.contains(page) {
            guard view !== sparing else { continue }
            carousel?.evictSurface(onPage: page)
            view.removeFromSuperview()
            pageSurfaces[page] = nil
            dropped.append(view)
        }
        return dropped
    }

    /// Hangs every retained clip on its own page, so a neighbour holds its
    /// frozen frame instead of its poster while the viewer is elsewhere.
    func hostRetainedSurfaces() {
        guard let carousel, !carousel.isHidden else { return }
        for (page, view) in pageSurfaces {
            view.translatesAutoresizingMaskIntoConstraints = true
            view.isHidden = false
            carousel.host(view, onPage: page)
        }
    }

    /// Gives up every retained surface but the watched one — a full teardown,
    /// for reuse and for the end of playback.
    ///
    /// ⚠️ The watched one is SPARED here on purpose. It is the surface a
    /// single-attachment post draws on, pinned to the card since `init`; taking
    /// it away would leave the next video post with nowhere to draw, and only
    /// a landing ever puts it back. Its player is stopped by the caller, which
    /// is the part that actually has to happen.
    @discardableResult
    func releaseRetainedSurfaces() -> [VideoRenderView] {
        retainSurfaces(onPages: [], sparing: renderView)
    }

    /// Whether the surface is already hanging in the page being looked at.
    var hostsRenderViewOnCurrentPage: Bool {
        carousel?.hostsSurfaceOnCurrentPage(renderView) ?? false
    }

    /// Takes the surface off whatever page holds it and hides it.
    ///
    /// ⚠️ Used when playback genuinely ENDS, not when the viewer pages away — a
    /// clip left on its own page keeps its last frame, and taking the surface
    /// off puts the page's thumbnail back.
    func releaseRenderViewFromPages() {
        carousel?.evictHostedSurface()
        renderView.isHidden = true
        #if DEBUG
        if LaunchArgument.carouselAudit.isPassed() {
            print("[audit] hide by releaseRenderViewFromPages")
        }
        #endif
    }

    /// Moves to a page, when the indicator asks. A no-op for a post with no
    /// collection, which is the honest answer rather than a crash.
    func setPage(_ index: Int, animated: Bool = true) {
        #if DEBUG
        debugPageRequests.append((page: index, animated: animated))
        #endif
        carousel?.setPage(index, animated: animated)
    }

    #if DEBUG
    /// The last page instruction and how it was to be MADE.
    ///
    /// ⚠️ The decision, not the motion, and the difference is not a shortcut: a
    /// scroll view with no window applies an animated offset immediately, so a
    /// spec that watched the pages would find a turn and a jump identical and
    /// pass whichever rule it was given. What is worth pinning here is the
    /// choice the cell makes; the easing is UIKit's.
    private(set) var debugPageRequests: [(page: Int, animated: Bool)] = []

    func debugClearPageRequests() { debugPageRequests = [] }
    #endif

    private func makeCarousel() -> MediaCarouselView {
        let view = MediaCarouselView(style: .page)
        // Each page frames itself by the same rule as a single picture; the
        // grid's `.card` carousels never hear of it and keep filling.
        view.pageFraming = SnapMediaAspect.presentation(for:)
        // The side list (#1425) waits for a leftward drag past the last
        // photo, or born at the trailing edge.
        view.yieldsLeftwardDrags = true
        view.onPageChanged = { [weak self] page in
            // The failure mark and the bar's mirror belong to the page in front of the viewer.
            self?.refreshFailureView()
            self?.refreshCollectionMirror(pageChanged: true)
            self?.onPageChanged?(page)
        }
        view.onScrollPosition = { [weak self] position in self?.carouselScrolled(to: position) }
        // A page's cover drawn, or failed: the loader over it comes down, and
        // a failure shows its way out.
        view.onPageCover = { [weak self] _ in
            self?.refreshFailureView()
            self?.refreshCollectionMirror()
            self?.onPictureLoadingChange?()
        }
        // Below nothing — it is the media, and everything else on the page is
        // layered over the card by the cell.
        insertSubview(view, aboveSubview: imageView)
        view.pin(to: self)
        carousel = view
        return view
    }

    private(set) var carousel: MediaCarouselView?

    func setPoster(_ image: UIImage?) {
        renderView.setPoster(image)
        posterImage = image
        applyFraming()
        logMediaState(image == nil ? "setPoster(nil)" : "setPoster(image)")
    }

    /// Traces every mutation of the media area under `-media-log`.
    ///
    /// A black media area is always some combination of: the image view empty
    /// or hidden, the render surface hidden, its poster cleared, its layer
    /// flushed. Reasoning about which from the code has now been wrong three
    /// times in a row on this issue, so this prints the whole state on every
    /// change and lets the sequence say what happened. The gap to look for is a
    /// long interval between a clearing call and the call that refills it.
    private func logMediaState(_ event: String) {
        #if DEBUG
        guard LaunchArgument.mediaLog.isPassed() else { return }
        print(String(format: "[media] %.3f %-22@ image=%@ imageHidden=%@ framing=%@ aspect=%@ backdrop=%@ | render %@",
                     CACurrentMediaTime(), event,
                     imageView.image == nil ? "nil" : "set",
                     imageView.isHidden ? "Y" : "N",
                     String(describing: currentFraming),
                     currentFramingAspect.map { NSCoder.string(for: $0) } ?? "-",
                     currentBackdrop == nil ? "none" : "drawn",
                     renderView.debugSurfaceState))
        #endif
    }
    /// Whether the photo surface has something on screen — the landing
    /// trace's readiness signal for an image page.
    /// Whether the media area has real pixels on screen — the signal the hero
    /// landing waits on before revealing the page and unmounting the flight
    /// card.
    ///
    /// ⚠️ A COLLECTION answers from the carousel, and forgetting that is the
    /// most expensive line of the whole feature.
    ///
    /// `showCollection` hides `imageView` and never fills it, so the original
    /// `image != nil && !isHidden` was permanently FALSE for every collection.
    /// The landing has a timeout behind that check, so it fired instead: the
    /// flight card stayed on screen for about three seconds, and the page —
    /// with its comment ticker and its page indicator — appeared only when the
    /// wait gave up. Measured headless at 3.2s, and reported as "a huge delay
    /// before the post is fully operational, the comments and the indicator
    /// arrive well after".
    ///
    /// Nothing was late. Everything was built on time behind a view held at
    /// alpha zero, which is why the two arrived together and why the chip's own
    /// log showed it configured, unhidden and materialized 1.5s BEFORE the page
    /// was visible. A readiness signal that a new presentation silently fails
    /// does not report a problem; it waits.
    var isImageReady: Bool {
        if let carousel, !carousel.isHidden { return carousel.renderedCover != nil }
        return imageView.image != nil && !imageView.isHidden
    }

    // MARK: - No transform. Ever.
    //
    // THE MEDIA IS STATIC, at `.identity`, for the whole life of the cell.
    // A Ken Burns drift used to live here — an 8s linear zoom to 1.12× on
    // the photo, started on activation — and it was the last thing scaling
    // this surface. It came from Phase 1, as visible proof that the
    // activation seam fired at all, back when video could not yet play; the
    // player has made that point for a long time now.
    //
    // What it cost was the engagement's transition. The comments have to
    // read over a STILL background, so engaging had to stop the drift — a
    // snap back from wherever the zoom had reached — and disengaging
    // restarted it, which began an 8s zoom inside the transition's own
    // animation block. From the reader's side that is the media scaling as
    // the comments open and close: not a designed motion, a side effect of
    // one state having to undo another's transform.
    //
    // Nothing sets a transform on these surfaces now, so there is no state
    // to reset, nothing to gate on `isCommentsEngaged`, and no path that
    // can strand a scale. The two `.identity` assignments at build time are
    // the whole story.
}

/// The live band asks the CARD whether it may follow its surface, which adds
/// the one thing a surface cannot know: that it is still this card's. A
/// surface donated to a hero flight is in a window and drawing, and a band that
/// went on following it would be redrawing a page nobody is looking at from a
/// layer that has left — and holding that surface's frames a refresh early.
extension SnapMediaCardView: LiveBackdropFrameSource {
    var isShowingLiveFrames: Bool {
        renderView.isDescendant(of: self) && renderView.isShowingLiveFrames // a collection's page hosts it
    }
}
