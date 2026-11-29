import CoreModels
import DesignSystem
import LaunchArguments
import MapKit
import MediaCore
import MediaPlayback
import PostGrid
import UIKit
import VoiceKitUI

/// A cluster of overlapping / co-located pins, rendered to look exactly like a
/// single post pin: the same rounded, center-anchored square showing its
/// representative's `thumbnail_url` — or the smaller symbol circle, when that
/// representative is a text post. The representative is kind-neutral (the
/// lowest id), so a group holding both wears whichever its first post is.
/// MapKit's default count bubble is deliberately not used. Its tap opens a snap feed seeded with all the cluster's member post
/// ids — already held client-side, so no extra round-trip.
///
/// The face is a `PinCardView` — the same component the single pin renders and
/// the hero transition flies — so pin, cluster, and flight card are twins by
/// construction, with no per-surface styling constants left to drift.
final class MapClusterAnnotationView: MKAnnotationView, MapVideoHost, MapMarkerDressing {
    static let reuseIdentifier = "MapClusterAnnotationView"
    /// Match the individual pin exactly.
    private static let side = MapAnnotationView.side

    /// The cluster's face; also the exact blueprint of the flying card.
    let card = PinCardView(frame: CGRect(x: 0, y: 0, width: side, height: side))
    // The representative's cover and author loads are the card's media slots
    // (`PinCardView.coverSlot`, `loadTextAvatar`, #1505), as the lone pin's: a
    // cache hit drawn in the configure pass, a re-dress cancelling the load
    // in flight, a late answer for an older face landing nowhere, and the
    // bone where a picture is late.
    /// Guards a slow load against reuse (clusters have no stable id, so key on
    /// the URL being shown).
    private var representedURL: URL?
    /// The face currently worn. Tracked separately because `representedURL` is
    /// `nil` for EVERY text representative: keying idempotence on the URL alone
    /// would read "already showing that" when the cluster had in fact just
    /// swapped between a text representative and a cover-less media one.
    private var representedFace: PinCardView.Face?
    /// The author face this marker is showing — part of the idempotence key,
    /// because a text cluster's URL and face cannot tell two groups apart.
    private var representedAvatar: URL?
    private var representedIcon: String?
    private var iconCatalog: (any AnimatedIconProviding)?
    private var previewCatalog: AnimatedIconCatalog?
    private var representedPreview: String?
    private var previewTask: Task<Void, Never>?
    /// The icon fetch, held apart from the cover's load because an icon-led group now
    /// loads its icon AND the representative's avatar underneath it — the floor
    /// the card falls back to when the artwork never lands. One handle for both
    /// would let whichever resolved second cancel the first.
    private var iconTask: Task<Void, Never>?

    /// The loaded cover image, handed to the hero transition to fly.
    var heroImage: UIImage? { card.imageView.image }

    /// See `MapMarkerDressing`. A media face is dressed once it has a picture;
    /// every other face carries its own resting appearance.
    var isDressed: Bool {
        guard representedFace == .media else { return true }
        return card.wornPreview != nil || card.imageView.image != nil
    }

    var onDressed: (() -> Void)?

    private func reportDressed() {
        guard isDressed, let report = onDressed else { return }
        onDressed = nil
        report()
    }


    /// Fired the instant the cluster is tapped — see `installInstantTap`.
    var onSelect: (() -> Void)?

    /// See `MapAnnotationView.onReappear`.
    var onReappear: ((MKAnnotationView) -> Void)?

    override var isHidden: Bool {
        didSet { if oldValue, !isHidden { onReappear?(self) } }
    }

