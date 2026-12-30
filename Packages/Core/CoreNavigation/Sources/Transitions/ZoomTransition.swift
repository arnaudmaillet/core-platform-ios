import CoreNavigation
import DesignSystem
import UIKit

/// The two-sided contract for a hero/zoom transition: a thumbnail on one screen
/// expands to fill another, and drags back into the exact same spot on dismiss.
///
/// It lives in CoreNavigation — a module both the source and destination
/// features already depend on — so neither feature imports the other. Two pairs
/// use it today: a Maps pin and a For You grid tile are both
/// `ZoomTransitionSource`s, and the snap feed is the
/// `ZoomTransitionDestination` for each. The animator reads geometry from both
/// sides and never needs their concrete types.
/// ⚠️ ONE CAPABILITY, BOTH LEGS (#2926): the END A FLIGHT LANDS ON may show
/// its own moving picture on the card, under the departure's blend, so the
/// fade goes from a moving picture into a moving picture — never into a still
/// that only starts moving after the landing.
///
/// Which end that is depends on the leg, and the capability does not: a
/// dismissal lands on its SOURCE (a map face), a present on its DESTINATION
/// (the post's page). `ZoomTransitionSource` and `ZoomTransitionDestination`
/// both refine this protocol, and `ZoomFlight.build` asks the one the flight
/// lands on (`ZoomArrivalLiveMedia`). The other end is never asked.
///
/// The end that answers owns what it hands over: the surface is joined to the
/// player it will show once landed (that player held for the flight, outside
/// any budget), and it is given back when the flight ends — at the landing,
/// where this end adopts the same player with no reload, or at an abandon.
///
/// ⚠️ REQUIREMENTS, with defaults, for the existential-dispatch reason
/// `zoomLiveMediaSurfaceIfReady` spells out: both ends are held as
/// existentials everywhere (`ZoomExistentialDispatchTests`).
@MainActor
public protocol ZoomArrivalLiveMediaProviding: AnyObject {
    /// The arrival end's live picture, asked ONCE as the flight is built: a
    /// view already joined to the player this end shows after the landing.
    /// It fades itself in on its first frame — its alpha is its own, never the
    /// card's — so the still under it stays until there is a picture. Nil
    /// (the default): the card lands on its still, as every flight did.
    func zoomArrivalLiveMediaSurface() -> UIView?

    /// How far the card's picture has crossed to this end: 0 is all
    /// departure, 1 all arrival — the blend AS DRAWN, every frame the card is
    /// in the air after `zoomArrivalLiveMediaSurface` answered. What rides the
    /// picture's curve (the two ends' sounds) reads it here. Default nothing.
    func zoomArrivalDidCross(_ share: CGFloat)
}

public extension ZoomArrivalLiveMediaProviding {
    func zoomArrivalLiveMediaSurface() -> UIView? { nil }
    func zoomArrivalDidCross(_ share: CGFloat) {}
}

@MainActor
public protocol ZoomTransitionSource: ZoomArrivalLiveMediaProviding {
    /// The on-screen rect the hero starts from (present) / returns to (dismiss),
    /// in `container`'s coordinate space. Recomputed at dismiss time, since the
    /// source may have moved (a panned map, a scrolled grid).
    func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect

    /// `true` when the source is currently on screen; a dismiss to an off-screen
    /// source falls back to a centered shrink-and-fade instead of flying to a
    /// rect that isn't visible.
    var zoomSourceIsOnScreen: Bool { get }

    /// The flying card: normally the same component the source renders at rest,
    /// configured from the same data, so the handshake is exact by
    /// construction rather than by agreement.
    func makeZoomFlightCard() -> any ZoomFlightCard

    /// Hide (`true`) the real source view while its twin is flying, and restore
    /// it (`false`) when the flight is over. Called inside the same transaction
    /// that installs or retires the card, so no frame can render both — or
    /// neither.
    func setZoomSourceHidden(_ hidden: Bool)

    /// ⚠️ ASKED AGAIN, LATER, when the card took off carrying a still.
    ///
    /// A hero can only fly what is already playing, and at flight-build time a
    /// tile may hold no player yet — it was denied one while the feed was
    /// decelerating, or its stream is still resolving. The flight then carries
    /// the thumbnail for its whole length even though the picture arrives a few
    /// frames later: the intermittent "the player did not attach" that nobody
    /// could reproduce on demand, because it depends on how long the viewer
    /// waited before tapping.
    ///
    /// So `ZoomLiveMediaRetry` keeps asking for a bounded window and adopts a
    /// surface the moment one exists. Returning nil is always allowed and
    /// always means the same thing — nothing to fly YET.
    ///
    /// ⚠️ A REQUIREMENT, not merely a defaulted extension member: the retry
    /// holds sources as `any ZoomTransitionSource`, and a protocol-extension
    /// method with no requirement behind it dispatches STATICALLY — every
    /// conformer's override is invisible through the existential and the
    /// default's `nil` is the only answer anyone ever gets.
    func zoomLiveMediaSurfaceIfReady() -> UIView?

