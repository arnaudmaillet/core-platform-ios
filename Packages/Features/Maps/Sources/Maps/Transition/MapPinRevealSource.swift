import FeedInterface
import PostGrid
import UIKit
import MediaCore

/// The map side of the text reveal: a marker's disc, described as something a
/// window can open out of.
///
/// The counterpart of `MapPinZoomSource`, and deliberately its shape — same
/// coordinate-anchored rect, so a dismissal returns to where the marker is
/// *now* even after the viewer panned the map under the open post, and the same
/// honest answer (`nil`) when it has scrolled off, which sends the window to a
/// centred fallback rather than to a stale rect.
///
/// What differs is what flies. A hero carries the marker's PHOTOGRAPH into a
/// page that shows the same photograph; there is no such continuity for a text
/// post, whose page has no glyph and no tinted disc anywhere on it. So nothing
/// is carried: the real page is installed at full size, the disc is the hole it
/// is seen through, and the marker's own content is drawn fresh into that hole
/// and handed over — glyph first, then the tint it sits on, by which time the
/// page underneath is already wearing the same colour.
@MainActor
enum MapPinRevealSource {
    /// Everything the reveal needs to open a marker, in the one place both the
    /// rect and the shape are read — a rect measured for a 44pt disc and a
    /// radius taken from a 56pt square would describe two different markers.
    ///
    /// - Parameters:
    ///   - concealMarker: hides the marker for as long as its window is in the
    ///     air. A grab moves that window off the disc, and a disc left in place
    ///     is a second copy of the thing the viewer believes they are holding.
    ///   - depthView: what the depth cue recedes — the map and its bars, never
    ///     the app's own chrome around them.
    static func origin(
        canvas: any MapCanvas,
        annotation: any MapMarker,
        face: PinCardView.Face,
        dress: MapMarkerDress,
        concealMarker: @escaping (Bool) -> Void,
        depthView: @escaping () -> UIView?,
        dismissalDidEnd: @escaping (Bool) -> Void = { _ in }
    ) -> TextRevealOrigin {
        let side = face.side
        var corner = face.cornerRadius
        // The packed faces (#2629): the window opens from and closes onto the
        // face's circle — an icon's square or a 44 pt disc's corner is not it.
        if let mapbox = canvas as? MapboxCanvas, let drawn = mapbox.markerFrame(for: annotation) {
            corner = mapbox.markerCorner(for: annotation) ?? drawn.width / 2
        }
        // A heard text post's tile (#2952): the window wears its ground.
        let mapbox = canvas as? MapboxCanvas
        let fill: UIColor? = if mapbox?.textTile(for: annotation) != nil {
            mapbox?.textTileGround
        } else if Self.closesOnNothing(canvas.markerCard(for: annotation), face: face) {
            nil
        } else {
            PinCardView.textRevealGround
        }
        return TextRevealOrigin(
            rowFrame: { [weak canvas] space in
                // ⚠️ STILL HELD, not merely still in the viewport. A reconcile
                // that ran while the feed was open can remove this annotation
                // and leave its COORDINATE exactly where it was — the rect test
                // alone then reports a marker that is not there, and the window
                // closes onto empty map while the concealment silently no-ops
                // on a view that no longer exists. `MapPinZoomSource` states
                // the same rule for the same reason. Nil sends the close to the
                // centred fallback, which is honest.
                guard let canvas, canvas.shows(annotation) else { return nil }
                // The packed faces (#2628): the face where it is drawn.
                if let face = (canvas as? MapboxCanvas)?.markerFrame(for: annotation) {
                    return canvas.view.convert(face, to: space)
                }
                let point = canvas.point(for: annotation.coordinate)
                let rect = CGRect(
                    x: point.x - side / 2, y: point.y - side / 2, width: side, height: side
                )
                return canvas.view.convert(rect, to: space)
            },
            // No cut. The veil exists so a window shows no more of the page
            // than a truncated CARD shows of the post; a disc shows none of it,
            // so there is nothing to hold back — the stand-in covers the page
            // until the page is what the viewer should be looking at.
            captionEnd: nil,
            depthView: depthView,
            // ⚠️ THE PAGE TRAVELS WHOLE, and this note is the third answer
            // to one question — both earlier ones are kept because each was
            // wrong in a way the next could only be found by living through.
            //
            // FIRST: nothing is carried, the window simply clips the live page.
            // Filmed as the departure content "truncating in the transition
            // window" — a disc is not a card, and clipping a full screen down
            // to 44pt is a keyhole onto one corner of it.
            //
            // SECOND: the stand-in carries a COPY of the page's media, scaled
            // uniformly so it shrinks whole. That fixed the truncation and
            // introduced its own: a viewer playing with the grab saw the media
            // anchored in the window while the post — caption, band, comment
            // stream — faded away over it. A copy of the media is not the post.
            //
            // THIRD, and this one: the page itself is scaled to COVER the
            // window (`RevealStage.pageCovering`), so the whole post travels,
            // live, with its video still playing because it is the page's own
            // surface and a transform leaves bounds alone. Nothing is copied,
            // so nothing can disagree with the original. The stand-in goes back
            // to being what it always was on the opening leg — the marker's
            // face, and only that.
            // ⚠️ THE FACE IS READ AT ASK TIME, like the rect above it. The
            // marker's avatar may still have been loading when this origin was
            // built, and a stand-in that captured the answer then would fly the
            // FALLBACK GLYPH while the map behind it shows the author — which
            // is exactly what was filmed: a transition carrying an icon the
            // viewer never saw on the pin.
            makeDismissStandIn: { [weak canvas] _ in
                // A heard text post's tile (#2952): the window closes onto
                // its words, the tile the map shows.
                if let tile = tileStandIn(canvas, annotation) { return tile }
                return marker(
                    face: face, dress: canvas?.markerCard(for: annotation)?.dress ?? dress,
                    avatar: canvas?.markerCard(for: annotation)?.textAvatar,
                    cover: canvas?.markerCard(for: annotation)?.imageView.image,
                    icon: canvas?.markerCard(for: annotation)?.wornIcon,
                    preview: canvas?.markerCard(for: annotation)?.shownPreview,
                    holds: canvas?.markerCard(for: annotation)?.wornHolds
                )
            },
            makePresentStandIn: { [weak canvas] in
                marker(
                    face: face, dress: canvas?.markerCard(for: annotation)?.dress ?? dress,
                    avatar: canvas?.markerCard(for: annotation)?.textAvatar,
                    cover: canvas?.markerCard(for: annotation)?.imageView.image,
                    icon: canvas?.markerCard(for: annotation)?.wornIcon,
                    preview: canvas?.markerCard(for: annotation)?.shownPreview,
                    holds: canvas?.markerCard(for: annotation)?.wornHolds
                )
            },
            // Nothing to align to. The page holds still and the window opens
            // over it — see `TextRevealOrigin.alignsPageToSource`.
            alignsPageToSource: false,
            pageFit: .covering,
            cornerRadius: corner,
            // A disc's, and the media tile's matched corner: circular both.
            cornerCurve: PinCardView.cornerCurve,
            // ⚠️ THE WINDOW WEARS THE MARKER'S GROUND, AND A DRESSED ICON HAS
            // NONE.
            //
            // This colour is handed to the destination for the length of the
            // transition (`RevealGeometry.sourceFill` -> `setDestinationGround`)
            // so the inside of the window matches the marker it is opening from
            // or closing onto. That is right for a disc — a text marker IS a
            // grey disc, and a BARE icon wears the same disc as its floor.
            //
            // It is wrong for an icon with art. The product asked for no circle
            // there: the marker is a mark on the map and nothing else, so a
            // window closing onto it should end on nothing. It ended on a grey
            // block instead — measured, not deduced: tinting this value magenta
            // put magenta in exactly the reported rectangle.
            //
            // `nil` leaves the page its own ground, which fades out with the
            // page across the close, so the window has nothing left to hold.
            // A bare face (#2792): an icon with art.
            fill: fill,
            setConcealed: concealMarker,
            dismissalDidEnd: dismissalDidEnd
        )
    }

