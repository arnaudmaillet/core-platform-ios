import UIKit

// MARK: - The hero's two roles (#2984)
//
// The owner's model of a hero (2026-12-16): ONE view is the transition
// window, another holds the shared content. The window is the post's outline;
// the content is a live view laid out by its owner, never a snapshot. A media
// post's window is its page window (`ZoomPageWindowCard`) or, for a filling
// flight, the card itself, and its content is the picture (cover + live
// surface). A text post's window will be its container and its content its
// words (#2985).
//
// Both roles are named for what they are, not for media: every flying unit is
// a `ZoomFlightCard`, which IS both roles, so the drivers that move "the
// card" (springs, grab, catch, landing, teardowns) move the window by
// construction, as they already did for `ZoomPageWindowCard`.

/// How a flight's content differs between its two ends (#2984). The content
/// declares it (`ZoomFlightContent.zoomContentRelation`); the flight reads it
/// ONCE, at staging, and never guesses it from the call site.
///
/// ⚠️ THE LAW BEHIND THE THREE CASES: never two texts on screen at once (the
/// owner, 2026-12-16, #2983). A fade only works against NOTHING, because two
/// half-drawn runs of text draw both. A plain cross-fade of two texts is a
/// double exposure for the whole flight, and stays rejected.
public enum ZoomContentRelation: Sendable, Equatable, CaseIterable {
    /// Both ends lay the content out the same way: same component, same
    /// column, same line breaks (a list row ↔ the text page). ONE view, laid
    /// out once for the larger end; the window is the crop that opens or
    /// closes over it. Only what exists at one end only (a truncation tail, a
    /// Follow button) fades, each against nothing, never two at once.
    case sameLayout
    /// The same post at a different width, so different line breaks (a shelf
    /// card, a grid tile, the map tile). Fade THROUGH THE GROUND: the
    /// departure's words ride the window, scaled with it and never re-laid
    /// out, and fade out first; the window's ground alone; then the arrival's
    /// words fade in. Shared anchors (the author's face and name when both
    /// ends draw them) are one view that flies continuously.
    case differentLayout
    /// The two ends are different pictures, or a picture and words: the
    /// two-operand blend (`ZoomFlightContent.setZoomContentBlend`), one
    /// operand opaque behind, only the other fades. Every picture's flight is
    /// this one: with the same picture at both ends the blend is inert and
    /// the picture flies as one view, exactly as before #2984. A picture and
    /// words (#2987) fly as `ZoomMixedEndsCard`: the landing's content opaque
    /// behind, the page's fading over it.
    case differentKind

    /// Whether the FLIGHT places the content in its window — a picture's page
    /// framing, cover at the tile end to fitted at the page end
    /// (`ZoomPageFraming`) — rather than the content placing itself from
    /// each pose (`ZoomContentPose.windowSize`).
    ///
    /// ⚠️ NO LAYOUT PASS PLACES THE CONTENT DURING A FLIGHT (#255, paid for
    /// twice). A frame written from `layoutSubviews` under a running animator
    /// replaces the model the animation rides on. Words laid out once must
    /// keep their size: resizing them is a layout pass, so the flight never
    /// writes their frame, and they move by frame origin, transform and mask
    /// only, inside the window's own animation block.
    public var flightPlacesContent: Bool { self == .differentKind }
}

/// The CONTENT role (#2984): a live view, laid out by its owner before
/// take-off, never a snapshot, that the window carries.
///
/// What the contract answers, whatever the content (each feature issue checks
/// its own):
/// - **Built per leg, from the live model.** The source builds it at every
///   staging (`ZoomTransitionSource.makeZoomFlightCard`), so a close carries
///   today's likes, stake, comment count and Follow, laid out with the current
///   traits (Dynamic Type changed since the open). The flight never holds the
///   source's own cell: the content is a twin built from the same component.
/// - **Not ready at take-off** (a cold open): the content owns its readiness.
///   It keeps what it cannot draw yet in a container whose alpha only it
///   writes, and fades it in when the model arrives; meanwhile the window
///   flies its ground and the shared anchors, never a black or empty window.
///   The flight's pose writes only the parts below, never that container: one
///   driver per alpha.
/// - **Taps during a flight** are ignored: the flight's shield takes every
///   touch and the content is not interactive (`ZoomFlight.build`), so links,
///   mentions and hashtags are not tappable while flying.
/// - **Source gone at the close**: `ZoomTransitionGeometry.centeredFallback`,
///   unchanged. **Reduce Motion**: the native push and pop
///   (`HeroMotionPolicy`), unchanged.
///
/// ⚠️ EVERY MEMBER IS A REQUIREMENT, with a default: the flight holds the
/// content as an existential, and a defaulted member with no requirement
/// behind it dispatches STATICALLY — the conformer's override invisible
/// (`ZoomTransitionSource.zoomLiveMediaSurfaceIfReady` shipped that trap;
/// `ZoomExistentialDispatchTests` is the standing guard).
@MainActor
public protocol ZoomFlightContent: UIView {
    /// How the content's two ends differ. Read once, at staging. Default
    /// `.differentKind`: a picture, whose blend is inert when both ends are
    /// the same picture — every flight before #2984.
    var zoomContentRelation: ZoomContentRelation { get }