    /// Whether the card this source is about to fly will render a LIVE player
    /// — the one the destination's own page would be sharing.
    ///
    /// The destination suppresses its own playback for the length of a
    /// presenting flight (`zoomTransitionWillBegin`), because several layers on
    /// one player are resolved by whichever attached LAST: a page that starts
    /// mid-flight blanks the card flying in front of it. That is the entire
    /// justification, and it holds only while the card really is flying that
    /// player.
    ///
    /// A marker showing a baked sprite sheet is not flying one. No player
    /// exists on that side, nothing can be stolen, and deferring buys the
    /// viewer a beat of poster-then-black on arrival to avert a hazard that
    /// cannot occur. Answering `false` lets the page start decoding at take-off
    /// instead of at the landing.
    ///
    /// ⚠️ ASKED ONCE, AT STAGING, AND NEVER AGAIN — so a source that may
    /// acquire a player LATER must say `true` while it still holds none. That
    /// is every grid tile: `zoomLiveMediaSurfaceIfReady` exists precisely
    /// because a tile denied a player at the tap can be handed one three frames
    /// into the flight, and a `false` read at staging would be a lie by the
    /// time the card took off. The question is what this flight CAN carry, not
    /// what it is carrying at this instant.
    ///
    /// ⚠️ A REQUIREMENT rather than a defaulted extension member, for the
    /// reason `zoomLiveMediaSurfaceIfReady` spells out above: the controller
    /// holds its source as `any ZoomTransitionSource`, through which an
    /// extension member with no requirement behind it dispatches STATICALLY and
    /// every conformer's answer is invisible.
    ///
    /// Default `true` — what every source did before this was asked.
    var zoomFlightCarriesLivePlayer: Bool { get }

    /// Whether a page of WORDS flies out of this source and back into it, as a
    /// picture's does (#3229). Asked at each flight, and told to the
    /// destination as it is presented (`zoomSourceTakesWords`), which then
    /// closes its text pages through the hero too.
    ///
    /// Default false: a page of words opens and closes with the stack's own
    /// push (#3019), and a flight is a picture's.
    ///
    /// ⚠️ A REQUIREMENT, for the reason `zoomLiveMediaSurfaceIfReady` gives.
    var zoomTakesPageOfWords: Bool { get }

    /// Whether the page this source opens is one of words — known here before
    /// the destination holds its post (#2723). Default false.
    var zoomOpensOnWords: Bool { get }

    /// The view the depth cue should recede, when it is not the presenter's
    /// whole view.
    ///
    /// The cue is a scale about the receding view's centre, so *everything*
    /// inside it both shrinks and drifts toward that centre. On a map that is
    /// exactly right — the map IS the content. On a screen that carries its own
    /// chrome, it is not: a filter tray pinned near the bottom edge visibly
    /// slides up and shrinks while the app's tab bar, which lives outside the
    /// presenter, stays nailed down — measured here at 17pt of travel and a 5%
    /// size change, against a tab bar that moved 0. Half the furniture drifting
    /// and half of it grounded reads as a glitch rather than as depth.
    ///
    /// Naming a narrower view puts the cue on the content and leaves the chrome
    /// alone. The chrome still cross-fades under the flight's dim, which is a
    /// pure opacity change and stays put. Default `nil` keeps the presenter's
    /// whole view, which is what a map wants.
    var zoomPresenterDepthView: UIView? { get }

    /// Last chance to move before a *dismissal* stages: the source may need to
    /// bring the landing target on screen (a grid scrolling a tile into view)
    /// or re-point at what the destination ended on. Called before the landing
    /// rect is read. Defaults to nothing — a map pin is wherever the map left it.
    func zoomSourceWillStageDismissal()

    /// The dismissal staged by `zoomSourceWillStageDismissal` will NOT land:
    /// the grab was cancelled, or the close was caught and thrown back. The
    /// page is staying, so whatever the staging started for a landing has to
    /// stand down — a landing picture still being demanded, a playback scope
    /// pointed at the landing row (which kept that row's player running,
    /// hidden under the page, until the final close).
    ///
    /// Concealment is NOT this hook's business: the settlement keeps the
    /// source concealed, since the page it impersonates is still up.
    /// Default is nothing.
    func zoomSourceDidAbandonDismissal()

