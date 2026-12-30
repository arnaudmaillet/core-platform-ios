import CoreModels
import CoreNavigation
import EmoteKit
import LaunchArguments
import PostGrid
import Transitions
import UIKit

/// The hero source of every surface that shows posts as grid bricks, timeline
/// rows or chat bubbles. It holds the origin's closures and nothing else
/// (`SnapFeedHeroOrigin`), because the surface on the other side is often in a
/// package that cannot see any of this. The map's faces are the one other
/// source (`MapPinZoomSource`).
///
/// What it deliberately does NOT do: re-point to the post the feed settled on.
/// The surface may not even contain that post, so the card flies home to the
/// tile it left from. It is also the answer a SORTED list needs: a place's
/// Activity tab is ranked, and a close that re-pointed into it would move the
/// post the viewer left under the card that is landing on it.
///
/// The card still has to LOOK like where the viewer is leaving from, though,
/// and that is a separate question from where it lands. `settle` supplies it:
/// the feed's own settled page and the picture that page is drawing, asked at
/// staging, dissolved into the departure tile's cover on the way home.
@MainActor
final public class ExternalHeroZoomSource: ZoomTransitionSource {
    private let origin: SnapFeedHeroOrigin
    /// Falls back to a centred collapse at this size when the origin reports
    /// itself off screen — the pin's rule.
    private let fallbackSide: CGFloat = 96
    /// Where the viewer stopped, and what that page is showing. Nil for a
    /// caller with no pager behind the flight, which keeps the card single-
    /// pictured exactly as it has always been.
    private let settle: (() -> (id: PostID?, cover: UIImage?, page: Int?))?
    /// The picture the card must wear at the page end, resolved at staging.
    /// Nil on every present, and on any dismissal that leaves from the post it
    /// opened — which is the row that must not blend at all, since blending
    /// there would dissolve one picture into itself.
    private var departurePicture: UIImage?

    public init(
        origin: SnapFeedHeroOrigin,
        settle: (() -> (id: PostID?, cover: UIImage?, page: Int?))? = nil
    ) {
        self.origin = origin
        self.settle = settle
    }

    /// Asks where the viewer stopped, and keeps the answer only when it is
    /// somewhere else.
    ///
    /// ⚠️ Compared against `origin.post.id` rather than against nothing: the
    /// picture and the id have to agree, and a page showing the SAME post is
    /// showing the card's own cover. Handing that back as a second operand
    /// would cross-fade a photograph with itself — invisible when it works and
    /// indistinguishable from a soft landing when it does not.
    private var isStagingDismissal = false

    /// Whether this close leaves from ANOTHER post than the item it lands on
    /// (#923) — resolved at staging, like `departurePicture`.
    private var landsOnAnotherPost = false
    /// The picture a close back onto the same row wears in place of the one
    /// captured at the tap: the carousel page the viewer left the post on.
    private var landingCover: UIImage?
    /// The item's own clip as the card's arriving operand carries it
    /// (`SnapFeedHeroOrigin.returnLiveMedia`) — what the landing hands the item
    /// on such a close, never the card's departure surface.
    private weak var landingSurface: UIView?
    /// Whether the landing has handed `landingSurface` over.
    private var didAdoptLanding = false
    /// Keeps asking for the item's clip while the card is in the air.
    private var landingRetry: LandingLiveMediaRetry?

