import CoreModels
import CoreNavigation
import Transitions
import MediaPlayback
import UIKit
import MediaCore

/// The map side of the hero transition: the tapped pin. It can recompute its
/// own on-screen rect from the annotation's coordinate, so a dismiss returns to
/// where the pin is *now* — even after the user panned the map underneath the
/// open feed — and reports when the pin has scrolled off so the animator can
/// fall back to a centered collapse. It also builds the flying media card: a
/// `PinCardView`, the same component the pin itself renders, so the card is an
/// exact twin at the handshake instant by construction.
///
/// ⚠️ EVERY MAP HERO FLIES THROUGH HERE (#2934, the owner 2026-12-14: one
/// hero API, one behaviour). A face tap, the row's stories out of a row face
/// and any close onto another face are one source and one card: the row face
/// is only another end (`MapHeroAnchor.rowFace`), the face picture it wears
/// dissolving into the page's picture as a paged close dissolves into a face.
@MainActor
final class MapPinZoomSource: ZoomTransitionSource {
    private weak var canvas: (any MapCanvas)?
    /// The row, for a flight from or home to one of its faces.
    private weak var row: MapFilterBarView?
    /// Where it flies from and home to: the tapped face or a row face; for
    /// the stories, the row face of the person in front (`landing`).
    private var anchor: MapHeroAnchor
    /// Where a close lands instead of where the flight took off:
    /// the row face of the person in front for the stories (#2934). Nil:
    /// where it took off — a map face's reader always (the owner
    /// 2026-12-15).
    private let landing: (() -> MapHeroAnchor?)?
    private var thumbnail: UIImage?
    /// The heard face's live picture (#2769): a view joined to the post's
    /// own player, flown by the opening card in place of its still. Flown
    /// once: a dismissal lands on the face's picture as ever.
    private var liveView: UIView?
    /// The opening card flew the heard face's live picture (#2805).
    private var flewLive = false
    /// Whether the heard face draws this post's clip live again — the
    /// landing's card waits for it (`zoomLandingMediaIsReady`).
    var liveFaceDraws: (() -> Bool)?
    /// The face's player kept while the reader read on (#2926): a close
    /// from another post lands on the face live (`zoomArrivalLiveMediaSurface`).
    var faceArrival: MapFaceArrival?
    /// This close's card carries the face's live picture.
    private var arrivesLive = false
    /// The face the tapped marker was wearing. A text pin has no thumbnail, so
    /// without this the flight card would take off as an empty square from a
    /// marker the viewer just saw showing a symbol.
    private var face: PinCardView.Face
    /// What the tapped marker wears around its face — its ring and corner
    /// badge (`MapMarkerDress`) — so the flying card takes off as the
    /// marker's exact twin, furniture included. Re-read off the marker at
    /// staging and at card build, like its picture.
    private var dress: MapMarkerDress
    /// Which picture the card must show at the DEPARTURE end, asked when a
    /// dismissal stages and never before — the viewer's position in the feed is
    /// the one thing about this flight that is unknowable at the tap.
    ///
    /// Nil for a source that has no pager behind it, which is every present:
    /// the card takes off as the marker, which is the only post there has been.
    private let departureCover: ((MapHeroAnchor) -> MapReturnCover)?
    /// A second, LATE answer for the row `departureCover` had to decline: a
    /// picture that was not in memory when the flight staged.
    ///
    /// The alternative is to make staging wait on a network read, which would
    /// stall the first frame of a gesture the finger is already driving. This
    /// instead lets the flight start on today's behaviour and upgrade itself if
    /// the picture lands in time — and simply not upgrade if it does not.
    /// Called at most once per staging, on the main actor.
    private let awaitDepartureCover: ((MapHeroAnchor, @escaping (MapReturnCover) -> Void) -> Void)?
    /// What the last staging resolved, held so the card built for THAT flight
    /// is the one it dresses. On a present from a row face (#2934), the
    /// page's picture: a face is never the post, so the card dissolves from
    /// it into the page as a paged close dissolves into a face.
    private var stagedCover: MapReturnCover = .none
    /// A close has staged: the opening's page picture is no longer asked for.
    private var hasStagedDismissal = false
    /// The card in the air, so a late picture can still reach it. Weak: the
    /// flight owns it, and a finished flight must not be revived by an image
    /// that arrived after the landing.
    private weak var flyingCard: PinCardView?
    /// Matches the tapped marker's own geometry so the hero starts pin-sized —
    /// 56 for a media square, 44 for a text circle. Taking it from the face is
    /// what keeps the handshake exact for both: a text pin whose flight started
    /// at 56 would jump a size the instant the card replaced it.
    private var side: CGFloat { anchor.marker == nil ? MapRowCell.faceSide : face.side }

