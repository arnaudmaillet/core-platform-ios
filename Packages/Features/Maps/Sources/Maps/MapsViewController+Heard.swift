import CoreModels
import FeedInterface
import UIKit

// The top three's heard face on the map screen (#2769): the screen knows
// whether the map is seen — on screen, uncovered, the app active, no voice
// holding the floor — and asks the feed for the post's playback; the canvas
// draws it (`MapFacesScene+Heard`).

extension MapsViewController {
    /// The heard face's wiring, once: the three's changes, the frames and the
    /// sound to the faces, the voice's floor.
    func wireHeardFace() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        mapbox.onTopThreeChange = { [weak self] in
            self?.refreshHeardFace()
            // Its posts warm first, and the face is chosen again after.
            self?.prewarmVisiblePosts()
        }
        heardFace.onFaceChange = { [weak mapbox] faceID, _ in
            mapbox?.faces.setHeard(faceID)
            mapbox?.accessibility.setNeedsRebuild()
        }
        heardFace.onFrame = { [weak mapbox] faceID, frame in mapbox?.faces.heardFrame(frame, for: faceID) }
        heardFace.followVoiceFloor { [weak self] in self?.refreshHeardFace() }
    }

    /// Whether the heard face may play now: the screen on top and uncovered,
    /// the map seen, the app active, no voice holding the floor.
    var heardFaceMayPlay: Bool {
        guard let mapbox = canvas as? MapboxCanvas, isViewLoaded, view.window != nil, !isHeardSuspended,
              presentedViewController == nil, offerSheet == nil, !heardFace.voiceHoldsFloor else { return false }
        if let navigationController, navigationController.topViewController !== self { return false }
        return mapbox.heardFaceMayPlay
    }

    /// The heard face, chosen again: the three, and whether the map plays.
    func refreshHeardFace() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        let tops = mapbox.topThreeTops, mayPlay = heardFaceMayPlay
        heardFace.update(tops: tops, mayPlay: mayPlay)
        #if DEBUG
        if MapboxCanvas.logsTopThree {
            let picks = tops.map { "\($0.postID.rawValue):\(heardSound($0.postID).map { "\($0)" } ?? "-")" }
            print("MAPFACES heard pick tops=\(picks.joined(separator: ",")) mayPlay=\(mayPlay) "
                + "heard=\(heardFace.faceID ?? "-")")
        }
        #endif
        heardFace.watchWhilePlaying { [weak self] in
            guard let self, !self.heardFaceMayPlay else { return }
            self.refreshHeardFace()
        }
    }
}