    public func zoomSourceWillStageDismissal() {
        isStagingDismissal = true
        landsOnAnotherPost = false
        landingCover = nil
        landingSurface = nil
        didAdoptLanding = false
        // FIRST, before anything here or in the flight reads a rect: the
        // origin may have to pin a scroll view or bring itself back into view
        // (`SnapFeedHeroOrigin.willStageDismissal`). The flight asks `frame`
        // straight after this returns.
        origin.willStageDismissal()
        defer { debugLogBlend() }
        guard let settled = settle?(),
              SettledDeparture.blends(departure: settled.id, arrival: origin.post.id, mediaPage: settled.page)
        else {
            departurePicture = nil
            return
        }
        // ⚠️ THE SAME COLLECTION ON A LATER PAGE (#1326), AND A SOURCE THAT
        // FOLLOWS THE PAGE (a row: `followMediaPage`): it lands on that very
        // page, so there is nothing to dissolve — the card simply wears the
        // page on screen (`landingCover`). The owner: "le media est le même,
        // pas besoin de fade". Only a source that keeps showing the head (a
        // tile) blends from the page into its own picture — and one
        // that follows but cannot show THAT page (a gallery's veiled 9th
        // standing for page 10 on, #2820): the picture differs, so it fades.
        if settled.id == origin.post.id, origin.followMediaPage != nil,
           origin.showsMediaPage?(settled.page ?? 0) ?? true {
            landingCover = settled.cover
            departurePicture = nil
            return
        }
        departurePicture = settled.cover
        // The same collection on a later page (#1326) is not another post.
        landsOnAnotherPost = settled.id != origin.post.id
    }

    /// What a close dissolves from, and whether it lands elsewhere — for tests.
    var debugDeparture: (picture: UIImage?, landsOnAnotherPost: Bool, landingCover: UIImage?) {
        (departurePicture, landsOnAnotherPost, landingCover)
    }

    /// `-zoom-blend-log`: the same channel the map's flight reports on, because
    /// the two answer the same question and a run comparing them should not
    /// have to read two formats. Says the ids as well as the outcome: an inert
    /// blend is only correct if the two of them actually match.
    private func debugLogBlend() {
        #if DEBUG
        guard LaunchArgument.zoomBlendLog.isPassed() else { return }
        print("[zoom-blend] departure=\(settle?().id?.rawValue ?? "nil")"
            + " arrival=\(origin.post.id.rawValue)"
            + " cover=\(departurePicture == nil ? "none" : "picture")")
        #endif
    }

    public func zoomHeroFrame(in container: UICoordinateSpace) -> CGRect {
        // ⚠️ ON SCREEN FIRST. The origin answers a rect for any REALIZED cell,
        // and a collection realizes cells beyond its viewport (prefetching), so a tile scrolled
        // just off screen still had a frame — and the card landed there, out
        // of sight, instead of on the fallback.
        if zoomSourceIsOnScreen, let frame = origin.frame(container) { return frame }
        // Off screen: collapse to the middle of the container rather than to a
        // rect the viewer cannot see.
        return ZoomTransitionGeometry.centeredFallback(in: container.bounds, side: fallbackSide)
    }

    public var zoomSourceIsOnScreen: Bool { origin.isOnScreen() }

    public func makeZoomFlightCard() -> any ZoomFlightCard {
        var drawn = origin.post
        if let count = origin.drawnCount?() { drawn.reactionCount = count }
        let card = PostGridFlightCard(
            post: drawn,
            // A close lands on what the origin draws NOW (#1332): a row kept
            // the carousel page the post left it on, whichever post the
            // viewer closes from.
            cover: isStagingDismissal
                ? (landingCover ?? origin.currentCover?() ?? origin.cover)
                : origin.cover,
            style: origin.style == .tile ? .tile : .listMedia,
            cornerRadius: origin.cornerRadius,
            cornerCurve: origin.cornerCurve,
            viewerStake: origin.viewerStake()
        )
        card.setDeparturePicture(isStagingDismissal ? departurePicture : nil)
        // ⚠️ A CLOSE FROM ANOTHER POST LANDS ON THE ITEM'S OWN PICTURE (#923).
        // A video page has no still, so the picture is nil there, and the card
        // used to fly the page's clip into the item and hand it over: the item
        // ended up playing the post the viewer closed. The departure is now an
        // operand whatever it is, and the item's own clip, parked at the tap,
        // rises over it.
        if isStagingDismissal, landsOnAnotherPost {
            card.setDepartureShowsAnotherPost(true)
            if let ask = origin.returnLiveMedia {
                landingRetry?.cancel()
                landingRetry = LandingLiveMediaRetry.arm(card: card) { [weak self] in
                    let surface = ask()
                    if let surface { self?.landingSurface = surface }
                    return surface
                }
            }
        }
        // The source's words fade in on a CLOSE only — an opening flies the
        // picture alone (`PostGridFlightCard.leaveFurnitureBehind`).
        if !isStagingDismissal {
            card.leaveFurnitureBehind()
        } else if let overlay = origin.restingOverlay?() {
            card.installRestingOverlay(overlay)
        }
        // ⚠️ PRESENT ONLY. A dismissal must fly the PAGE's playhead, not the
        // row's — the two are seconds apart once the page has been playing, and
        // the dismissal's own donation resolves by identity from the page.
        if !isStagingDismissal, let donated = origin.donateLiveMedia?() {
            card.adoptZoomLiveMediaView(donated)
        }
        return card
    }