    /// - Parameters:
    ///   - anchor: the tapped face (its coordinate anchors the hero and lets
    ///     a dismiss re-find it after the map pans), or a row face.
    ///   - thumbnail: the pin's cover image to fly (nil for a cluster → a plain
    ///     square).
    ///   - face: which `PinCardView` face the marker was wearing — `.text`
    ///     flies the symbol, `.media` flies `thumbnail`.
    ///   - departureCover: see the property. Omitted means "no pager behind
    ///     this flight", and the card behaves exactly as it always has.
    init(
        canvas: any MapCanvas,
        row: MapFilterBarView? = nil,
        anchor: MapHeroAnchor,
        thumbnail: UIImage?,
        liveView: UIView? = nil,
        face: PinCardView.Face = .media,
        dress: MapMarkerDress = .neutral,
        departureCover: ((MapHeroAnchor) -> MapReturnCover)? = nil,
        awaitDepartureCover: ((MapHeroAnchor, @escaping (MapReturnCover) -> Void) -> Void)? = nil,
        landing: (() -> MapHeroAnchor?)? = nil
    ) {
        self.landing = landing
        self.canvas = canvas
        self.row = row
        self.anchor = anchor
        self.thumbnail = thumbnail
        self.liveView = liveView
        self.face = face
        self.dress = dress
        self.departureCover = departureCover
        self.awaitDepartureCover = awaitDepartureCover
    }

    /// Re-reads the marker and asks where the viewer stopped.
    ///
    /// Both halves are staging-time questions with stale answers at the tap.
    /// The MARKER's: a reconcile can have re-faced it, re-ringed it or replaced
    /// it outright while the feed was open, so the source that has to survive
    /// the round trip reads it afresh. The
    /// VIEWER's: the feed is a pager, and which post they are leaving is
    /// decided entirely after this source was built.
    func zoomSourceWillStageDismissal() {
        hasStagedDismissal = true
        if let next = landing?() { anchor = next }
        if let annotation = anchor.marker {
            if let card = canvas?.markerCard(for: annotation) {
                thumbnail = card.imageView.image ?? thumbnail
            }
            if let pin = (annotation as? MapAnnotation)?.pin {
                face = PinCardView.Face.of(pin)
            }
            // A heard text post's tile (#2952): its picture, as a cover.
            if let tile = (canvas as? MapboxCanvas)?.textTilePicture(for: annotation) {
                thumbnail = tile
                face = .media
            }
            if let worn = canvas?.markerCard(for: annotation)?.dress { dress = worn }
        } else {
            // A row face wears its person's picture, never a post's.
            face = .media
            dress = .neutral
        }

        stagedCover = departureCover?(anchor) ?? .none
        guard case .none = stagedCover, let awaitDepartureCover else { return }
        // Only the row that came back empty is worth waiting on: a resolved
        // cover is already the answer, and asking again could only replace it
        // with a later, equally correct one mid-flight.
        awaitDepartureCover(anchor) { [weak self] cover in
            guard let self, case .none = self.stagedCover else { return }
            self.stagedCover = cover
            self.flyingCard?.keepsDonatedMediaOpaque = false
            self.flyingCard?.setDeparturePicture(cover.image())
        }
    }