    /// A close's card is on its way home and lands in `duration`: whatever this
    /// side brings back around the card (a name, a halo) comes back over that
    /// time, at rest as the card lands and not after it (#3206). Called once
    /// the landing is certain to be flown: a tap back's staging, or a grab let
    /// go past its threshold. A tap back caught in the air may still be
    /// abandoned (`zoomSourceDidAbandonDismissal`). Default is nothing.
    ///
    /// ⚠️ A REQUIREMENT, read through the existential
    /// (`zoomLiveMediaSurfaceIfReady`).
    func zoomLandingDidStart(over duration: TimeInterval)

    /// Takes the flight card's live media view at LANDING, so this side is
    /// already rendering before the card is removed.
    ///
    /// Without it the card disappears and the target starts its own player,
    /// whose fresh layer is blank for ~100ms — the flash at the END of the
    /// flight. The view travels source -> card -> destination (and back on a
    /// dismissal) and is never re-created, so there is nothing to wait for.
    func zoomAdoptLiveMediaView(_ view: UIView)


    /// Whether the surface this side will show after landing is already
    /// rendering a decoded frame.
    ///
    /// The card is posed exactly over the source at landing and shows the same
    /// content, so it can be held for a few frames while the answer is false —
    /// which is what turns an unavoidable `isReadyForDisplay` dip into
    /// something the viewer never sees. Default true: a source with no live
    /// media has nothing to wait for.
    var zoomLandingMediaIsReady: Bool { get }

    /// The time in its clip of the picture this source is showing, when it is
    /// a clip played back as something other than a player — a map marker's
    /// baked preview sheet (#625). The destination starts its own playback
    /// there instead of at zero, so the live picture that takes over at the
    /// landing is the same moment the card flew, not a different pose of it.
    ///
    /// ⚠️ A REQUIREMENT for the reason `zoomLiveMediaSurfaceIfReady` gives:
    /// read through the existential. Default nil: nothing to line up.
    var zoomFlightMediaTime: TimeInterval? { get }

    /// How a close lands on this source (#3006): it settles (the default),
    /// or it bounces — a small dip under the source's size and back. An
    /// OPTION of the one hero (the owner, 2026-12-17: "off by default, on for
    /// the map's annotations"), not a second landing. Asked when the close
    /// stages, after `zoomSourceWillStageDismissal`, so a source landing
    /// somewhere else than it took off answers for where it lands.
    ///
    /// ⚠️ A REQUIREMENT, read through the existential
    /// (`zoomLiveMediaSurfaceIfReady`).
    var zoomLanding: HeroLanding { get }
}

/// How a hero's close lands on its source (#3006).
public enum HeroLanding: Sendable, Equatable {
    /// The card eases onto the source at its size and hands over.
    case settles
    /// The card arrives, dips a little under the source's size
    /// (`ZoomLandingBounce.heroDip`, about 4.5 %) and comes back to EXACTLY
    /// its size; only then does it hand over (#2934: a hand-off under the
    /// face's size read as the face jumping bigger).
    case bounces
}

public extension ZoomTransitionSource {
    func zoomLiveMediaSurfaceIfReady() -> UIView? { nil }
    var zoomFlightCarriesLivePlayer: Bool { true }
    var zoomTakesPageOfWords: Bool { false }
    var zoomOpensOnWords: Bool { false }
    var zoomPresenterDepthView: UIView? { nil }
    func zoomSourceWillStageDismissal() {}
    func zoomSourceDidAbandonDismissal() {}
    func zoomLandingDidStart(over duration: TimeInterval) {}
    func zoomAdoptLiveMediaView(_ view: UIView) {}
    var zoomLandingMediaIsReady: Bool { true }
    var zoomFlightMediaTime: TimeInterval? { nil }
    var zoomLanding: HeroLanding { .settles }
}

/// **WHERE A DISMISSING FLIGHT IS**, in one value.
///
/// ⚠️ A VALUE RATHER THAN A PARAMETER LIST, and the reason is its own history.
/// This began as a single `progress` and gained a field every time a follower
/// was found to be guessing at something the flight already knew — the card's
/// rect, then its corner, then whether it was being dragged or settling. Each
/// was discovered as a defect on screen. A struct makes the next one an
/// addition rather than a fourth call-site edit, and says plainly that what
/// crosses this seam is the flight's STATE, not a number.
///
/// Everything here is in the CONTAINER's coordinates, which are the
/// destination's own — both are full-bleed in the same container.
public struct ZoomDismissState: Sendable {
    /// 0 at the page, 1 at the source.
    ///
    /// Never sufficient on its own: the grab is a free 2D float, so the card's
    /// position is the finger's rather than a function of how far the gesture
    /// has gone. A destination that only faded on this would leave its
    /// interface full-screen over a card that had already shrunk and moved.
    public let progress: CGFloat

