import UIKit

/// The flying unit's *card* — the view that impersonates a source thumbnail at
/// one end of a hero flight and the full page at the other.
///
/// The hero machinery never names a concrete card type. Each source vends its
/// own (`ZoomTransitionSource.makeZoomFlightCard`), and it is normally the very
/// component the source renders at rest — the map's `PinCardView`, the grid's
/// tile face — which is what makes the frame-0 handshake pixel-identical by
/// construction rather than by two copies of the same radius agreeing.
///
/// Everything here is either a constant of the resting appearance or an
/// animatable channel the flight poses; nothing is transition state.
@MainActor
public protocol ZoomFlightCard: UIView {
    /// Whether the card's live media is putting pixels on screen right now.
    ///
    /// Distinct from `zoomLiveMediaSurface != nil`, which only says the card
    /// HAS one. A card can be present, parented and fully opaque while its live
    /// surface has quietly stopped drawing — and because the card's cover image
    /// sits directly beneath that surface, the cover is then what the viewer
    /// sees. That is a thumbnail pop with every other signal reading healthy,
    /// which is the state this exists to make observable.
    ///
    /// Defaults to `true`: a card with no live media has only its cover, which
    /// is always drawing, so there is nothing that can stop.
    var zoomLiveMediaIsDrawing: Bool { get }

    /// The live surface's full state, for tracing. Empty when there is none.
    /// CoreNavigation cannot ask a `VideoRenderView` anything directly — it
    /// deliberately does not depend on MediaPlayback — so the card reports it.
    var zoomLiveMediaDebugState: String { get }

    /// The card's OWN picture — the still it draws when live media is not
    /// drawing, sitting directly beneath the live surface.
    ///
    /// ⚠️ IT EXISTS FOR THE SAMPLER, because a probe that watches only the live
    /// surface can be watching a view the viewer cannot see. Measured on a
    /// present: a scale sweep on the growing card put the visible content's
    /// best match at s=1.00 (content rigid in the card's frame) while the
    /// sampler reported the live surface already presenting the page's full
    /// width against a card still at 120pt. Both readings were right about
    /// DIFFERENT objects — during that leg the cover is the picture and the
    /// surface is not yet — and the disagreement is only legible with the two
    /// side by side. It also explains a fix that measured clean and was
    /// reported worse: making the surface animate changes its framing at the
    /// instant it takes over from the cover, which turns a hand-over nobody
    /// could see into a jump.
    ///
    /// ⚠️ A REQUIREMENT, not an extension-only member, for the reason
    /// `setZoomContentBlend` states below: through an existential a defaulted
    /// member with no requirement behind it dispatches STATICALLY, so every
    /// card would report `nil` and the sampler would go on watching one view
    /// while claiming to watch two.
    ///
    /// Defaults to nil — a card with no still has nothing to report.
    var zoomCoverSurface: UIView? { get }

    /// Where the live media's picture is drawn INSIDE its surface, in the
    /// surface's own coordinates — the second half of "is the media attached to
    /// the window", and the half the bounds cannot answer.
    ///
    /// A surface can present exactly the card's rect and still draw its picture
    /// somewhere else: `prepareZoomLiveMediaForFlight` records that an
    /// `AVPlayerLayer`'s video rect *snaps* rather than tracking an animation.
    /// Reported so a defect in the PLAYER can be told apart from a defect in
    /// its container, which is otherwise a matter of opinion.
    ///
    /// Nil when there is no live media, or when the render path publishes no
    /// such rect. CoreNavigation cannot name a player type, so the card reports.
    var zoomLiveMediaContentRect: CGRect? { get }

    /// The media's NATIVE aspect, if known.
    ///
    /// The flight lays its surface out at this aspect rather than at the
    /// destination viewport's, because a viewport-sized surface is ALREADY a
    /// crop: the page renders `resizeAspectFill`, so scaling that down to a
    /// tile crops a second time, from the page's crop rather than from the
    /// media. The landing tile renders aspect-fill of the NATIVE media, so the
    /// two disagree and the difference shows as a snap at the landing.
    ///
    /// With the surface at native aspect, scaling it to cover either endpoint
    /// reproduces that endpoint's own aspect-fill exactly, and the card's
    /// animating bounds are the only crop in play.
    ///
    /// Nil falls back to the viewport, which is the previous behaviour.
    var zoomLiveMediaNativeSize: CGSize? { get }

