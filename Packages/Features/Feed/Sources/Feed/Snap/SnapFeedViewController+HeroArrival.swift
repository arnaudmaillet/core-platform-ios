import MediaPlayback
import Transitions
import UIKit

// The page's end of a hero's live arrival (#2926): a present whose card
// flies no player — a map face's still — lands on this page's moving picture
// instead of a still that only starts moving after the landing.
extension SnapFeedViewController {
    /// The opening page's clip, live, for the presenting card
    /// (`ZoomArrivalLiveMediaProviding`): joined to the player the page joins
    /// at take-off — the touch-down warm's (#646), or one started now — held
    /// for the flight (`HeroLiveArrival`). The landing's adoption keeps that
    /// player, so nothing reloads.
    ///
    /// Nil, and the card keeps its still, when:
    /// - the card flies a player already (a grid tile's clip, or the map's
    ///   heard face, whose page flies in live since #2769);
    /// - the page will not play: Autoplay off, Low Power Mode;
    /// - Reduce Motion is on;
    /// - the opening post is not a clip, or not in memory yet.
    public func zoomArrivalLiveMediaSurface() -> UIView? {
        flight.endHeroArrival()
        guard flight.isAwaitingZoomPresentation, !flight.flightCarriesActivePlayer,
              !HeroMotionPolicy.reducesMotion(), MediaPlaybackPolicy.autoplays,
              let pool = videoPlayback, let post = activePostID ?? orderedIDs.first,
              let entry = viewModel.peekPost(post), let clip = FlightPlaybackWarm.warmableClip(of: entry),
              !FeedClipHandoff.isOpened(clip.url) else { return nil }
        // Where the card's picture is in the clip (#625), for a player this
        // starts: the page would have started there.
        if let start = flight.flightMediaStart, start.postID == nil || start.postID == post {
            pool.prepareStart(of: clip.url, scope: clip.scope, at: start.seconds)
        }
        let arrival = HeroLiveArrival.make(
            pool: pool, url: clip.url, scope: clip.scope, owner: nil,
            isHeard: { [weak pool] view in pool?.isHeard(playerOf: view) ?? false },
            // The map's heard post being left: silent under the map's mute.
            departureIsHeard: { [weak pool] in pool?.feedSound.isMutedByChoice == false }
        )
        flight.heroArrival = arrival
        return arrival?.view
    }

    public func zoomArrivalDidCross(_ share: CGFloat) {
        flight.heroArrival?.cross(share)
    }
}