    /// Where the card is.
    public let card: CGRect

    /// The card's corner at this instant — it rounds from the display's radius
    /// to the source's across the gesture. Handed over rather than recomputed:
    /// a destination carrying its own copy of that curve is one edit away from
    /// disagreeing with the thing it is drawn against.
    public let cornerRadius: CGFloat

    /// ⚠️ THE TWO CHANNELS THE CARD ITSELF HAS.
    ///
    /// While the finger is down the card's POSITION is assigned live on every
    /// event and only its SIZE is ever on a spring. A follower that animated
    /// its position too would chase a centre the card had already left, and
    /// would trail it by the whole of the detach dip — measured at 7pt across
    /// and 12pt down a tenth of the way in.
    ///
    /// False means "this is where the card IS": take the position immediately.
    /// True is the release, where the card is genuinely springing somewhere and
    /// its follower should spring with it.
    ///
    /// ⚠️ FALSE AFTER TRUE IS A CATCH (#2362): a grab during a cancel's spring
    /// takes the card where it is, and the follower is told that pose as a
    /// held state. Whatever its own release animation still has in flight
    /// must be dropped then, not left running: a UIView animation is not
    /// cancelled by writing its property, and an additive one keeps adding
    /// what it had left onto the caught pose — the follower parting from the
    /// card for the rest of the spring.
    ///
    /// `progress` is the grab's eased shrink (0 at the page, 1 at the floor
    /// of a held card) while the finger is down, and the outcome (0 or 1) on
    /// the release.
    public let isSettling: Bool

    public init(progress: CGFloat, card: CGRect, cornerRadius: CGFloat, isSettling: Bool) {
        self.progress = progress
        self.card = card
        self.cornerRadius = cornerRadius
        self.isSettling = isSettling
    }

    /// The same state, with the card's rect expressed somewhere else — what a
    /// destination does before handing it to a view of its own.
    public func with(card: CGRect) -> ZoomDismissState {
        ZoomDismissState(
            progress: progress, card: card,
            cornerRadius: cornerRadius, isSettling: isSettling
        )
    }
}

/// How the screen being dismissed should go home.
///
/// Named for what it CARRIES rather than for which driver runs it: the drivers
/// are an implementation detail that has already been rearranged twice, and a
/// destination should not have to know their names to answer.
public enum ZoomDismissalKind: Sendable, Equatable {
    /// A piece of media flies between two places that both have it.
    case hero
    /// Nothing flies — a post whose page is not a picture. It leaves as a
    /// pushed page does, with the slide (`InteractiveSlideDismissal`, #3019).
    case card
}

@MainActor
public protocol ZoomTransitionDestination: FlightDestination, ZoomArrivalLiveMediaProviding {
    /// Whether the destination has content to reveal yet.
    ///
    /// A pushed screen whose data has not arrived has nothing to lay out, so
    /// removing the flight card exposes its background — measured at 1000ms
    /// injected latency as the feed sitting empty for 2.18s after the flight
    /// began, against a flight that lasts 0.42s. The card is a full-bleed
    /// cover of the very post being opened, so holding it there is both
    /// truthful and better-looking than the alternative.
    ///
    /// Defaults to `true`: a destination that is ready the moment it is pushed
    /// (anything not network-backed) opts out by saying nothing.
    var zoomDestinationContentIsReady: Bool { get }

    /// Whether this screen is hosting its OWN dismissal gesture for the
    /// presentation it is currently in.
    ///
    /// Conforming to this protocol used to be taken as the answer, and for a
    /// long time it was the same answer: a snap surface was always arrived at
    /// by a flight, and that flight attached a grab which must never race the
    /// native edge pop. It stopped being the same answer when TEXT posts went
    /// back to a plain push — same class, no flight, no grab, and therefore
    /// nothing to race — yet the edge swipe was still refused because the type
    /// conformed.
    ///
    /// Defaults to true, so every existing caller keeps the behaviour it had;
    /// a screen pushed without a flight says false and gets the ordinary pop.
    var zoomOwnsInteractiveDismissal: Bool { get }



    /// Whether the destination's active page is actually COMPOSITING its
    /// media area — a drawing surface, or a poster/cover in place.
    ///
    /// `zoomDestinationContentIsReady` answers about DATA, and data is not
    /// pixels: a page can have its post and still have nothing in its media
    /// area for a beat (a surface whose first composite lags, a poster still
    /// decoding). The present landing reveals the destination and retires
    /// the card in one commit, so gating that on data alone swapped the card
    /// for a black media area — measured on device as a flash at the exact
    /// end of the present. Defaults to `true`: a destination with no media
    /// area has nothing to wait for.
    var zoomDestinationMediaIsRendering: Bool { get }
    /// The full rect the flying card lands on (present) / lifts from (dismiss),
    /// in `container`'s coordinate space — the active page's bounds.
    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect

