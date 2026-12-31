import CoreModels
import DesignSystem
import MediaCore
import MediaUI
import PostGrid
import UIKit
import VoiceKitUI

/// A marker that can say whether it has anything to show yet: a media
/// marker waits for a picture, every other face carries its own. The marker
/// store draws a marker once it is dressed (`MapboxMarkerStore`).
@MainActor
protocol MapMarkerDressing: UIView {
    /// Whether the marker is showing a picture of its post — a sheet, a cover,
    /// or a face that needs neither.
    var isDressed: Bool { get }
    /// Told each time a picture LANDS on the marker after its `configure`, or
    /// a face fails and its glyph is back: a cover, a preview sheet, an icon
    /// or an author's face, whether the marker was dressed before it or not.
    /// However late (#3149): the store watches a marker for a time, and draws
    /// what lands after it because it is told.
    var onPictureChange: (() -> Void)? { get set }
}

/// A lone pin's marker, as it is drawn: the post's `thumbnail_url` as a small
/// rounded square, its exact centre on the coordinate (UX req #1). A
/// text-only post has no cover, so its marker wears `PinCardView`'s symbol
/// face instead: a smaller 44pt CIRCLE, sized and shaped by the face itself
/// (`applyFace`), so text posts read as lighter punctuation between the
/// photographs rather than as equal-weight squares.
///
/// The face itself is a `PinCardView` — the same component the hero
/// transition flies — so the marker and the flight card are twins by
/// construction. The marker store keeps one of these per marker, off screen,
/// and draws the map's face from it (`MapboxMarkerStore.render`); the hero,
/// the reveal and the top three read its card.
///
/// No play badge: a video marker says it moves by moving (its preview sheet),
/// and its bottom-right corner belongs to the place badge.
final class MapMarkerView: UIView, MapMotionMarker, MapMarkerDressing {
    /// The LARGEST a marker gets — a media pin's square. Text markers are
    /// smaller (`PinCardView.Face.text.side`), so this stays the right number
    /// for anything sizing a worst case.
    static let side: CGFloat = PinCardView.Face.media.side

    /// The pin's face; also the exact blueprint of the flying card.
    let card = PinCardView(frame: CGRect(x: 0, y: 0, width: side, height: side))
    #if DEBUG
    private var representedKind = "-"
    #endif
    // The cover's and the text pin's author's loads are the card's media
    // slots (`PinCardView.coverSlot`, `loadTextAvatar`, #1505): a cache hit
    // drawn in the configure pass, a late answer for another pin landing
    // nowhere, and the bone where a picture is late.
    /// Separate from the cover's load: a media pin loads its COVER and its
    /// PREVIEW, and one task handle for two loads cancels whichever started
    /// first.
    var previewTask: Task<Void, Never>?
    /// Separate again, and for the same reason `previewTask` is: an icon pin
    /// loads its ICON and, underneath it, its AUTHOR — the floor the card
    /// falls back to when the artwork never arrives.
    private var iconTask: Task<Void, Never>?
    /// Guards against a slow image load landing for another post.
    private var representedID: PostID?
    /// The pin this view is currently showing, so `isDressed` can ask what face
    /// it wears without the caller having to pass one back in.
    private(set) var representedPin: MapPin?

    /// Set by the store so the view can fetch its own thumbnail.
    var imagePipeline: ImagePipeline?

    /// The loaded cover image, handed to the hero transition to fly.
    var heroImage: UIImage? { card.imageView.image }

    /// See `MapMarkerDressing`. A media marker is dressed once it has a
    /// picture; every other face carries its own — a text pin's glyph and an
    /// icon pin's disc are the resting appearance, not a placeholder.
    var isDressed: Bool {
        guard let pin = representedPin else { return false }
        guard PinCardView.Face.of(pin) == .media else { return true }
        return card.wornPreview != nil || card.imageView.image != nil
    }

    var onPictureChange: (() -> Void)?

    // Its pictures whole, or a still of them (#3166, `MapMarkerView+Pictures`).
    /// Told each time it holds a whole picture: one that landed, or that came
    /// back after a still.
    var onWholePicture: (() -> Void)?
    /// How many covers it was given: what says its picture changed.
    private(set) var coverVersion = 0
    /// The still it kept last (`wearsStill`: whether it wears it).
    var keptStill: CGImage?
    /// The post whose whole pictures are on their way back.
    var returningPost: PostID?
    /// Loads a whole cover back: no bone, the still holds its place.
    private(set) lazy var returningSlot = MediaSlot(size: .full, bone: nil)
    private var isSwapping = false

    /// Runs `swap`, which puts the same picture on in another size.
    func swapPicture(_ swap: () -> Void) {
        isSwapping = true
        swap()
        isSwapping = false
    }