    /// The flying card: the pin's exact twin — same component, same cover
    /// image, its still: the page's video takes over at the landing.
    func makeZoomFlightCard() -> any ZoomFlightCard {
        let card = PinCardView()
        // Counted, so a soak can see it disappear — see `markAsTransitionCard`.
        card.markAsTransitionCard()
        switch anchor {
        case .marker(let annotation): dressAsMarker(card, annotation)
        case .rowFace(let person): dressAsRowFace(card, person)
        }
        // The other end of the flight, when it is not this face: nil on a
        // marker's present and on every dismissal that lands where it took
        // off, which leaves the card's blend channel inert; the page's
        // picture on a row face's present (#2934); a text tile's page's bare
        // ground (#2952), so its words dissolve into the page — and stay
        // under the page a grab carries, never a second copy of them.
        card.setDeparturePicture(stagedCover.image() ?? textPageGround)
        // Back onto the heard face it opened from, on the same post (#2805):
        // the page's live picture flies home at full opacity — the face plays
        // that clip on, so a fade to the cover would be the cut.
        card.keepsDonatedMediaOpaque = landsOnLiveFace
        // The heard face's clip flies live (#2769): the page joins the same
        // player at the landing, so the picture never cuts.
        if let liveView {
            self.liveView = nil
            flewLive = true
            // No sheet over it: the live picture is the moving layer now.
            card.setPreviewSheet(nil)
            liveView.frame = card.imageView.bounds
            liveView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            card.imageView.addSubview(liveView)
        }
        flyingCard = card
        return card
    }

    /// The tapped marker's twin, down to its furniture.
    private func dressAsMarker(_ card: PinCardView, _ annotation: any MapMarker) {
        // The packed faces (#2629): a plain face's card takes off from and
        // lands on the face's circle, both ways — not the media tile's corner,
        // which snapped to the circle in the landing's last frame. A shaped
        // face (#2648): its rounded square's corner.
        if let mapbox = canvas as? MapboxCanvas,
           let drawn = mapbox.markerFrame(for: annotation) {
            card.restingCornerOverride = mapbox.markerCorner(for: annotation) ?? drawn.width / 2
            // And its tile (#2949): the flight tends to the face's outline.
            card.outlineExponent = mapbox.markerExponent(for: annotation)
        }
        #if DEBUG
        // `-map-top-three-run`, `-map-icon-hud-log`: the hero's corner.
        if MapboxCanvas.logsTopThree {
            let drawn = (canvas as? MapboxCanvas)?.markerFrame(for: annotation) ?? .zero
            print(String(
                format: "MAPFACES hero card from=face resting_corner=%.1f frame=%.1fx%.1f",
                Double(card.restingCornerOverride ?? face.cornerRadius),
                Double(drawn.width), Double(drawn.height)
            ))
        }
        #endif
        // A heard text post's tile (#2952): the face's picture, as a media's
        // cover — read now, the words the face shows at the tap. No ring
        // (a bubble floats bare), no icon, no avatar: the tile's twin.
        if let tile = (canvas as? MapboxCanvas)?.textTilePicture(for: annotation) {
            card.setFace(.media)
            card.setDress(MapMarkerDress.neutral.unlocked)
            card.imageView.image = tile
            // The words keep their size as the card grows into the page and
            // back, the page's ground round them — the tile is the top of
            // the page, never a crop of its letters blown up.
            card.imageView.contentMode = .center
            card.imageView.backgroundColor = (canvas as? MapboxCanvas)?.textTileGround
            return
        }
        card.setFace(face)
        // ⚠️ READ NOW, like the picture below: the marker re-dresses on every
        // reconcile, and its furniture — ring, badge — must leave the
        // map with the card rather than vanish with the hidden marker.
        card.setDress((canvas?.markerCard(for: annotation)?.dress ?? dress).unlocked)
        // #2773: the ring the face wears on the map at the tap, from the faces'
        // renderer — not `.systemBackground` resolved in the flight's dark page.
        // Only a face that wears one on the map (#2792, `MapFaceRim`): an
        // icon flies bare, as it stands — no ring at the tap.
        if let mapbox = canvas as? MapboxCanvas, canvas?.markerCard(for: annotation)?.wearsRim ?? true {
            card.wearRing(color: mapbox.faceRimColor, width: CGFloat(MapFacesModel.rimWidth))
        }

        // ⚠️ READ NOW, for the reason the avatar and the icon below both give.
        // `thumbnail` is a snapshot taken at the TAP, and a marker's cover
        // arrives asynchronously — so a card built from it flies whatever the
        // marker had loaded a moment earlier, which for a slow pin is nothing.
        card.imageView.image = canvas?.markerCard(for: annotation)?.imageView.image ?? thumbnail
        // ⚠️ READ NOW, NOT AT INIT. A text marker wears its author, and that
        // face arrives asynchronously — a card built from an answer captured
        // when the source was constructed flies the fallback glyph while the
        // pin behind it shows the avatar. Same reason `zoomHeroFrame` re-reads
        // the annotation's rect instead of remembering one.
        card.setTextAvatar(canvas?.markerCard(for: annotation)?.textAvatar)
        // ⚠️ AND ITS ICON, read now for exactly the reason the avatar is. A
        // flying card built without it wore `.icon` — which hides the cover host
        // — with nothing to draw, so an icon marker's flight took off blank
        // while the marker behind it was perfectly dressed. Nil is fine and is
        // the fallback: the card then shows the disc `setTextAvatar` just put
        // under it.
        // The calm map's holds first (#2599): a held icon or preview flies
        // still, on the pose or frame the marker shows.
        card.wearHolds(canvas?.markerCard(for: annotation)?.wornHolds)
        card.setIcon(canvas?.markerCard(for: annotation)?.wornIcon)
        // ⚠️ AND ITS PREVIEW SHEET — the layer that was MOVING. Without this the
        // card is a still of a marker the viewer just watched animate, and the
        // "exact twin" this file promises is one rung short. It also seats the
        // third rung: `setPreviewSheet` writes the sheet's own frame zero into
        // the cover, so the card falls to the same picture the marker does.
        card.setPreviewSheet(canvas?.markerCard(for: annotation)?.shownPreview)
        // A face frozen on its last frame (#2950) shows that frame, not its
        // cover or its sheet: the card flies the picture on the screen.
        if let still = (canvas as? MapboxCanvas)?.frozenStill(for: annotation) {
            card.setPreviewSheet(nil)
            card.imageView.image = still
        }
    }