    /// The marker, drawn fresh — the same component the map itself renders, so
    /// the window is the disc's twin at the handshake by construction rather
    /// than by two places agreeing on a radius and a tint.
    ///
    /// `departure` is the picture the window is closing OVER, when there is one.
    /// The card fades its whole face — disc AND glyph, one opaque unit — in over
    /// it, which keeps this a dissolve between two finished drawings rather than
    /// two half-drawn ones.
    /// The stand-in the window becomes: the marker, drawn fresh, wearing
    /// whatever the real one is wearing right now.
    ///
    /// ⚠️ BOTH FACES, and for a while only one of them was carried. A text
    /// marker got its author; a MEDIA marker got a card with no picture in it,
    /// so a close from a text post onto a photo marker was a blank light
    /// rectangle shrinking across the map. It went unseen because the same
    /// marker closed correctly from a MEDIA post — that leg is the hero, and
    /// the hero's own card has always been handed the thumbnail.
    private static func marker(
        face: PinCardView.Face, dress: MapMarkerDress,
        avatar: UIImage? = nil, cover: UIImage? = nil,
        icon: (art: AnimatedIconArt, phase: Int)? = nil,
        preview: (art: AnimatedIconArt, phase: Int)? = nil,
        holds: (icon: Bool, preview: Bool)? = nil
    ) -> UIView {
        let card = PinCardView(frame: CGRect(x: 0, y: 0, width: face.side, height: face.side))
        // Counted for the same reason the hero's card is: the reveal's stand-in
        // is the half of the map's transitions no census could see at all.
        card.markAsTransitionCard()
        card.setFace(face)
        card.setTextAvatar(avatar)
        card.imageView.image = cover
        // The calm map's holds before the art (#2599): what the marker holds
        // the stand-in holds, on the same pose and frame.
        card.wearHolds(holds)
        // After `setTextAvatar`, so the floor is dressed before the icon decides
        // whether to cover it.
        card.setIcon(icon)
        // ⚠️ AFTER the cover, because `setPreviewSheet` writes the sheet's own
        // frame zero over it — which is the point: a stand-in for a video
        // marker must carry the moving picture the viewer was looking at, and
        // fall to the same frame it does.
        card.setPreviewSheet(preview)
        // The marker's furniture — ring, corner badge — so the window
        // opens out of, and closes onto, the marker the viewer sees.
        card.setDress(dress.unlocked)
        card.isUserInteractionEnabled = false
        return card
    }

    /// A heard text post's tile as the window's stand-in (#2952): its
    /// picture, its words at their size on its ground — the face's twin.
    /// Nil when the face shows none.
    private static func tileStandIn(_ canvas: (any MapCanvas)?, _ annotation: any MapMarker) -> UIView? {
        guard let mapbox = canvas as? MapboxCanvas, let picture = mapbox.textTilePicture(for: annotation) else {
            return nil
        }
        let view = UIImageView(image: picture)
        view.contentMode = .center
        view.backgroundColor = mapbox.textTileGround
        view.isUserInteractionEnabled = false
        return view
    }

    /// Whether the window closes onto nothing (#2792, `MapFaceRim`): a bare
    /// face — an icon wearing its art — has no ground to end on; a cover, an
    /// avatar, a name or an icon still waiting for its art do.
    static func closesOnNothing(_ card: PinCardView?, face: PinCardView.Face) -> Bool {
        guard let card else { return false }
        if face == .icon { return card.wornIcon != nil }
        return !card.wearsRim
    }
}