    /// The card's STILL picture — its cover and, on a map marker, the baked
    /// preview animating over it — as one view the flight can pose by
    /// transform, exactly as it poses the live surface (#539).
    ///
    /// ⚠️ WHY A STILL NEEDS IT TOO. Left full-bleed and aspect-filled, a still
    /// is re-cropped by every frame of the card's morph: a marker's square
    /// crop of a 9:16 clip, stretched into a portrait page, zooms further and
    /// further into the face and lands on a framing the page does not have.
    /// Laid out once at the picture's native aspect and scaled uniformly, the
    /// card's bounds are the only crop in the flight, and both ends are that
    /// end's own aspect-fill.
    ///
    /// Nil keeps the still full-bleed and aspect-filled, as before.
    var zoomStillMediaSurface: UIView? { get }

    /// The still picture's native aspect — what `zoomStillMediaSurface` is
    /// laid out at when no live surface states one.
    var zoomStillMediaNativeSize: CGSize? { get }

    /// The radius the card rests at on its source (a pin's 12pt, a mosaic
    /// brick's 10pt). The flight sweeps between this and the display's own
    /// corner radius.
    var zoomRestingCornerRadius: CGFloat { get }

    /// Furniture that belongs to the card *at rest* and must not survive into
    /// the page pose — the pin's border ring, a tile's counter overlay and play
    /// badge. Faded out as the card leaves its source and back in as it
    /// returns, so a landed card never pops its furniture on.
    ///
    /// Also the insertion anchor for the destination's chrome replica, which
    /// goes *below* it: at the source end the resting chrome must read as the
    /// source's own, over everything.
    var zoomRestingChrome: UIView? { get }

    /// Where the destination's chrome replica rides (#539): a view that
    /// CLIPS to the card's current rounded shape, in the card's own
    /// coordinate space. A card whose root cannot clip — the map's pin lets
    /// its flag border and badge overhang — hands its clipping content view
    /// here, or the replica's legibility scrim draws a square-cornered veil
    /// past the window's rounded corners. Defaults to the card itself.
    var zoomChromeContainer: UIView { get }



    /// The surface live media renders on — non-nil only while the card is
    /// actually carrying live media. Typed as `UIView` to keep this module
    /// playback-agnostic; the card owns the concrete render type.
    var zoomLiveMediaSurface: UIView? { get }

    /// The surface a present will mirror the ARRIVING page's player onto,
    /// while it carries nothing yet (#2033) — nil once it carries media.
    ///
    /// ⚠️ POSED FROM TAKE-OFF, BEFORE IT HAS ANYTHING TO SHOW. The page's
    /// first frame lands mid-flight, after the pose blocks ran; a surface
    /// posed then (a display link a frame behind, or an animation added to
    /// the running animator, which starts the curve again from rest) lags
    /// the card all the way down — filmed as a picture smaller than its
    /// window, pinned to its top-left corner. Reserved, it rides the card's
    /// own animation from the first frame, invisible, and only its contents
    /// arrive late. Not "drawing": the landing gate still reads
    /// `zoomLiveMediaIsDrawing`.
    var zoomReservedLiveMediaSurface: UIView? { get }