    /// How the active page frames its picture, when it does not fill the page:
    /// the picture's shape and what fills the page around it.
    ///
    /// Nil — the default — means "the picture fills the page", which is what
    /// every destination drew before this existed: the card lands on the page
    /// rect and its aspect-fill IS the page. A non-nil answer makes the flight
    /// a page WINDOW (`ZoomPageWindowCard`): still page-shaped at the page end,
    /// its content the page's composition (the backdrop, and the picture
    /// fitted inside it) rather than a full-screen crop that would snap to the
    /// whole picture at the hand-over.
    ///
    /// `sourcePicture` is the still the flying card was built with (the tile's
    /// cover) — the page's fallback for a shape it has not measured yet and a
    /// backdrop it has not rendered yet, which is the cold open's situation.
    ///
    /// ⚠️ A REQUIREMENT, not an extension-only member: every driver holds the
    /// destination as `any ZoomTransitionDestination`, and a defaulted member
    /// with no requirement behind it dispatches STATICALLY through that
    /// existential — the conformer's answer invisible, the default's nil the
    /// only one anyone gets (`ZoomExistentialDispatchTests` guards it).
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming?

    /// What the page this flight opens, or closes, stands on (#3129): the
    /// hero reads it once, before its first frame, and hands it to every
    /// participant (`HeroGround`, which lists them). Per page: a screen that
    /// pages between a photograph and words answers for the one it shows, or
    /// is about to.
    ///
    /// Default: the ground the screen declares (`GroundedScreen`).
    var zoomGround: ScreenGround { get }

    /// Dresses the chrome this screen borrows — the stack's bars, the status
    /// bar — for `ground`, now: called while the flight stages, on a present
    /// and on a close. A screen that has already given that chrome back
    /// leaves it alone.
    ///
    /// Default: nothing, for a screen that borrows none.
    func zoomWearGround(_ ground: ScreenGround)

    /// A fresh, *inert*, full-bleed replica of the active page's chrome
    /// (scrim, caption, engagement rail — page content only, never navigation
    /// bar chrome, which stays real and static above the flight), configured
    /// from the post's data if it has already loaded. The animator embeds it
    /// in its flying card above the media, so chrome and media share one
    /// animated matrix and are geometrically incapable of drifting.
    ///
    /// The destination keeps a weak reference until `zoomTransitionDidEnd` and
    /// re-configures the replica if the post hydrates mid-flight (a cold tap):
    /// the scaffold's geometry is data-independent, so late text fills in
    /// without moving anything. Return `nil` to fly media-only.
    func zoomFlightChrome() -> UIView?

    /// Hide (`true`) or restore (`false`) the destination's *content* — its own
    /// view, not its navigation bar. During a flight the card impersonates the
    /// page while the presented container stays visible, so the real bar keeps
    /// its native screen-space layout from frame 0 and never pops or morphs;
    /// the card flies beneath it.
    func setZoomContentHidden(_ hidden: Bool)

    /// The flight is over (landed, returned, or cancelled): release the flight
    /// chrome reference and any transition-scoped state.
    func zoomTransitionDidEnd()

    /// Called just before `zoomTransitionDidEnd` when the flight that is
    /// ending takes this destination OFF screen: a completed close, or a push
    /// reversed before it ever showed.
    ///
    /// ⚠️ THE ONE THING `zoomTransitionDidEnd` COULD NOT SAY. It was the same
    /// call for a page that stays and a page that leaves, so a page leaving
    /// did what a page staying must: it reclaimed its player (rebinding it to
    /// its own hidden view right after the landing tile had adopted it),
    /// uncapped its bitrate and started a deferred play on a screen about to
    /// be removed. A destination that is told it departs does none of that.
    ///
    /// Default is nothing. A REQUIREMENT, for the existential-dispatch reason
    /// spelled out on `zoomPageFraming`.
    func zoomTransitionWillDepart()