    /// A row face's twin (#2934): its person's picture on the row's disc,
    /// no rim and no badge — what the row draws.
    private func dressAsRowFace(_ card: PinCardView, _ person: ProfileID) {
        card.restingCornerOverride = MapRowCell.faceSide / 2
        card.setFace(.media)
        card.setDress(MapMarkerDress.neutral.unlocked)
        card.imageView.image = row?.facePicture(of: person) ?? thumbnail
    }

    /// The page's picture landed after the flight took off from a row face
    /// (#2934): the card dissolves into it from here — the late departure
    /// cover's rule (`awaitDepartureCover`).
    func pagePictureArrived(_ image: UIImage) {
        guard !hasStagedDismissal, case .none = stagedCover else { return }
        stagedCover = .picture(image)
        flyingCard?.setDeparturePicture(image)
    }

    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect {
        guard let canvas, zoomSourceIsOnScreen else {
            return ZoomTransitionGeometry.centeredFallback(in: container.bounds, side: side)
        }
        let annotation: any MapMarker
        switch anchor {
        case .marker(let marker): annotation = marker
        case .rowFace(let person):
            return row?.faceFrame(of: person, in: container)
                ?? ZoomTransitionGeometry.centeredFallback(in: container.bounds, side: side)
        }
        // The packed faces (#2628): the face where it is drawn, its offset
        // from the anchor and its size included.
        if let mapbox = canvas as? MapboxCanvas, let face = mapbox.markerFrame(for: annotation) {
            // ⚠️ AND ITS CORNER WITH IT (#2934). A grab's release measures the
            // landing again (the map may have laid this face since the close
            // staged: it draws nothing while a reader covers it, and the
            // row's stories move it under cover); the card in the air lands
            // on that face's corner, read from the same outline, not on the
            // one the face had at staging.
            if let card = flyingCard {
                let corner = mapbox.markerCorner(for: annotation) ?? face.width / 2
                if card.restingCornerOverride != corner { card.restingCornerOverride = corner }
                card.outlineExponent = mapbox.markerExponent(for: annotation)
            }
            return canvas.view.convert(face, to: container)
        }
        let point = canvas.point(for: annotation.coordinate)
        let rect = CGRect(x: point.x - side / 2, y: point.y - side / 2, width: side, height: side)
        return canvas.view.convert(rect, to: container)
    }

