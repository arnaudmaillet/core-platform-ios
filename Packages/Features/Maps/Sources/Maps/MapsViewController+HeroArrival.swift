import CoreModels
import DesignSystem
import FeedInterface
import LaunchArguments
import Transitions
import UIKit

// A reader opened from the heard face closes home to it LIVE (#2926,
// `-map-mvp`): the face's player is kept while the viewer reads on, and the
// close's card fades from the page's moving picture into the face's — the
// player the face then plays on, no reload. The hero's one capability for it
// is `ZoomArrivalLiveMediaProviding`; this is the map's end.

extension MapsViewController {
    /// The opened face's live arrival, for its source (`MapPinZoomSource`).
    ///
    /// Declined — the card keeps the face's still — for the row's stories
    /// (they land on row faces), for a close from the opened post itself (its
    /// page carries the same player home, #2805), under Reduce Motion and in
    /// Low Power Mode.
    func faceArrival(opened: PostID?, leaving feed: UIViewController) -> MapFaceArrival {
        MapFaceArrival(
            begin: { [weak self, weak feed] in
                guard let self, MapFlags.mvp, mvp.reader?.stories == nil,
                      let departure = (feed as? any SnapFeedSettleReporting)?.settledPostID, departure != opened,
                      !HeroMotionPolicy.reducesMotion(), !LowPowerMode.savesBattery
                else { return nil }
                return heardFace.beginArrival()
            },
            cross: { [weak self] share in self?.heardFace.crossArrival(share) },
            abandon: { [weak self] in self?.heardFace.abandonArrival() }
        )
    }
}

#if DEBUG
extension MapsViewController {
    /// `-maps-hero-live-demo [delay]` (#2926, with `-map-mvp`, best with
    /// `-snap-fling 1 -maps-demo-grab 7`): `delay` s after the map loads (10
    /// by default), opens a video face that is NOT the heard one — the
    /// present's live arrival — and 16 s later the heard face, whose reader
    /// the fling pages on and the scripted grabs close (a cancelled grab,
    /// then a committed one) — the close's live arrival. For the simulator's
    /// captures, where no touch can be injected.
    func installHeroLiveDemo() {
        guard MapFlags.mvp, LaunchArgument.mapsHeroLiveDemo.isPassed() else { return }
        let delay = LaunchArgument.mapsHeroLiveDemo.doubleValue() ?? 10
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            self?.debugOpenFace(heard: false)
            DispatchQueue.main.asyncAfter(deadline: .now() + 16) { [weak self] in self?.debugOpenFace(heard: true) }
        }
    }

    /// A tap's press, touch-down to touch-up.
    private static let demoPressLength: TimeInterval = 0.3

    private func debugOpenFace(heard: Bool) {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        let heardMarker = mapbox.heardMarker
        let marker: (any MapMarker)? = heard ? heardMarker : canvas.markers.first { marker in
            // A clip, by its sound: a pin's kind reads `.photo` until the
            // backend stamps it.
            guard let pin = (marker as? MapAnnotation)?.pin, heardSound(pin.postID) == .clip,
                  pin.postID != (heardMarker as? MapAnnotation)?.pin.postID else { return false }
            return mapbox.markerFrame(for: marker) != nil
        }
        guard let marker else { return print("[zoom-live] hero live demo: no \(heard ? "heard" : "other video") face") }
        print("[zoom-live] hero live demo: opening the \(heard ? "heard" : "other video") face "
              + ((marker as? MapAnnotation)?.pin.postID.rawValue ?? "?"))
        // As a finger does: the touch-down warms the page's player (#646),
        // the tap opens a moment later.
        if let annotation = marker as? MapAnnotation { beginPlaybackWarm(for: annotation) }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.demoPressLength) { [weak self] in
            guard let self else { return }
            if let annotation = marker as? MapAnnotation { touchEnded(on: annotation, cancelled: false) }
            openAnnotation(marker, thumbnail: canvas.markerCard(for: marker)?.imageView.image)
        }
    }
}
#endif
