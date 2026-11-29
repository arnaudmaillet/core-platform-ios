import CoreModels
import DesignSystem
import MapKit
import MediaCore
import MediaPlayback
import PostGrid
import UIKit
import VoiceKitUI

/// A marker that can say whether it has anything to show yet.
///
/// ⚠️ THE MAP ADDS ANNOTATIONS FIRST AND FETCHES THEIR PICTURE SECOND, never
/// awaited: the reconcile ends in one unconditional `addAnnotations`, and the
/// only fetch is inside `configure`, which MapKit reaches later through
/// `viewFor` and which fires detached tasks reporting to nobody. Between the
/// two the marker is a bare square. This is the report that was missing, and
/// `MapAnnotationPop` holds a marker at zero until it arrives.
@MainActor
protocol MapMarkerDressing: MKAnnotationView {
    /// Whether the marker is showing a picture of its post — a sheet, a cover,
    /// or a face that needs neither.
    var isDressed: Bool { get }
    /// Fired once, the first time `isDressed` becomes true after a `configure`.
    var onDressed: (() -> Void)? { get set }
}


/// A custom pin: the post's `thumbnail_url` rendered as a small rounded square
/// on the map surface (UX req #1), its exact center anchored on the coordinate.
/// A text-only post has no cover, so its marker wears `PinCardView`'s symbol
/// face instead: a smaller 44pt CIRCLE, sized and shaped by the face itself
/// (`applyFace`), so text posts read as lighter punctuation between the
/// photographs rather than as equal-weight squares.
/// The face itself is a `PinCardView` — the same component the hero transition
/// flies — so the pin and the flight card are twins by construction.
/// No play badge: a video marker says it moves by moving (its preview sheet),
/// and its bottom-right corner belongs to the place badge.
final class MapAnnotationView: MKAnnotationView, MapVideoHost, MapMarkerDressing {
    static let reuseIdentifier = "MapAnnotationView"

    /// The LARGEST a marker gets — a media pin's square. Text markers are
    /// smaller (`PinCardView.Face.text.side`), so this stays the right number
    /// for anything sizing a worst case: the cluster grid's collision cell and
    /// the overlap guarantee both depend on it bounding every marker.
    static let side: CGFloat = PinCardView.Face.media.side

    /// The pin's face; also the exact blueprint of the flying card.
    let card = PinCardView(frame: CGRect(x: 0, y: 0, width: side, height: side))
    #if DEBUG
    private var representedKind = "-"
    #endif
    // The cover's and the text pin's author's loads are the card's media
    // slots (`PinCardView.coverSlot`, `loadTextAvatar`, #1505): a cache hit
    // drawn in the configure pass — the marker arrives dressed and pops at
    // once — a recycled view cancelling the load in flight, a late answer for
    // another pin landing nowhere, and the bone where a picture is late.
    /// Separate from the cover's load: a media pin loads its COVER and its PREVIEW,
    /// and one task handle for two loads cancels whichever started first.
    private var previewTask: Task<Void, Never>?
    /// Separate again, and for the same reason `previewTask` is: an icon pin now
    /// loads its ICON and, underneath it, its AUTHOR — the floor the card falls
    /// back to when the artwork never arrives. Sharing one task between them
    /// would have the second assignment cancel the first, and which one lost
    /// would depend on which resolved faster.
    private var iconTask: Task<Void, Never>?
    /// Guards against a slow image load landing on a recycled view.
    private var representedID: PostID?
    /// The pin this view is currently showing, so `isDressed` can ask what face
    /// it wears without the caller having to pass one back in.
    private var representedPin: MapPin?

    /// Set by the view controller so the view can fetch its own thumbnail.
    var imagePipeline: ImagePipeline?

    /// Live-preview surface, overlaid on the thumbnail and shown only while this
    /// pin is one of the ≤3 the `MapVideoPlaybackCoordinator` has chosen to play.
    var videoRenderView: VideoRenderView { card.videoRenderView }

    /// The loaded cover image, handed to the hero transition to fly.
    var heroImage: UIImage? { card.imageView.image }

    /// Invoked when MapKit recycles this view, so the coordinator can return any
    /// player bound to it to the pool before it's reused for another pin.
    var onReuse: (() -> Void)?

    /// See `MapMarkerDressing`. A media marker is dressed once it has a
    /// picture; every other face carries its own — a text pin's glyph and an
    /// icon pin's disc are the resting appearance, not a placeholder.
    var isDressed: Bool {
        guard let pin = representedPin else { return false }
        guard PinCardView.Face.of(pin) == .media else { return true }
        return card.wornPreview != nil || card.imageView.image != nil
    }