    init() {
        super.init(frame: CGRect(x: 0, y: 0, width: Self.side, height: Self.side))
        backgroundColor = .clear
        addSubview(card)
        // A soft drop shadow lifts the pin off the map (the card clips, so
        // the shadow must live on this outer, non-clipping layer).
        PinCardView.applyPinShadow(to: layer)
        applyFace(.media)
        // No marker moves on the calm map (#2599, #2610).
        MapCalmMotion.still(card)
        card.coverSlot.onChange = { [weak self] _ in
            guard let self, !isSwapping else { return }
            coverVersion += 1
            onPictureChange?()
            onWholePicture?()
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// The ONE place icon artwork is put on the card.
    ///
    /// ⚠️ The shadow lives on THIS view's layer, not on the card, so the card
    /// cannot keep it honest by itself — and the art arrives on the other side
    /// of `applyFace`. Routing every write through here is what makes "no
    /// shadow under an icon, the text marker's lift under a bare one" true at
    /// every instant rather than at one.
    func applyIconArt(_ art: (art: AnimatedIconArt, phase: Int)?) {
        card.setIcon(art)
        PinCardView.applyPinShadow(to: layer, face: card.face, hasArt: art != nil, bare: !card.wearsRim)
    }

    /// Wears `face`: its shape AND its size. A text marker is a smaller
    /// circle, so the view itself resizes.
    private func applyFace(_ face: PinCardView.Face) {
        let side = face.side
        if bounds.width != side {
            bounds = CGRect(x: 0, y: 0, width: side, height: side)
        }
        card.bounds = CGRect(origin: .zero, size: bounds.size)
        card.center = CGPoint(x: bounds.midX, y: bounds.midY)
        card.setFace(face)
        // Re-applied per face: a card that last wore an icon (no shadow) must
        // not hand that setting to the photograph it shows next.
        PinCardView.applyPinShadow(to: layer, face: face, hasArt: card.wornIcon != nil, bare: !card.wearsRim)
    }

    /// Renders the pin's thumbnail — or, for a text-only post, the symbol face
    /// instead of a cover.
    func configure(
        with pin: MapPin, dress: MapMarkerDress = .neutral, imagePipeline: ImagePipeline,
        iconCatalog: (any AnimatedIconProviding)? = nil, previewCatalog: AnimatedIconCatalog? = nil,
        still: CGImage? = nil,
        showsVoice: Bool = VoicePostDisplay.areDrawn, showsEmbed: Bool = PostEmbeds.areDrawn
    ) {
        self.imagePipeline = imagePipeline
        // ABOVE the guard: an unlock changes the dress of a pin whose post —
        // and so everything below — is unchanged.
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
        applyFace(PinCardView.Face.of(pin))

        iconTask?.cancel()
        returningPost = nil
        // Seen on the map before: its picture at once, and the whole ones once its
        // face is drawn (`MapMarkerStills`).
        if let still, isMedia {
            card.coverSlot.load(nil, pipeline: imagePipeline, item: pin.postID)
            return keepStill(still)
        }
        // ⚠️ THE COVER FIRST, before the preview sheet: a sheet's frame zero is
        // handed to the cover as a parked frame, which outranks the wire's
        // thumbnail still loading — and only within the item begun here.
        if !pin.isText, let url = pin.thumbnailURL {
            card.coverSlot.load(url, pipeline: imagePipeline, item: pin.postID)
        } else {
            card.resetCover()
        }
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
                    self.onPictureChange?()
                }
            }
        }

        // An icon outranks the author's face: it is what the author CHOSE to
        // say about this post, where the avatar is only who they are.
        //
        // ⚠️ The synchronous peek first: the hero flight's frame zero is built
        // from what the marker wears at staging time, so an icon still in
        // flight is an icon the transition cannot copy.
        if pin.hasAnimatedIcon, let iconCatalog, let iconID = pin.animatedIconID {
            let phase = pin.iconPhase
            if let art = iconCatalog.cached(iconID) {
                applyIconArt((art, phase))
                return
            }
            let id = pin.postID
            iconTask = Task { [weak self] in
                // No art to be had: the marker stays unshown (#1504).
                guard let art = try? await iconCatalog.art(for: iconID) else { return }
                guard let self, self.representedID == id else { return }
                self.applyIconArt((art, phase))
                self.onPictureChange?()
            }
            // No `return`: an icon pin IS a text post, so it falls through to
            // the author load below — the FLOOR the card shows while the
            // artwork is in flight, and keeps showing if it never lands.
        }

        // A text pin has no cover to fetch — it wears its AUTHOR instead, when
        // the pin knows one (`dev/issues/BACKEND_MAP_PIN_AUTHOR.md`), and the
        // glyph without one.
        if pin.isText, let avatar = pin.authorAvatarURL {
            card.loadTextAvatar(avatar, pipeline: imagePipeline) { [weak self] in self?.onPictureChange?() }
        }
    }

    #if DEBUG
    /// Whether this marker is currently wearing baked artwork.
    var wearsAnimatedIcon: Bool { card.wornIcon != nil }
    /// Whether this marker is DRESSED in its preview sheet — a different
    /// question from whether the sheet is advancing.
    var wearsPreviewSheet: Bool { card.wornPreview != nil }
    var debugFaceName: String { card.debugFaceName }
    /// The pin's KIND, which the face hides: a photo and a video both wear
    /// `.media`.
    var debugKindName: String { representedKind }
    var isPlayingPreviewSheet: Bool { card.isPlayingPreviewSheet }
    /// A fingerprint of what the RENDER SERVER is presenting for this icon,
    /// read from `presentation()`, never the model layer.
    var presentedIconTick: Double? { card.presentedIconTick }
    var presentedPreviewTick: Double? { card.presentedPreviewTick }
    var debugWearsVoiceMark: Bool { card.debugWearsVoiceMark }
    var debugWearsChannelMark: Bool { card.debugWearsChannelMark }
    #endif

    /// Re-installs this marker's icon playback under the current motion policy.
    func redressIcon() {
        card.reinstallIconPlayback()
        card.reinstallPreviewPlayback()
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
    /// (#2216): "Channel Harbour notes, 12.4K subscribers".
    private func applyChannelMark(_ channel: ChannelEmbed?) {
        card.setChannelMark(channel != nil)
        guard let channel else { return }
        accessibilityValue = ChannelEmbedCopy.accessibilityLabel(ChannelEmbedLocalState.applied(to: channel))
    }

    /// A lone pin speaks for no place, so all it wears beyond the neutral
    /// ring is the lock.
    private func applyDress(_ dress: MapMarkerDress) {
        card.setDress(dress)
        accessibilityHint = dress.isLocked ? "Locked country. Shows how to unlock it" : nil
    }
}