    /// A presentation is about to stage. Called before the destination is laid
    /// out, which is the only moment early enough to matter.
    ///
    /// `flyingLivePlayer` says whether the card carries a live player this
    /// destination would be sharing. When it does, the destination must not
    /// begin rendering media of its own: with several layers on one player,
    /// whichever attaches last is the one that displays, so a destination that
    /// starts playing mid-flight silently blanks the card. Implementations
    /// defer their own playback until `zoomTransitionDidEnd`.
    ///
    /// When it does not — a map marker flies a sprite sheet, and the page's
    /// player does not exist yet — there is nothing to steal from, and the
    /// destination should start as early as it can instead.
    ///
    /// ⚠️ The parameter is the SOURCE's answer (`zoomFlightCarriesLivePlayer`),
    /// handed over by the controller: the destination is pushed by a flight it
    /// cannot see the other end of, and guessing from its own state would be
    /// guessing about somebody else's card.
    ///
    /// Default is nothing — a destination with no media has nothing to defer.
    func zoomTransitionWillBegin(flyingLivePlayer: Bool)

    /// A presenting flight's picture shows its clip at `seconds`
    /// (`ZoomTransitionSource.zoomFlightMediaTime`, #625): the page about to be
    /// shown should start that clip there. Told right after
    /// `zoomTransitionWillBegin`, before the page lays out and starts anything.
    /// Default nothing.
    func zoomTransitionWillStartMedia(at seconds: TimeInterval)

    /// Pay this destination's first layout and raster NOW, before the push.
    ///
    /// A pushed screen's first layout otherwise happens inside the flight's own
    /// stack — `ZoomAnimator` lays the container out and builds the card twelve
    /// lines later — so the most expensive frame of the destination's life is
    /// the frame the viewer is watching a card lift off in. Paid here it lands
    /// in the tap's own frame, where a stall is invisible. Measured on the feed:
    /// build 54-75ms down to 22ms.
    ///
    /// ⚠️ IT DOES NOT START THE PICTURE, and the belief that it does was tested
    /// and refuted. Activation is visibility-gated (`isOnScreen` is set in
    /// `viewWillAppear`, which UIKit runs INSIDE `pushViewController`), so no
    /// page becomes active from this call. What it buys is frame pacing.
    ///
    /// Default is nothing — a destination whose first layout is cheap, or which
    /// is not pushed, has nothing to pre-pay.
    func zoomPrepareForPresentation(in bounds: CGRect)

    /// Where a dismissing flight IS, so a destination that draws beside the
    /// card can be drawn with it. See `ZoomDismissState`.
    ///
    /// Called on every pan event, and once more with the outcome's values when
    /// the grab is released. Default is nothing.
    func setZoomDismissState(_ state: ZoomDismissState)

    /// The flight about to be staged leaves a source that takes pages of words
    /// or not (`ZoomTransitionSource.zoomTakesPageOfWords`, #3229). Said on
    /// EVERY hero present, before the destination is laid out: a reused screen
    /// must not keep its last visit's answer. When it does, a page of words
    /// answers `.hero` to `zoomDismissalKind`: one question, and every driver
    /// that asks it agrees. `opensOnWords`: what the first page will be.
    func zoomSourceTakesWords(_ takes: Bool, opensOnWords: Bool)

    /// The ground of the page this flight carries, when that page is WORDS;
    /// nil for a picture's. Asked only for a source that takes them. The
    /// flight is then a window of this ground, and the live page rides over
    /// it (`setZoomDismissState`, on every leg).
    func zoomWordsGround() -> UIColor?

    /// How much of the riding page of words shows, 0…1, from the window's
    /// drawn size (`ZoomWordsBlend`): said every frame of the flight. Answers
    /// whether a page is riding — false while there is none to show yet.
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool

    /// The same opacity over a whole present, as one animation of the riding
    /// page's layers; nil takes it off, a finger having caught the flight.
    func animateZoomWords(_ fade: CAKeyframeAnimation?)

    /// Whether a grab moves this destination's LIVE page, its whole interface
    /// on it, following the card (`setZoomDismissState`) — rather than flying
    /// a replica (#1915, as Instagram, TikTok and Douyin do). Then the grab
    /// stills nothing on the page: its emotes keep animating and nothing is
    /// drawn twice, since no replica shows. Default false.
    ///
    /// A requirement, not only a default: an existential reads a default-only
    /// member from the extension, never the conformer's answer
    /// (`ZoomExistentialDispatchTests`).
    var zoomGrabCarriesLiveInterface: Bool { get }

    /// Detaches the destination's live player and parks it for whoever plays
    /// the same asset next — the source it is flying home to. Called on the
    /// DISMISS leg once the card has taken over rendering.
    ///
    /// Without this the source starts a fresh item on landing and the video
    /// jumps back to zero exactly as the card settles. Returns whether
    /// anything was parked. Default is "nothing to hand over".
    @discardableResult
    func zoomParkLiveMediaForHandoff() -> Bool