    /// Asked again while the card is already in the air.
    ///
    /// The build-time ask can only report what the row held AT THE TAP, and a
    /// row is routinely granted its player by that very tap: the focus pass
    /// starts it, the URL resolves a turn later, the first frame decodes after
    /// that. One nil says "not yet", never "never".
    public func zoomLiveMediaSurfaceIfReady() -> UIView? {
        guard !isStagingDismissal else { return nil }
        return origin.donateLiveMedia?()
    }

    /// False for a source that SAYS it flies none (`fliesNoPlayer`): a shared
    /// gallery's video tile plays a baked sheet, never a clip (#2820).
    ///
    /// The destination stands its own playback down for a presenting flight
    /// on the premise that the card is flying ITS player (see the requirement).
    /// Answering false lets the page decode from take-off, and the flight's
    /// mirroring retry (`ZoomLiveMediaRetry.arm(mirroring:)`) brings its
    /// first frame into the card mid-air — the marker's route, the other
    /// source that flies no player of its own. Every other source keeps the
    /// default: its card is, or is about to be, flying the page's player, and
    /// a page starting its own would blank it.
    public var zoomFlightCarriesLivePlayer: Bool { !origin.fliesNoPlayer }

    /// A close's landing: the item takes the surface the card was flying, so
    /// it is drawing before the card is taken away — see
    /// `SnapFeedHeroOrigin.adoptLandingLiveMedia`. A no-op for an origin that
    /// cannot, which is today's landing.
    public func zoomAdoptLiveMediaView(_ view: UIView) {
        // On a close from another post `view` is the PAGE's clip (#923), and
        // the item takes its own from the reveal instead — see
        // `setZoomSourceHidden`.
        guard !landsOnAnotherPost else { return }
        origin.adoptLandingLiveMedia?(view)
    }

    /// Hands the item its own clip, once, at the reveal: the item is out of
    /// concealment by then, so the surface it takes is in a drawing hierarchy
    /// and the landing's hold can see it draw (#951). Every completed landing
    /// reveals, with a departure surface or without one.
    private func adoptLandingSurface() {
        guard landsOnAnotherPost, !didAdoptLanding, let landingSurface else { return }
        didAdoptLanding = true
        (origin.adoptReturnLiveMedia ?? origin.adoptLandingLiveMedia)?(landingSurface)
    }

    public func zoomSourceDidAbandonDismissal() {
        landingRetry?.cancel()
        landingRetry = nil
        // The post stays open: the item's clip waits, paused, for the next
        // close (#923).
        if landsOnAnotherPost, landingSurface != nil { origin.pauseReturnLiveMedia?() }
        landsOnAnotherPost = false
        landingSurface = nil
        didAdoptLanding = false
    }

    /// The card is held over the landing until the item is drawing.
    public var zoomLandingMediaIsReady: Bool {
        if landsOnAnotherPost, let returnReady = origin.returnLandingIsReady { return returnReady() }
        return origin.landingMediaIsReady?() ?? true
    }

    public func setZoomSourceHidden(_ hidden: Bool) {
        origin.setConcealed(hidden)
        // A caption's emotes play in the frame the card leaves, not a monitor
        // tick later (`EmoteLabel.recheckVisibility`, #922).
        if !hidden { EmoteLabel.recheckVisibility() }
        // A completed close from another post: the item takes its own clip if
        // no earlier hook did (#923).
        if !hidden, isStagingDismissal { adoptLandingSurface() }
    }

    public var zoomPresenterDepthView: UIView? {
        origin.depthView()
    }
}