    /// ⚠️ PRESENCE AS WELL AS POSITION, and the second half is not redundant.
    ///
    /// The rect test alone answers about a COORDINATE, and a marker that a
    /// reconcile removed while the feed was open still has one — inside the
    /// viewport, as often as not. The flight then declines the centred fallback
    /// it exists for and lands on a square of empty map instead, while
    /// `setZoomSourceHidden` silently no-ops because there is no view to hide.
    /// Asking the map whether it still holds the annotation is the difference
    /// between a graceful collapse and a card settling onto nothing.
    ///
    /// ⚠️ AND DRAWN AT THE CURRENT CAMERA (#2934): the map draws nothing
    /// while a reader covers it, and the row's stories move it under cover,
    /// so until the close puts it back in a window and lays the face, its
    /// record is the one laid before, or none. Not drawn yet, the card fades
    /// as for a face off the screen; never a landing on a rect the face does
    /// not have. A row face: while the row shows it.
    var zoomSourceIsOnScreen: Bool {
        switch anchor {
        case .rowFace(let person):
            guard let row else { return false }
            return row.faceFrame(of: person, in: row) != nil
        case .marker(let annotation):
            guard let canvas, canvas.shows(annotation) else { return false }
            guard let mapbox = canvas as? MapboxCanvas else { return true }
            return mapbox.drawnMarkerFrame(for: annotation) != nil
        }
    }

    /// A marker's card flies its still or its sprite sheet — never a player
    /// (#2610; the grown featured preview, the one marker that flew its clip
    /// live, went with #2688).
    ///
    /// The destination reads this to decide whether to hold its own playback
    /// back for the flight: a sheet is nobody's player, so the page begins
    /// decoding at take-off — joining the touch-down warm when there is one.
    /// A return onto the heard face it opened from, the viewer still on that
    /// post (no other departure picture).
    private var landsOnLiveFace: Bool {
        guard flewLive, case .none = stagedCover else { return false }
        return true
    }

    /// Landing on the heard face (#2805): the card, the page's live picture,
    /// stays until the face draws the clip live again — never a still between.
    var zoomLandingMediaIsReady: Bool {
        guard landsOnLiveFace || arrivesLive, let liveFaceDraws else { return true }
        return liveFaceDraws()
    }

    /// A close from another post than the one opened (#2926): the face's
    /// kept player, live under the page's picture, and the face adopts it at
    /// the landing — the #2805 hand-off the other way. Nil for a present, a
    /// row face, a close from the opened post itself (its page carries the
    /// same player home, #2805), or when the map declines.
    func zoomArrivalLiveMediaSurface() -> UIView? {
        guard hasStagedDismissal, anchor.marker != nil, let faceArrival, let view = faceArrival.begin() else {
            return nil
        }
        arrivesLive = true
        // Not the opened post: the departing page fades off the face.
        flyingCard?.keepsDonatedMediaOpaque = false
        return view
    }

    func zoomArrivalDidCross(_ share: CGFloat) {
        guard arrivesLive else { return }
        faceArrival?.cross(share)
    }

    /// The close was abandoned: the face's player is parked again.
    func zoomSourceDidAbandonDismissal() {
        guard arrivesLive else { return }
        arrivesLive = false
        faceArrival?.abandon()
    }

    /// A heard text post's tile (#2952) is the top of its page, its words a
    /// picture: a text page flies home to it through this hero — the card
    /// the tile's own picture — as a media page does. Read at every ask: the
    /// face shows its tile only while the map focuses it.
    var zoomLandingTakesTextPage: Bool {
        guard let marker = anchor.marker else { return false }
        return (canvas as? MapboxCanvas)?.textTile(for: marker) != nil
    }