    /// Hands over the destination's already-rendering media view, for the card
    /// to fly directly.
    ///
    /// Preferred over `zoomMirrorLiveMedia`, which builds a SECOND
    /// `AVPlayerLayer` — and a fresh layer has no decoded frame, reporting
    /// `isReadyForDisplay == false` for ~70ms while the destination is already
    /// hidden. That window is the flash at the start of a dismissal. Moving the
    /// live view has no such window. `nil` when nothing is playing.
    func zoomDonateLiveMediaView() -> UIView?

    /// Puts a donated view back and resumes rendering into it — the abandoned
    /// dismissal, where the destination stays on screen and must look untouched.
    func zoomReclaimLiveMediaView(_ view: UIView)

    /// Takes the flight card's live media view at LANDING, so this side is
    /// already rendering before the card is removed.
    ///
    /// Without it the card disappears and the target starts its own player,
    /// whose fresh layer is blank for ~100ms — the flash at the END of the
    /// flight. The view travels source -> card -> destination (and back on a
    /// dismissal) and is never re-created, so there is nothing to wait for.
    func zoomAdoptLiveMediaView(_ view: UIView)

    /// Attaches the destination's live media player — if its active page is
    /// playing one — onto `surface` as an additional render layer, so a
    /// dismissal flight carries the live video rather than a frozen cover.
    /// `surface` is typed loosely (`UIView`) to keep this module
    /// playback-agnostic; the destination downcasts to its own render-surface
    /// type and refuses gracefully. Defaults to "no live media".
    func zoomMirrorLiveMedia(onto surface: UIView) -> Bool

    /// Whether an interactive grab may begin a dismissal right now — false
    /// while the destination's own scrolling still owns the user's intent
    /// (e.g. a page-snap fling that hasn't settled).
    var isReadyForInteractiveDismissal: Bool { get }

    /// ⚠️ WHAT THE POST ON SCREEN RIGHT NOW WANTS TO GO HOME AS.
    ///
    /// A hero flies a piece of MEDIA between two places that both have it. A
    /// card-shaped close carries a whole row instead, which is what a text post
    /// needs — it has no media, and the note on
    /// `PostGridPageView.heroAppearance` records what happened the five times a
    /// card tried to impersonate a page of comments.
    ///
    /// The kind was decided when the post was OPENED, and that was right while
    /// a screen showed one post. This screen is a pager: open a photograph,
    /// swipe to a text post, and the driver installed at the tap is the wrong
    /// one for the post being dismissed. So the question is asked of the
    /// destination, per touch, the way `isReadyForInteractiveDismissal` and
    /// `zoomVerticalDismissalPermitted` already are — the screen showing the
    /// post is the only thing that knows which post that is.
    ///
    /// Defaults to `.hero`, which is what every destination that shows one
    /// thing has always done.
    var zoomDismissalKind: ZoomDismissalKind { get }

    /// Whether a VERTICAL grab may claim a touch at `location` (in `view`'s
    /// coordinates). The vertical axis shares the screen with subsurfaces
    /// that own their own vertical gestures — a scrolling rail, an open
    /// comments panel — so the destination is asked per touch (the horizontal
    /// axis has tenants too now, see below). Default is "anywhere": a
    /// destination with no vertical tenants has nothing to refuse.
    ///
    /// Asked through `permitsDismissalGrab(_:along:in:)`, never directly.
    func zoomVerticalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool

    /// Whether a HORIZONTAL grab may claim a touch at `location`.
    ///
    /// ⚠️ The note above used to end "the horizontal axis has no such tenants
    /// and is never asked", and it stopped being true the day a post's media
    /// became a carousel: a rightward drag on the pages means "previous photo"
    /// to the viewer and "dismiss" to this controller, and only the destination
    /// knows which page it is on.
    ///
    /// Default is "anywhere", so every destination without horizontal tenants
    /// keeps the behaviour it had.
    ///
    /// `location` is the drag's ORIGIN. Asked through
    /// `permitsDismissalGrab(_:along:in:)`, never directly — see there for why
    /// every driver has to ask it the same way.
    func zoomHorizontalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool

    /// Whether an UPWARD grab may claim a touch at `location` (#628): a swipe
    /// up past the very last post of a source that has nothing after it.
    ///
    /// ⚠️ DEFAULT IS "NO", the opposite of the other two. Upward is the
    /// pager's direction everywhere else — the next post — so only a
    /// destination that knows it is at the true end may open it, and when it
    /// does its own pager must decline the same touch (the mirror rule the
    /// downward split already keeps).
    func zoomUpwardDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool

    /// Freeze/unfreeze the feed's own scrolling while a grab-to-dismiss drives,
    /// so its rubber-band doesn't fight the shrinking card.
    func setContentScrollEnabled(_ enabled: Bool)
}