    override init(annotation: (any MKAnnotation)?, reuseIdentifier: String?) {
        super.init(annotation: annotation, reuseIdentifier: reuseIdentifier)
        // Square collision + center anchoring, identical to a single pin.
        // No `clusteringIdentifier`: `MapClusterEngine` does the grouping, so
        // MapKit must not run its own clustering pass over these markers.
        collisionMode = .rectangle
        frame = CGRect(x: 0, y: 0, width: Self.side, height: Self.side)
        centerOffset = .zero
        backgroundColor = .clear

        addSubview(card)
        // No marker moves on the calm map (#2599, #2610).
        MapCalmMotion.still(card)
        // The card clips, so the shadow lives on this outer layer — same as
        // the single pin.
        PinCardView.applyPinShadow(to: layer)
        installInstantTap(target: self, action: #selector(handleTap))
        // The cover drew a picture — the wire's still, or a sheet's frame zero.
        card.coverSlot.onChange = { [weak self] _ in self?.reportDressed() }
        applyFace(.media)
    }

    /// Wears `face`: its shape AND its size, exactly as a single pin does — an
    /// all-text group is a 44pt circle, so a cluster is never a different
    /// object from the markers it stands for. `bounds`, not `frame`: MapKit
    /// owns the center.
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
        // Recycled across faces, like the pin's — see the note there.
        PinCardView.applyPinShadow(to: layer, face: face, hasArt: card.wornIcon != nil)
        if bounds.width != face.side {
            bounds = CGRect(x: 0, y: 0, width: face.side, height: face.side)
        }
        // ⚠️ BOUNDS AND CENTRE, NOT `frame`: a featured card wears a
        // transform (grown, slid to its bubble's top-left), and a frame set
        // under a transform erases it — the marker jumped back to the middle
        // of its bubble when a fast zoom changed the group's face.
        card.bounds = CGRect(origin: .zero, size: bounds.size)
        card.center = CGPoint(x: bounds.midX, y: bounds.midY)
        card.setFace(face)
    }