    var onDressed: (() -> Void)?

    /// Called at the end of every path that can dress the card. Fires at most
    /// once per `configure`, and only when there is something to see.
    private func reportDressed() {
        guard isDressed, let report = onDressed else { return }
        onDressed = nil
        report()
    }

    /// Fired the instant the pin is tapped — see `installInstantTap`.
    var onSelect: (() -> Void)?

    /// Fired when the marker comes back from being hidden — a flight or a
    /// reveal window conceals it for as long as its twin is in the air.
    ///
    /// ⚠️ MapKit's collisions ignore a hidden view, so while the marker was
    /// away a lower-priority annotation it had been covering (an empty
    /// country's flag disc) won its place — and MapKit does not take it back
    /// when the marker returns, only at the next region change. Filmed: a
    /// closed flight landed its marker under Andorra's disc. The host uses
    /// this to make what overlaps the marker give way again
    /// (`CountryLayer.giveWay(to:)`).
    var onReappear: ((MKAnnotationView) -> Void)?

    override var isHidden: Bool {
        didSet { if oldValue, !isHidden { onReappear?(self) } }
    }

    /// Reveals the live-preview surface over the thumbnail (playback is attached
    /// by the coordinator via `videoRenderView`). Seeds the render view's poster
    /// with the already-loaded thumbnail so the pin shows the still image — not a
    /// black frame — until the clip's first frame is ready.
    func beginVideoPreview() {
        card.videoRenderView.setPoster(card.imageView.image)
        card.videoRenderView.isHidden = false
    }

    /// Hides the preview and clears it back to the still thumbnail.
    func endVideoPreview() {
        card.videoRenderView.isHidden = true
        card.videoRenderView.setPoster(nil)
    }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // No `clusteringIdentifier`: `MapClusterEngine` computes the grouping,
        // so MapKit must not run its own clustering pass over these markers.
        // A plain square whose center sits exactly on the coordinate (no tail):
        // `centerOffset` stays zero so the marker doesn't drift on pan/zoom.
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        centerOffset = .zero
        backgroundColor = .clear
        buildLayout()
        // No marker moves on the calm map (#2599, #2610).
        MapCalmMotion.still(card)
        installInstantTap(target: self, action: #selector(handleTap))
        card.coverSlot.onChange = { [weak self] image in self?.coverChanged(image) }
    }

    /// The cover drew a picture — the wire's thumbnail, or a preview sheet's
    /// frame zero, which outranks it.
    private func coverChanged(_ image: UIImage) {
        reportDressed()
        // If a live preview started before the thumbnail finished loading,
        // give it a poster now so the pin shows the still until the first
        // video frame — instead of a black square.
        if !card.videoRenderView.isHidden {
            card.videoRenderView.setPoster(image)
        }
    }

    @objc private func handleTap() { onSelect?() }

    /// A finger landed on the marker — before the tap is recognised, which is
    /// only on touch-up (#646). Intent enough to start the post's page player.
    var onTouchDown: (() -> Void)?
    /// The touch ended (`cancelled`: the map took it as a pan or pinch).
    var onTouchEnd: ((_ cancelled: Bool) -> Void)?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesBegan(touches, with: event)
        onTouchDown?()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesEnded(touches, with: event)
        onTouchEnd?(false)
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        super.touchesCancelled(touches, with: event)
        onTouchEnd?(true)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func buildLayout() {
        addSubview(card)

        // A soft drop shadow lifts the pin off the map tiles (the card clips,
        // so the shadow must live on this outer, non-clipping layer).
        PinCardView.applyPinShadow(to: layer)
        applyFace(.media)
    }