public extension ZoomTransitionDestination {
    var zoomDismissalKind: ZoomDismissalKind { .hero }
    var zoomDestinationContentIsReady: Bool { true }
    var zoomOwnsInteractiveDismissal: Bool { true }
    var zoomGrabCarriesLiveInterface: Bool { false }
    var zoomDestinationMediaIsRendering: Bool { true }
    func zoomPageFraming(sourcePicture: UIImage?) -> ZoomPageFraming? { nil }
    var zoomGround: ScreenGround { (self as? any GroundedScreen)?.ground ?? .content }
    func zoomWearGround(_ ground: ScreenGround) {}
    func zoomVerticalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool { true }
    func zoomHorizontalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool { true }
    func zoomUpwardDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool { false }
    func zoomMirrorLiveMedia(onto surface: UIView) -> Bool { false }
    func zoomDonateLiveMediaView() -> UIView? { nil }
    func zoomReclaimLiveMediaView(_ view: UIView) {}
    func zoomAdoptLiveMediaView(_ view: UIView) {}
    func zoomTransitionWillBegin(flyingLivePlayer: Bool) {}
    func zoomTransitionWillStartMedia(at seconds: TimeInterval) {}
    func zoomTransitionWillDepart() {}
    func zoomPrepareForPresentation(in bounds: CGRect) {}
    func setZoomDismissState(_ state: ZoomDismissState) {}
    func zoomSourceTakesWords(_ takes: Bool, opensOnWords: Bool) {}
    func zoomWordsGround() -> UIColor? { nil }
    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool { false }
    func animateZoomWords(_ fade: CAKeyframeAnimation?) {}
    @discardableResult
    func zoomParkLiveMediaForHandoff() -> Bool { false }
}

extension ZoomTransitionDestination {
    /// ⚠️ WHETHER A SUBSURFACE UNDER THE FINGER OWNS THIS DRAG — the tenants'
    /// half of EVERY dismissal driver's begin gate, in one place.
    ///
    /// Two drivers can grab a screen: the hero (`ZoomDismissInteractionController`)
    /// and the card-shaped close (`InteractiveSlideDismissal`). The hero always
    /// asked the destination about its horizontal tenants; the slide asked only
    /// when its owner opted in, and only the place page did. So a post opened
    /// from a TEXT row — a window, the slide's — paged onto a carousel, and a
    /// rightward drag on its second photograph grabbed the window instead of
    /// going back a photograph. The same carousel reached through a MEDIA row
    /// (the hero's) paged correctly. Reported from a device, the two iterations
    /// side by side. The same shape as #288: one rule written twice, and the
    /// copies drifted.
    ///
    /// So the rule has one implementation and both drivers call it. It answers
    /// for tenants only — who else the drag could belong to — never for which
    /// DRIVER takes it; that is the kind arbitration each gate does first.
    ///
    /// * **vertical**: asked at the finger's current location, as both gates
    ///   always did (a rail or an open comments panel is a region, and the
    ///   finger has not left it after the slop);
    /// * **horizontal**: asked at the drag's ORIGIN. `gestureRecognizerShouldBegin`
    ///   fires once the pan has travelled its slop — measured at x=52 for a
    ///   drag that started at x=12 — and the leading edge is a rule about where
    ///   the drag BEGAN.
    ///
    /// ⚠️ Deliberately NOT a protocol requirement (the trap
    /// `ZoomExistentialDispatchTests` guards is the opposite case): static
    /// dispatch is the point. A conformer answers the two questions above; no
    /// conformer gets to change how a driver asks them.
    func permitsDismissalGrab(
        _ pan: UIPanGestureRecognizer, along axis: ZoomDismissAxis, in view: UIView
    ) -> Bool {
        switch axis {
        case .vertical:
            return zoomVerticalDismissalPermitted(at: pan.location(in: view), in: view)
        case .horizontal:
            return zoomHorizontalDismissalPermitted(at: pan.dragOrigin(in: view), in: view)
        case .upward:
            return zoomUpwardDismissalPermitted(at: pan.location(in: view), in: view)
        }
    }
}

extension UIPanGestureRecognizer {
    /// Where this drag began, in `view`'s coordinates: the finger minus the
    /// travel. What a begin gate means by "where the drag is" — see
    /// `ZoomTransitionDestination.permitsDismissalGrab`.
    func dragOrigin(in view: UIView) -> CGPoint {
        let location = location(in: view)
        let translation = translation(in: view)
        return CGPoint(x: location.x - translation.x, y: location.y - translation.y)
    }
}