    @objc private func handleTap() { onSelect?() }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Renders the representative post's thumbnail — the cluster's face and the
    /// image the hero transition flies. Called from the map delegate, which
    /// owns the image pipeline.
    func configure(
        with cluster: MapComputedCluster, dress: MapMarkerDress = .neutral, imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)? = nil, previewCatalog: AnimatedIconCatalog? = nil,
        showsVoice: Bool = VoicePostDisplay.areDrawn, showsEmbed: Bool = PostEmbeds.areDrawn
    ) {
        // A group led by a voice post wears its mic (#2208), one led by a
        // showcase the channel's megaphone (#2216) — above the idempotence
        // guard, cheap sets.
        card.setVoiceMark(cluster.representative.wearsVoiceMark(showsVoice: showsVoice))
        card.setChannelMark(cluster.representative.wearsChannelMark(showsEmbed: showsEmbed))
        // A showcase's card in the bubble loads its photo through this.
        bubblePipeline = imagePipeline
        self.iconCatalog = iconCatalog
        self.previewCatalog = previewCatalog
        let url = cluster.representative.thumbnailURL
        let face = PinCardView.Face.of(cluster.representative)
        // The dress, ABOVE the idempotence guard: a reconcile can change the
        // marker's level (a re-layout that gains or loses the shared place) or
        // its lock (an unlock) while the representative — and so the face and
        // URL — stays put. Re-applying an unchanged dress is a cheap set;
        // missing a change leaves the wrong flag on a live marker.
        applyDress(dress)
        // Idempotent: a tracked cluster is re-configured on every reconcile even
        // when its face is unchanged (same representative thumbnail). Blanking
        // and re-fetching it then would flash the card, so leave it be.
        // ⚠️ THE AVATAR IS PART OF THE KEY. A text cluster's cover URL is nil
        // and its face is always `.text`, so two groups led by DIFFERENT
        // authors compare equal on the pair above — and the second would keep
        // the first one's face for as long as the view survived.
        let avatar = cluster.representative.authorAvatarURL
        // ⚠️ THE ICON IS PART OF THE KEY, for exactly the reason the avatar is.
        // A text cluster's cover URL is nil and its face is `.icon` for every
        // icon-led group, so two groups led by DIFFERENT icons compare equal on
        // everything above — and the second would keep the first one's artwork
        // for as long as the view survived. The same bug, one field later.
        let icon = cluster.representative.animatedIconID
        // A media group's face is a post with footage, so it can preview too —
        // and the id is part of the key for the same reason the icon and the
        // avatar are: two groups led by different clips are not the same face.
        let preview = cluster.representative.previewSheetID
        #if DEBUG
        if representedURL == url && representedFace == face
            && representedAvatar == avatar && representedIcon == icon
            && representedPreview == preview {
            MapChurnCounters.skipped += 1
        } else {
            MapChurnCounters.bound += 1
        }
        #endif
        guard representedURL != url || representedFace != face
            || representedAvatar != avatar || representedIcon != icon
            || representedPreview != preview
        else { return }
        representedURL = url
        representedFace = face
        representedAvatar = avatar
        representedIcon = icon
        representedPreview = preview
        previewTask?.cancel()
        iconTask?.cancel()
        card.setPreviewSheet(nil)
        // ⚠️ THE COVER FIRST, before the sheet: a sheet's frame zero is parked
        // on the cover and outranks the wire's still — the refusal below,
        // kept by the slot (clusters have no stable id: the URL is the item).
        if face == .media, let url {
            card.coverSlot.load(url, pipeline: imagePipeline, item: url)
        } else {
            card.resetCover()
        }
        card.setTextAvatar(nil)
        applyIconArt(nil)
        applyFace(face)

        // A group led by an icon post wears that icon — the same representative
        // whose thumbnail a media group would show.
        if face == .icon, let iconCatalog, let icon {
            let phase = cluster.representative.iconPhase
            if let art = iconCatalog.cached(icon) {
                // In hand: the floor is never seen, so spend nothing on it.
                applyIconArt((art, phase))
                return
            }
            iconTask = Task { [weak self] in
                // No art to be had: the marker stays unshown (#1504).
                guard let art = try? await iconCatalog.art(for: icon) else { return }
                guard let self, self.representedIcon == icon else { return }
                self.applyIconArt((art, phase))
            }
            // No `return`: fall through to the avatar load, which dresses the
            // text face; an icon marker is not shown until its art lands (#1504).
        }
        // A text group wears the face of the post that leads it — the same
        // representative whose thumbnail a media group would show.
        //
        // ⚠️ Not `face == .text` any more. An icon-led group is a group of TEXT
        // posts, and its representative has an author like any other; gating on
        // the face meant the one face that can end up bare was the one face that
        // never loaded anything to be bare with.
        if face == .text || face == .icon, let avatar {
            card.loadTextAvatar(avatar, pipeline: imagePipeline)
            return
        }
        #if DEBUG
        // `-maps-log-sheets`: the last link. A cluster wears its
        // REPRESENTATIVE's sheet, so a group full of video can still show none
        // if the member it elected has no baked clip.
        if LaunchArgument.mapsLogSheets.isPassed() {
            print("[cluster] rep=\(cluster.representative.postID.rawValue)"
                  + " face=\(face) sheet=\(preview ?? "nil")"
                  + " catalog=\(previewCatalog == nil ? "nil" : "ok")"
                  )
        }
        #endif
        if face == .media, let previewCatalog, let preview {
            let phase = cluster.representative.iconPhase
            if let art = previewCatalog.cached(preview) {
                card.setPreviewSheet((art, phase))
            } else {
                previewTask = Task { [weak self] in
                    guard let art = try? await previewCatalog.art(for: preview) else { return }
                    guard let self, self.representedPreview == preview else { return }
                    self.card.setPreviewSheet((art, phase))
                    self.reportDressed()
                }
            }
        }
        // ⚠️ THE SAME REFUSAL THE LONE PIN ALREADY MAKES. A cluster wearing a
        // sheet writes that sheet's own frame zero into the cover
        // (`PinCardView.setPreviewSheet`), and the wire's fetch once landed ON
        // TOP of it — the marker, and the card that flew off it, showed a
        // PHOTOGRAPH OF SOMETHING ELSE while the clip animated over it (filmed:
        // a marker opening a post about a build log flew a picture of a sky).
        // Frame zero is parked on the cover now, which the slot keeps over a
        // late thumbnail; the thumbnail is the third rung, for a sheet that
        // never resolves.
    }

    #if DEBUG
    var wearsAnimatedIcon: Bool { card.wornIcon != nil }

    /// Whether this marker is DRESSED in its preview sheet — which is a
    /// different question from whether the sheet is advancing, and the one the
    /// HUD needs. A paused or off-screen marker wears its sheet and animates
    /// nothing.
    var wearsPreviewSheet: Bool { card.wornPreview != nil }
    var debugFaceName: String { card.debugFaceName }
    var presentedIconTick: Double? { card.presentedIconTick }
    var presentedPreviewTick: Double? { card.presentedPreviewTick }
    var isPlayingPreviewSheet: Bool { card.isPlayingPreviewSheet }
    #endif

    /// See `MapAnnotationView.redressIcon`.
    func redressIcon() {
        card.reinstallIconPlayback()
        card.reinstallPreviewPlayback()
    }

    /// The live-preview surface. A cluster's face is one of its members' posts,
    /// so when that post is a video the group shows the same moving preview a
    /// lone pin would.
    var videoRenderView: VideoRenderView { card.videoRenderView }

    /// See `MapVideoHost`. Same two methods as the lone pin's, over the same
    /// `PinCardView` — the surface was always here; nothing could reach it.
    func beginVideoPreview() {
        card.videoRenderView.setPoster(card.imageView.image)
        card.videoRenderView.isHidden = false
    }

    func endVideoPreview() {
        card.videoRenderView.isHidden = true
        card.videoRenderView.setPoster(nil)
    }

    /// Invoked when MapKit recycles this view, so the coordinator can return a
    /// bound player to the pool before it is reused for another group.
    var onReuse: (() -> Void)?

    // MARK: - Featured (#2203, any post since #2610)

    /// A group featured as a single marker is, by the post it shows.
    let featuredHalo = MapFeaturedHalo()
    var isFeatured: Bool { featuredHalo.isFeatured }

    func setFeatured(_ featured: Bool, animated: Bool) {
        guard featured != isFeatured else { return }
        zPriority = featured ? .max : .defaultUnselected
        // A media marker grows instead of opening a bubble (#2610).
        featuredHalo.set(featured, card: card, in: self, animated: animated, grows: card.face == .media)
    }

    /// The text bubble (#2203): the bubble round the featured marker, or none.
    /// The pipeline the last configure handed over, for the bubble's
    /// showcase card (#2216).
    private var bubblePipeline: ImagePipeline?

    func setBubble(_ content: MapTextBubbleView.Content?, animated: Bool) {
        featuredHalo.setBubble(content, card: card, in: self, animated: animated, imagePipeline: bubblePipeline)
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        featuredHalo.reset(card: card)
        zPriority = .defaultUnselected
        // ⚠️ BEFORE the rest: the coordinator has to hand its player back while
        // this view still owns the surface. Clearing state first would leave a
        // player bound to a view that is about to draw a different group.
        onReuse?()
        onReuse = nil
        // ⚠️ A CONCEALED MARKER CAN BE RETIRED WHILE CONCEALED (after the
        // hand-back above). A flight hides the tapped marker with `isHidden`;
        // a query landing while the feed is up can retire its annotation, and
        // every restore looks the view up by annotation, which is gone. The
        // view then came back from the pool invisible and untappable.
        isHidden = false
        endVideoPreview()
        // Same reason as `MapAnnotationView`: pop state belongs to an
        // appearance, and a cluster view recycled mid-fade would otherwise
        // come back invisible and half-size.
        alpha = 1
        transform = .identity
        onSelect = nil
        representedURL = nil
        representedFace = nil
        representedAvatar = nil
        representedIcon = nil
        representedPreview = nil
        previewTask?.cancel()
        previewTask = nil
        applyIconArt(nil)
        card.setPreviewSheet(nil)
        card.resetCover()
        card.setVoiceMark(false)
        card.setChannelMark(false)
        card.setTextAvatar(nil)
        applyDress(.neutral)
        applyFace(.media)
    }

    /// Wears `dress` — see `MapMarkerDress` — and gives way on the map when
    /// locked: a locked country's marker loses its place to an open one's
    /// (MapKit hides the lower priority of two colliding annotations), so
    /// what the viewer can open is never covered by what they cannot.
    private func applyDress(_ dress: MapMarkerDress) {
        card.setDress(dress)
        displayPriority = dress.isLocked ? MapMarkerDress.lockedPriority : .required
        accessibilityHint = dress.isLocked ? "Locked country. Shows how to unlock it" : nil
    }
}

/// A group's marker is the calm map's and the featured post's (#2599,
/// #2610), through the canvas.
extension MapClusterAnnotationView: MapFeaturingMarker {}