    /// How far the content has blended toward its OWN, resting content: `1`
    /// is the source's face (a pin's cover, or its icon), `0` the picture of
    /// the page at the other end of the flight — which the source hands the
    /// card before takeoff, or does not, in which case there is nothing to
    /// blend and this does nothing. The flight's progress channel for every
    /// relation: every pose sets it, inside its animation block.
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
    /// dispatches STATICALLY through an existential.
    ///
    /// Defaults to nothing: a card with one picture has nothing to blend.
    func setZoomContentBlend(_ t: CGFloat)

    /// The content blend AS DRAWN right now (`setZoomContentBlend`'s value
    /// on the presentation layer, mid-animation included): 1 the card's own
    /// content, 0 the picture at the other end. What rides the picture's
    /// curve reads it every frame (`ZoomArrivalLiveMedia`, #2926). Nil — the
    /// default — for a card that draws no blend.
    var zoomPresentedContentBlend: CGFloat? { get }

    /// Poses the content's parts for `pose`: the alphas of what both ends
    /// share and of what only one end draws, and — the content placing
    /// itself (`ZoomContentRelation.flightPlacesContent` false) — its frame
    /// ORIGIN and transforms for the window's size. Never a size, never a
    /// layout pass.
    ///
    /// Called by the flight only for `.sameLayout` and `.differentLayout`
    /// (`ZoomContentPoser`): directly when posed outside an animation, inside
    /// keyframes sampled from the pose's own curve when posed inside one, so
    /// the alphas follow the law rather than the flight's linear sweep.
    /// Default: nothing — a picture's content is posed by its blend.
    func applyZoomContentPose(_ pose: ZoomContentPose)

    /// Whether the content places itself in its window rather than being
    /// placed by the flight (#2987): words, and a content whose two ends are
    /// different kinds (`ZoomMixedEndsCard`), whose relation is
    /// `.differentKind` and whose parts are still its own to place. Nil — the
    /// default — as its relation says (`ZoomContentRelation.flightPlacesContent`),
    /// so the relation is still read once.
    var zoomContentPlacesItself: Bool? { get }

    /// Whether the content is WORDS (#2987): what decides, with the page's
    /// own content, whether a close's two ends differ in kind. Nil — the
    /// default — as its relation says: words unless `.differentKind`. A
    /// picture OF words (the map's heard text tile, #2952) says true: a
    /// page's words must never fade over it.
    var zoomContentDrawsWords: Bool? { get }

    /// What the content stands on at its own end (#2987): the ground of the
    /// landing it is the twin of — a list's ground under a row of words. A
    /// close whose two ends differ takes it as its window's ground, so the
    /// departing content fades over the colour it lands on. Nil — the
    /// default — for a content that covers its window (a picture).
    var zoomContentGround: UIColor? { get }
}

public extension ZoomFlightContent {
    var zoomContentRelation: ZoomContentRelation { .differentKind }
    func setZoomContentBlend(_ t: CGFloat) {}
    var zoomPresentedContentBlend: CGFloat? { nil }
    func applyZoomContentPose(_ pose: ZoomContentPose) {}
    var zoomContentPlacesItself: Bool? { nil }
    var zoomContentDrawsWords: Bool? { nil }
    var zoomContentGround: UIColor? { nil }
}

/// The WINDOW role (#2984): the post's outline — its frame, its corner and
/// its curve, its ground and its rim — around a live content.
///
/// Everything that moves "the card" today moves the window: the present and
/// tap-back springs, the grab's float and shrink, the mid-air catch, the
/// landing, every teardown. A filling flight's card is its own window and its
/// own content; a page window (`ZoomPageWindowCard`) holds the picture's card
/// as its content.
///
/// ⚠️ REQUIREMENTS, for the reason `ZoomFlightContent` gives.
@MainActor
public protocol ZoomFlightWindow: UIView {
    /// What the window carries. A filling card: itself.
    var zoomWindowContent: any ZoomFlightContent { get }

    /// Rounds the window and any furniture that must round with it.
    /// Animatable: called inside an animation block, it sweeps.
    func setZoomCornerRadius(_ radius: CGFloat)

    /// Shapes the window to `path`, a box of `size` in its own space, every
    /// frame the flight tends to its outline (#2949); nil takes the shape off.
    /// The default masks the window's own layer; a card whose rim is a border
    /// strokes `path` instead, where a border would follow a circular corner.
    func applyZoomOutline(_ path: CGPath?, size: CGSize)
}

public extension ZoomFlightWindow {
    func applyZoomOutline(_ path: CGPath?, size: CGSize) {
        ZoomOutlineLayers.mask(layer, path: path, size: size)
    }
}