    /// Offers the card a chance to adopt live media, by handing its own
    /// surface to `mirror` and showing it if the mirror took. Called once when
    /// the flight is built, and only when the card is not already live.
    func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool)

    /// Takes ownership of a media view that is ALREADY rendering, in place of
    /// the card's own surface.
    ///
    /// Preferred over `adoptZoomLiveMedia`, and the difference is visible: a
    /// mirror is a second `AVPlayerLayer`, which carries no decoded frame and
    /// reports `isReadyForDisplay == false` for ~70-100ms while the other side
    /// is already hidden — the flash at the start of the flight. Moving a view
    /// that is mid-playback has no such window. Typed loosely to keep this
    /// module playback-agnostic; cards downcast and ignore what they do not
    /// recognise.
    func adoptZoomLiveMediaView(_ view: UIView)

    /// Brings live media the card has JUST adopted up over the card's own
    /// picture, across `duration`, instead of swapping to it.
    ///
    /// Only the present leg asks for this, and only when the card took off
    /// with no player: what arrives mid-flight is the destination's picture,
    /// and the card's cover is the source's. Fading one over the other is the
    /// same law the reveal transition runs on — nothing fades OUT; the arrival
    /// comes up over a departure that stays fully drawn.
    ///
    /// A card that adopts a surface it was ALREADY flying (the dismiss leg's
    /// donation, a live-previewing marker mirrored at build time) has no such
    /// pair and does nothing. Default: nothing — the card's own adopt already
    /// decided how its media appears.
    func fadeInAdoptedLiveMedia(over duration: TimeInterval)

    /// Holds a surface adopted MID-FLIGHT invisible until the card has landed.
    ///
    /// ⚠️ A SURFACE THAT ARRIVES MID-FLIGHT CANNOT BE POSED EXACTLY, and the
    /// reason is structural rather than a bug to find. Every pose that is exact
    /// runs INSIDE the flight's animation block, so CoreAnimation interpolates
    /// the card and its picture on one curve in one frame. A surface acquired
    /// after that block has run has missed it: the only driver left is
    /// `ZoomLiveMediaRetry`'s display link, which is a frame behind by
    /// construction — measured at -47.6% of the card's width at the fastest
    /// part of a present, and filmed as a hard vertical seam between sharp
    /// video and the blurred cover it had not reached.
    ///
    /// So it is not shown until it can be right. At the landing the card IS the
    /// page, the surface's pose is exact by definition, and the fade that
    /// follows crosses no geometric gap at all. Measured on the present it
    /// replaces: the arriving video was drawn 263.68pt wider than its window at
    /// frame 2, and still 79.36pt wider at the frame its cross-dissolve made it
    /// opaque — two framings of one picture, dissolved into each other, which
    /// is what "le média se redimensionne" was.
    ///
    /// Only the arm that fades applies it: a card adopting its OWN surface
    /// (`fadesIn == false`) is showing the same picture it already showed, and
    /// has nothing to hold back.
    ///
    /// Default: nothing — a card that cannot hold its media simply arrives as
    /// it did before.
    func holdAdoptedLiveMediaUntilLanding()

    /// When true the card sizes its own live surface to its bounds, and the
    /// flight leaves the surface's transform alone.
    ///
    /// The alternative — a surface laid out at PAGE size and driven by a
    /// uniform scale — always renders the page's crop, whatever shape the card
    /// currently is. Measured against a 402x874 page: a 2:1 landscape brick
    /// shows only 22.9% of that surface vertically, so takeoff jumps from the
    /// tile's wide aspect-fill to a thin band of a page-shaped video. A 1:2
    /// portrait brick shows 92.3% and looks fine, which is exactly why the
    /// artifact reads as "landscape only".
    ///
    /// Tracking the card's bounds lets `resizeAspectFill` recompute the crop at
    /// every instant, so the morph is continuous at any aspect. Default false
    /// keeps the uniform-scale behaviour for cards that rely on it.
    var zoomLiveMediaTracksCardBounds: Bool { get }

    /// Rounds the card and any furniture that must round with it. Animatable:
    /// called inside an animation block, it sweeps.
    func setZoomCornerRadius(_ radius: CGFloat)

    /// How far the card has blended toward its OWN, resting content: `1` is the
    /// source's face (a pin's cover, or its icon), `0` the picture of the page
    /// at the other end of the flight — which the source hands the card before
    /// takeoff, or does not, in which case there is nothing to blend and this
    /// does nothing.
    ///
    /// It exists because the two ends of a flight are not always the same
    /// picture. A post dismissed onto the marker it came from is one picture at
    /// both ends and must not blend at all; a post dismissed onto a DIFFERENT
    /// marker is two, and swapping them in a frame at the landing is a pop.
    ///
    /// ⚠️ ONLY EVER TWO PICTURES. The fade law this module keeps re-learning —
    /// the chrome alphas excluded from `ZoomFlight.poseInterpolated`, the
    /// caption's beat in `RevealTransition`'s window law — is an argument about
    /// TEXT and LINE ART: blending two runs of text draws both of them, so a
    /// fade only works against nothing. Two OPAQUE photographs at 50/50 sum to
    /// an opaque frame, so the objection does not reach them. It does still
    /// reach a card whose other end is line art (a symbol on a disc): that
    /// operand must blend as the disc AND the glyph, one opaque unit, never the
    /// glyph alone over a see-through ground.
    ///
    /// Animatable: called inside an animation block, it sweeps.
    ///
    /// ⚠️ A REQUIREMENT, not merely a defaulted extension member. Every piece
    /// of machinery here holds the card as `any ZoomFlightCard` (`ZoomFlight`
    /// poses one; both drivers pass one around; `ZoomFlightInterruptor` vends
    /// one), and a protocol-extension member with no requirement behind it
    /// dispatches STATICALLY through an existential — the conformer's override
    /// invisible, the default the only answer anyone ever gets. That trap has
    /// already shipped once in this file's neighbourhood
    /// (`ZoomTransitionSource.zoomLiveMediaSurfaceIfReady`) and cost a whole
    /// investigation; `ZoomExistentialDispatchTests` is the standing guard.
    ///
    /// Defaults to nothing: a card with one picture has nothing to blend.
    func setZoomContentBlend(_ t: CGFloat)

    /// Installs the LANDING's own moving picture as the blend's rising operand.
    ///
    /// The blend's two operands are pictures, and for a landing that is a CLIP
    /// the picture it deserves is the clip. Given only a still, the card fades
    /// up a thumbnail of the very video the row is about to play — which is what
    /// "the destination appears as a thumbnail" is.
    ///
    /// ⚠️ A REQUIREMENT, not an extension-only member, for the reason
    /// `setZoomContentBlend` states above it: a defaulted member with no
    /// requirement behind it dispatches STATICALLY through the existential the
    /// flight holds, so the card's override is never called.
    ///
    /// ⚠️ AND THE CARD MUST NEVER WRITE THIS VIEW'S OWN ALPHA. A live surface's
    /// alpha belongs to `revealOnFirstFrame`, whose whole job is to hold it at 0
    /// until a frame exists; two drivers on one layer property is a defect this
    /// codebase has already lived through. The card fades the CONTAINER it puts
    /// this in instead.
    func setZoomLandingLiveMedia(_ view: UIView)

    /// The content blend AS DRAWN right now (`setZoomContentBlend`'s value
    /// on the presentation layer, mid-animation included): 1 the card's own
    /// content, 0 the picture at the other end. What rides the picture's
    /// curve reads it every frame (`ZoomArrivalLiveMedia`, #2926). Nil — the
    /// default — for a card that draws no blend.
    ///
    /// ⚠️ A REQUIREMENT, for the reason `setZoomContentBlend` gives.
    var zoomPresentedContentBlend: CGFloat? { get }

    /// Re-anchors the live surface for a flight. An `AVPlayerLayer` whose
    /// *bounds* animate does not track the animation smoothly — its video rect
    /// snaps — so the surface is laid out once at destination size and driven
    /// purely by a uniform-scale transform while the card's animating bounds do
    /// the crop morph.
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize)

    /// `prepareZoomLiveMediaForFlight` for the still surface (#539): laid out
    /// once at `destinationSize`, centred, and posed by transform from here on.
    func prepareZoomStillMediaForFlight(destinationSize: CGSize)

    /// Draws the card's resting drop shadow onto `layer`. The card clips, so it
    /// cannot cast one itself; the flight puts a stand-in behind it. Defaults
    /// to nothing — a mosaic brick rests flat against its neighbours, and the
    /// stand-in stays inert.
    func applyZoomRestingShadow(to layer: CALayer)

    /// The live surface this card adopted is NOT drawing after the first-frame
    /// hold ran out. A card that made itself transparent beneath a surface
    /// that had a frame (to avoid a one-pass blink) must bring its cover back:
    /// otherwise the flight carries an empty window over a page whose own
    /// surface it has just taken. Defaults to nothing.
    func zoomLiveMediaDidStall()

    /// The flight has put this card inside a page WINDOW (`ZoomPageWindowCard`,
    /// a framed flight), whose ground is black. A card that made itself
    /// transparent beneath a surface that had a frame — so the lagging first
    /// composite would show the source through it — would show that black
    /// instead, so it must keep its cover. Defaults to nothing.
    func zoomCardDidEnterPageWindow()
    /// Whether the source still shows the post right under the card: true
    /// from a present's take-off until its frame-0 gate hides the source
    /// (#3003). Meanwhile a card — and its page window — stays transparent
    /// beneath a surface that had a frame, even in a window: an opaque cover,
    /// then the window's black, showed under a fresh surface that had not
    /// composited yet, where the source would have shown the post. Defaults
    /// to nothing.
    func zoomSourceShowsUnderCard(_ shows: Bool)

    /// The rim the card wears round its edge at rest — the map face's white
    /// ring — or nil. A page WINDOW (`ZoomPageWindowCard`) draws it on ITS
    /// edge instead (#2773): the picture's card is no longer the outline the
    /// viewer reads, the window is. Defaults to nil.
    var zoomRestingRim: ZoomRestingRim? { get }

    /// The outline the card rests on at its source when it is not a rounded
    /// rectangle (#2949): a map face's tile. The flight tends to it all the
    /// way (`ZoomFlightOutline`) and lands on it pixel for pixel. Nil — the
    /// default — flies on the corner alone, as every hero did before.
    ///
    /// ⚠️ A REQUIREMENT, for the reason `setZoomContentBlend` gives.
    var zoomRestingOutline: ZoomRestingOutline? { get }

    /// Shapes the card to an outline of `corner` at its own bounds, every
    /// frame the flight tends to its outline; nil takes the shape off. The
    /// default masks the card itself (`ZoomOutlineLayers.mask`, whose sides
    /// ride the card's bounds); a card whose rim is a border strokes the
    /// outline instead, where a border would follow a circular corner.
    ///
    /// ⚠️ A REQUIREMENT, for the reason `setZoomContentBlend` gives.
    func applyZoomOutline(_ corner: ZoomOutlineCorner?)
}