    /// Wears `face`: its shape AND its size. A text marker is a smaller circle,
    /// so the annotation view itself resizes — `bounds`, not `frame`, because
    /// MapKit owns the center (it re-anchors the view on the coordinate every
    /// layout pass, and `centerOffset` stays zero so the marker never drifts).
    ///
    /// Not animated: sizing happens on configure, which for a given marker
    /// runs once per post — the arrival is choreographed by
    /// `MapAnnotationPopChoreographer` on top of whatever size this settles.
    /// The ONE place icon artwork is put on the card.
    ///
    /// ⚠️ The shadow lives on THIS view's layer, not on the card, so the card
    /// cannot keep it honest by itself — and the art arrives on the other side
    /// of `applyFace`. A pin faces (shadow computed) and only then strips and
    /// re-dresses the icon; reading `card.wornIcon` inside `applyFace` therefore
    /// reads the RECYCLED view's previous art and is never revisited when the
    /// real art lands. Routing every write through here is what makes "no
    /// shadow under an icon, the text marker's lift under a bare one" true at
    /// every instant rather than at one.
    /// ⚠️ AN EMOTE MARKER WAITING FOR ITS EMOTE IS NOT THERE (#1504): it
    /// draws nothing (`PinCardView.isAwaitingIcon`), so it takes no tap either —
    /// a touch on the empty map there must not open a post.
    override func point(inside point: CGPoint, with event: UIEvent?) -> Bool {
        guard !card.isAwaitingIcon else { return false }
        // The featured marker's bubble is the marker's too: a tap anywhere on
        // it opens the post (the text bubble, #2203, the owner, 2026-11-09).
        if let bubble = featuredHalo.bubbleHitFrame, bubble.contains(point) { return true }
        return super.point(inside: point, with: event)
    }

    func applyIconArt(_ art: (art: AnimatedIconArt, phase: Int)?) {
        card.setIcon(art)
        PinCardView.applyPinShadow(to: layer, face: card.face, hasArt: art != nil)
    }

    private func applyFace(_ face: PinCardView.Face) {
        let side = face.side
        if bounds.width != side {
            bounds = CGRect(x: 0, y: 0, width: side, height: side)
        }
        // ⚠️ BOUNDS AND CENTRE, NOT `frame`: a featured card wears a
        // transform (grown, slid to its bubble's left end), and a frame set
        // under a transform erases it — the marker jumped back to the middle
        // of its bubble when a fast zoom changed the group's face.
        card.bounds = CGRect(origin: .zero, size: bounds.size)
        card.center = CGPoint(x: bounds.midX, y: bounds.midY)
        card.setFace(face)
        // ⚠️ RE-APPLIED per face, not set once at init: these views are
        // recycled across faces, so a card that last wore an icon (no shadow)
        // would hand that setting to the photograph that dequeues it next.
        PinCardView.applyPinShadow(to: layer, face: face, hasArt: card.wornIcon != nil)
    }