    /// A text tile's page end (#2952): the page's ground, its words gone —
    /// the card dissolves from the tile's words into it, both ways. Nil for
    /// any other face.
    private var textPageGround: UIImage? {
        guard zoomLandingTakesTextPage, let ground = (canvas as? MapboxCanvas)?.textTileGround else { return nil }
        return UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { context in
            ground.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1, height: 1))
        }
    }

    /// A close onto a face on the map lands with the hero's small bounce
    /// (#3006, the owner 2026-12-17: "on for the map's annotations"): the
    /// face tapped, the heard face, a text tile. Read after the staging has
    /// moved `anchor` to where the close lands. A row face settles: the row
    /// is the map's chrome, not an annotation, and its small faces sit
    /// side by side under the bottom blur, where a card under a face's size
    /// is what #2934 read as the wrong card.
    var zoomLanding: HeroLanding { anchor.marker == nil ? .settles : .bounces }

    /// A map source implements no `zoomLiveMediaSurfaceIfReady`, so a flight
    /// that left without a player never acquires one in the air.
    var zoomFlightCarriesLivePlayer: Bool { false }

    /// The clip time the marker's preview sheet is showing as the flight
    /// takes off — plus the lead below — so the page starts its video there (#625): the live picture
    /// that takes over at the landing is then the same moment the card flew,
    /// not a different pose of it. Nil without a sheet that knows its clip.
    var zoomFlightMediaTime: TimeInterval? {
        guard let annotation = anchor.marker,
              case .sheet(let sheet)? = canvas?.markerCard(for: annotation)?.shownPreview?.art,
              let frame = canvas?.markerCard(for: annotation)?.previewDisplayedFrame else { return nil }
        return Self.flightMediaTime(sheet: sheet, displayedFrame: frame)
    }

    /// How far ahead of the sheet's frame the video starts: about when the
    /// live picture first shows — the flight, plus the player's first frame.
    /// Started where the sheet IS, the video's first frame arrived that much
    /// later at that very time, and lining the sheet up on it rewound the
    /// sheet by as much (measured: frame 11 back to 0 at the reveal). Started
    /// here, the residue is a frame or two, which the reveal's sync absorbs.
    static let flightMediaLead: TimeInterval = 0.5
    /// The latest start allowed, before the sheet's end: the video has to stay
    /// inside the sheet's window for the whole reveal — its first frame, then
    /// the fade (`PinCardView.syncPreviewToLiveMedia`), about 0.7 s on device.
    /// It was 0.25 s, and a late start crossed the window's end mid-fade.
    static let flightMediaTailMargin: TimeInterval = 0.8

    /// The lead when the player starts at TOUCH-DOWN instead (#646): the
    /// flight has not begun, so only the player's start-up is ahead of it,
    /// and the clip then plays on through the tap at the sheet's pace — so the
    /// picture the card takes off with is the moment the marker was showing.
    static let warmMediaLead: TimeInterval = 0.1

    /// The rule above, as arithmetic — pinnable without a map.
    static func flightMediaTime(sheet: AnimatedIconSheet, displayedFrame: Int,
                                lead: TimeInterval = flightMediaLead) -> TimeInterval? {
        guard let start = sheet.clipTime(ofFrame: 0),
              let shown = sheet.clipTime(ofFrame: displayedFrame) else { return nil }
        let latest = max(start, start + sheet.loopDuration - flightMediaTailMargin)
        return min(shown + lead, latest)
    }

    /// The map itself, not the whole screen.
    ///
    /// The depth cue is a scale about the receding view's centre, so everything
    /// inside it shrinks and drifts toward that centre. Applied to the view
    /// controller's view that took the filter bars with it — measured at 48.00pt
    /// tall dropping to 45.60 through a grab, while the app's tab bar, which
    /// lives outside the presenter, did not move at all. Half the bottom
    /// furniture receding and half of it grounded reads as a glitch, not depth.
    ///
    /// Naming the map puts the recede on the content, which is the only thing the
    /// cue is about, and leaves the bars where they were laid out. They still
    /// darken under the flight's dim — the dim covers the whole container, and
    /// opacity moves nothing.
    var zoomPresenterDepthView: UIView? { canvas?.view }

    /// Hides the live pin while its twin is flying, and restores it when the
    /// flight is over — called by the drivers in the same transaction that
    /// installs or retires the card, so no frame can render both (or neither).
    func setZoomSourceHidden(_ hidden: Bool) {
        // The marker hides through the canvas (its face's state).
        switch anchor {
        case .marker(let annotation): canvas?.setMarkerHidden(hidden, for: annotation)
        case .rowFace(let person): row?.concealFace(of: hidden ? person : nil)
        }
    }
}

/// What a close lands on live (#2926): the face's kept player, through the
/// map (`MapHeardFace`).
struct MapFaceArrival {
    /// The face's live picture for the card, or nil: the still stays.
    let begin: @MainActor () -> UIView?
    /// The picture's share at the face (0…1).
    let cross: @MainActor (CGFloat) -> Void
    /// The close was abandoned.
    let abandon: @MainActor () -> Void
}