/// A card's resting rim (#2773): its colour, as worn on the source at the tap
/// — never re-resolved from the flight's traits — and its width, in points.
public struct ZoomRestingRim: Equatable {
    public let color: UIColor
    public let width: CGFloat

    public init(color: UIColor, width: CGFloat) {
        self.color = color
        self.width = width
    }
}

public extension ZoomFlightCard {
    var zoomChromeContainer: UIView { self }
    var zoomLiveMediaIsDrawing: Bool { true }
    var zoomLiveMediaDebugState: String { "" }
    var zoomCoverSurface: UIView? { nil }
    var zoomLiveMediaContentRect: CGRect? { nil }
    var zoomLiveMediaNativeSize: CGSize? { nil }
    var zoomLiveMediaSurface: UIView? { nil }
    var zoomReservedLiveMediaSurface: UIView? { nil }
    func adoptZoomLiveMedia(_ mirror: (UIView) -> Bool) {}
    func adoptZoomLiveMediaView(_ view: UIView) {}
    func fadeInAdoptedLiveMedia(over duration: TimeInterval) {}
    func holdAdoptedLiveMediaUntilLanding() {}
    var zoomLiveMediaTracksCardBounds: Bool { false }
    func setZoomContentBlend(_ t: CGFloat) {}
    func setZoomLandingLiveMedia(_ view: UIView) {}
    var zoomPresentedContentBlend: CGFloat? { nil }
    func prepareZoomLiveMediaForFlight(destinationSize: CGSize) {}
    var zoomStillMediaSurface: UIView? { nil }
    var zoomStillMediaNativeSize: CGSize? { nil }
    func prepareZoomStillMediaForFlight(destinationSize: CGSize) {}
    func applyZoomRestingShadow(to layer: CALayer) {}
    func zoomLiveMediaDidStall() {}
    func zoomCardDidEnterPageWindow() {}
    func zoomSourceShowsUnderCard(_ shows: Bool) {}
    var zoomRestingRim: ZoomRestingRim? { nil }
    var zoomRestingOutline: ZoomRestingOutline? { nil }
    func applyZoomOutline(_ corner: ZoomOutlineCorner?) {
        ZoomOutlineLayers.mask(self, corner: corner)
    }
}