    /// Renders the pin's thumbnail — or, for a text-only post, the symbol face
    /// instead of a cover.
    func configure(
        with pin: MapPin, dress: MapMarkerDress = .neutral, imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)? = nil, previewCatalog: AnimatedIconCatalog? = nil,
        showsVoice: Bool = VoicePostDisplay.areDrawn, showsEmbed: Bool = PostEmbeds.areDrawn
    ) {
        self.imagePipeline = imagePipeline
        // ABOVE the guard, like the cluster's: an unlock changes the dress of
        // a pin whose post — and so everything below — is unchanged.
        applyDress(dress)
        // A voice pin is a text pin with the mic (#2208); a showcase's, with
        // the channel's megaphone (#2216), which outranks it. Cheap sets.
        let channel = pin.wearsChannelMark(showsEmbed: showsEmbed) ? pin.embed?.channel : nil
        applyVoiceMark(channel == nil && pin.wearsVoiceMark(showsVoice: showsVoice) ? pin.voice : nil)
        applyChannelMark(channel)
        // Idempotent: a reconcile re-configures every surviving marker, so a
        // marker already showing this post must be left exactly as it is —
        // blanking and re-fetching an unchanged thumbnail is what flashes it.
        #if DEBUG
        if representedID == pin.postID { MapChurnCounters.skipped += 1 } else { MapChurnCounters.bound += 1 }
        #endif
        guard representedID != pin.postID else { return }
        representedID = pin.postID
        representedPin = pin
        #if DEBUG
        representedKind = switch pin.kind {
        case .video: "video"
        case .photo: "photo"
        case .text: "text"
        }
        #endif
        // Set on every configure, not only for text: this view is recycled, so
        // a media pin dequeuing a view that last wore the text face has to take
        // it off again — and get its square back.
        applyFace(PinCardView.Face.of(pin))

        iconTask?.cancel()
        // ⚠️ THE COVER FIRST, before the preview sheet: a sheet's frame zero is
        // handed to the cover as a parked frame, which outranks the wire's
        // thumbnail still loading — and only within the item begun here.
        // The same pin again is a reconfigure, and keeps what it has.
        if !pin.isText, let url = pin.thumbnailURL {
            card.coverSlot.load(url, pipeline: imagePipeline, item: pin.postID)
        } else {
            card.resetCover()
        }
        // ⚠️ CLEARED ON EVERY CONFIGURE, like the cover above it: this view is
        // recycled, and a text marker dequeuing a view that last wore somebody
        // else's face would show that face until its own arrived.
        card.setTextAvatar(nil)
        applyIconArt(nil)
        card.setPreviewSheet(nil)

        // A media pin may carry a baked preview of its own footage. It sits OVER
        // the cover rather than replacing it: the cover is what shows while the
        // sheet loads, and what remains under Reduce Motion.
        if pin.hasPreviewSheet, let previewCatalog, let sheetID = pin.previewSheetID {
            let phase = pin.iconPhase
            if let art = previewCatalog.cached(sheetID) {
                card.setPreviewSheet((art, phase))
            } else {
                let id = pin.postID
                previewTask = Task { [weak self] in
                    guard let art = try? await previewCatalog.art(for: sheetID) else { return }
                    guard let self, self.representedID == id else { return }
                    self.card.setPreviewSheet((art, phase))
                    self.reportDressed()
                }
            }
        }

        // An icon outranks the author's face: it is what the author CHOSE to
        // say about this post, where the avatar is only who they are.
        //
        // ⚠️ The synchronous peek first. An `await` here is a stall under the
        // finger during a pan, and it is also what would make the hero flight's
        // frame zero miss — the flying card is built from what the marker is
        // wearing at staging time, so an icon still in flight is an icon the
        // transition cannot copy.
        if pin.hasAnimatedIcon, let iconCatalog, let iconID = pin.animatedIconID {
            let phase = pin.iconPhase
            if let art = iconCatalog.cached(iconID) {
                // In hand: the floor is never seen, so spend nothing on it.
                applyIconArt((art, phase))
                return
            }
            let id = pin.postID
            iconTask = Task { [weak self] in
                // No art to be had: the marker stays unshown (#1504).
                guard let art = try? await iconCatalog.art(for: iconID) else { return }
                guard let self, self.representedID == id else { return }
                self.applyIconArt((art, phase))
            }
            // ⚠️ NO `return` HERE ANY MORE. An icon pin IS a text post, so it
            // falls through to the author load below — that avatar (or the
            // glyph without one) is the FLOOR the card shows while the artwork
            // is in flight, and keeps showing if it never lands. Returning here
            // is what left a failed icon drawing nothing at all.
        }

        // A text pin has no cover to fetch — it wears its AUTHOR instead, when
        // the pin knows one. Nil is the ordinary answer in production until
        // `RadarPin` carries an author (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`),
        // and the glyph is what the face shows without it.
        if pin.isText, let avatar = pin.authorAvatarURL {
            card.loadTextAvatar(avatar, pipeline: imagePipeline)
            return
        }
        // ⚠️ A PIN WITH A PREVIEW FETCHES THE COVER AND HOLDS IT BACK — begun
        // above, before the sheet. The wire's still for a video post is its
        // own clip's frame zero, the same picture the sheet opens on, so the
        // ladder is honest: the sheet wins where it lands (its frame zero is
        // parked on the cover), the thumbnail stands in where it does not —
        // the THIRD RUNG a pin whose sheet never resolves falls to, rather
        // than its black ground (filmed once as black squares on the map).
    }

    #if DEBUG
    /// Whether this marker is currently wearing baked artwork.
    var wearsAnimatedIcon: Bool { card.wornIcon != nil }

    /// Whether this marker is DRESSED in its preview sheet — which is a
    /// different question from whether the sheet is advancing, and the one the
    /// HUD needs. A paused or off-screen marker wears its sheet and animates
    /// nothing.
    var wearsPreviewSheet: Bool { card.wornPreview != nil }
    var debugFaceName: String { card.debugFaceName }
    /// The pin's KIND, which the face hides: a photo and a video both wear
    /// `.media`, and telling them apart is the whole question when asking
    /// whether the map's corpus reaches it in thirds.
    var debugKindName: String { representedKind }

    /// The live-preview surface, for the debug readout.
    var videoSurface: VideoRenderView { card.videoRenderView }
    var isPlayingPreviewSheet: Bool { card.isPlayingPreviewSheet }

    /// A fingerprint of what the RENDER SERVER is presenting for this icon.
    ///
    /// Read from `presentation()`, never the model layer: the model keeps its
    /// resting value for the whole animation, so probing it would report a
    /// frozen icon as a running one.
    var presentedIconTick: Double? { card.presentedIconTick }
    var presentedPreviewTick: Double? { card.presentedPreviewTick }
    #endif

    /// Re-installs this marker's icon playback under the current motion policy.
    ///
    /// Unconditional: the policy can move in either direction, and a guard that
    /// checks "is it already animating" only ever handles one of them.
    func redressIcon() {
        card.reinstallIconPlayback()
        card.reinstallPreviewPlayback()
    }

    // MARK: - Featured (#2203, any post since #2610)

    /// The marker the map's featured post speaks for (`MapFeaturedHalo`).
    let featuredHalo = MapFeaturedHalo()
    var isFeatured: Bool { featuredHalo.isFeatured }

    func setFeatured(_ featured: Bool, animated: Bool) {
        guard featured != isFeatured else { return }
        zPriority = featured ? .max : .defaultUnselected
        // A media marker grows instead of opening a bubble (#2610).
        featuredHalo.set(featured, card: card, in: self, animated: animated, grows: card.face == .media)
    }

    func setBubble(_ content: MapTextBubbleView.Content?, animated: Bool) {
        featuredHalo.setBubble(content, card: card, in: self, animated: animated, imagePipeline: imagePipeline)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        // ⚠️ A CONCEALED MARKER CAN BE RETIRED WHILE CONCEALED. A flight hides
        // the tapped marker with `isHidden`; a query landing while the feed is
        // up can retire its annotation, and every restore looks the view up
        // by annotation, which is gone. The view then came back from the pool
        // invisible and untappable for whatever pin dequeued it.
        isHidden = false
        // Pop state is per-APPEARANCE, not per-view: a marker retired mid-fade
        // goes back to the pool at alpha 0 and half scale, and the next pin to
        // dequeue it would be invisible until something happened to animate it
        // again. `MapAnnotationPopChoreographer` re-poses every view it pops
        // in, but a view can also be dequeued for a pin that never pops.
        alpha = 1
        transform = .identity
        featuredHalo.reset(card: card)
        zPriority = .defaultUnselected
        onSelect = nil
        onReuse?()
        onReuse = nil
        endVideoPreview()
        previewTask?.cancel()
        previewTask = nil
        representedID = nil
        card.setPreviewSheet(nil)
        card.resetCover()
        // Cleared HERE as well as on configure. An animating icon left under a
        // photograph is worse than a stale avatar: it moves.
        applyIconArt(nil)
        card.setTextAvatar(nil)
        applyVoiceMark(nil)
        applyChannelMark(nil)
        applyDress(.neutral)
        applyFace(.media)
    }

    /// The voice's mark on a text marker, and what VoiceOver adds for it
    /// (#2208) — nil takes both away.
    private func applyVoiceMark(_ voice: PostVoice?) {
        card.setVoiceMark(voice != nil)
        accessibilityValue = voice.map {
            VoiceView.accessibilityLabel(role: .post(author: nil), senderName: nil, duration: $0.duration, unplayed: false)
        }
    }

    /// A showcase's mark on a text marker, and what VoiceOver adds for it
    /// (#2216): "Channel Harbour notes, 12.4K subscribers". A mark takes no
    /// touch: the marker's tap opens the post, as any text pin's.
    private func applyChannelMark(_ channel: ChannelEmbed?) {
        card.setChannelMark(channel != nil)
        guard let channel else { return }
        accessibilityValue = ChannelEmbedCopy.accessibilityLabel(ChannelEmbedLocalState.applied(to: channel))
    }

    #if DEBUG
    var debugWearsVoiceMark: Bool { card.debugWearsVoiceMark }
    var debugWearsChannelMark: Bool { card.debugWearsChannelMark }
    #endif

    /// See `MapClusterAnnotationView.applyDress`. A local lone pin speaks for
    /// no place, so all it wears beyond the neutral ring is the lock; a band's
    /// group of one wears its place's dress (`MapAnnotation.hierarchyKind`).
    private func applyDress(_ dress: MapMarkerDress) {
        card.setDress(dress)
        displayPriority = dress.isLocked ? MapMarkerDress.lockedPriority : .required
        accessibilityHint = dress.isLocked ? "Locked country. Shows how to unlock it" : nil
    }
}

/// A lone pin's marker is the calm map's and the featured post's (#2599,
/// #2610), through the canvas.
extension MapAnnotationView: MapFeaturingMarker {}
