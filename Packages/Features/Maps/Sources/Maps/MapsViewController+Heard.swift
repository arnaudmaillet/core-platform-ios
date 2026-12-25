import CoreModels
import FeedInterface
import MediaPlayback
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
        // The largest of the three is the best post with a sound.
        mapbox.postHasSound = { [weak self] postID in self?.heardSound(postID) != nil }
        mapbox.onTopThreeChange = { [weak self, weak mapbox] in
            // The map freed stops the sound at once; a post heard waits its
            // dwell, so a run of quick changes starts no sound but the last
            // one's.
            if let navigator = mapbox?.focusNav, !navigator.mode.isFree {
                navigator.afterDwell { self?.refreshHeardFace() }
            } else {
                self?.refreshHeardFace()
            }
            // Its posts warm first, and the face is chosen again after.
            self?.prewarmVisiblePosts()
        }
        heardFace.onFaceChange = { [weak self, weak mapbox] faceID, _ in
            mapbox?.faces.setHeard(faceID)
            mapbox?.accessibility.setNeedsRebuild()
            self?.heardFaceChanged()
            self?.usageHeardChanged()
            // The speaker shows on the face heard (#2929).
            self?.soundToggle?.setFaceHeard(faceID != nil)
        }
        if let soundToggle {
            view.addSubview(soundToggle.view)
            // The glyph the faces draw in the heard face's badge (#3070).
            mapbox.faces.setSpeakerMuted(soundToggle.isMuted, animated: false)
            mapbox.faces.onFrame = { [weak soundToggle] in soundToggle?.follow() }
        }
        heardFace.onFrame = { [weak mapbox] faceID, frame in mapbox?.faces.heardFrame(frame, for: faceID) }
        heardFace.followVoiceFloor { [weak self] in self?.refreshHeardFace() }
        // A sheet or Notification Centre gone, the face held under it plays
        // on now — a sheet's dismissal calls no appearance method (#2839).
        heardFace.followCovers(activity: activity, window: { [weak self] in self?.viewIfLoaded?.window }) { [weak self] in
            self?.refreshHeardFace()
        }
    }

    /// The speaker on the heard face (#2929): its choice's changes reach the
    /// face heard. The composition root set the feed's sound session from
    /// the same change first (it observed the choice before any screen).
    func makeSoundToggle() -> MapSoundToggle? {
        guard let soundChoice else { return nil }
        return MapSoundToggle(
            choice: soundChoice,
            seat: { [weak self] in (self?.canvas as? MapboxCanvas)?.heardSeat },
            onChange: { [weak self] muted in
                self?.heardFace.soundChoiceChanged()
                (self?.canvas as? MapboxCanvas)?.faces.setSpeakerMuted(muted)
            }
        )
    }

    /// Where the app stands, for all that plays (#3175).
    var activity: AppActivity { videoPool?.activity ?? .shared }

    /// Whether the heard face may play now: the screen on top and uncovered,
    /// the map seen, the app active, no voice holding the floor — and the
    /// map not free (a move of the viewer's under way).
    var heardFaceMayPlay: Bool {
        guard let mapbox = canvas as? MapboxCanvas, isViewLoaded, view.window != nil, !isHeardSuspended,
              presentedViewController == nil, offerSheet == nil, !heardFace.voiceHoldsFloor,
              !mapbox.focusIsFree else { return false }
        if let navigationController, navigationController.topViewController !== self { return false }
        return activity.isActive && mapbox.facesSheetsMayPlay
    }

    /// Whether the map, on top and in front, is only covered for a while
    /// (#2839): a sheet over it, the offer, a voice holding the floor, the
    /// app inactive (Notification or Control Centre, a call's banner). The
    /// heard face holds on its frame then, rather than stopping.
    var heardFaceIsCovered: Bool {
        guard isViewLoaded, view.window != nil, !isHeardSuspended else { return false }
        if let navigationController, navigationController.topViewController !== self { return false }
        return presentedViewController != nil || offerSheet != nil || heardFace.voiceHoldsFloor
            || activity.state == .inactive
    }

    /// The heard face, chosen again: the three, and whether the map plays.
    func refreshHeardFace() {
        guard let mapbox = canvas as? MapboxCanvas else { return }
        let tops = mapbox.topThreeTops, mayPlay = heardFaceMayPlay
        heardFace.update(tops: tops, mayPlay: mayPlay, covered: !mayPlay && heardFaceIsCovered)
        // The heard post's time counts only while the map plays it (#2935).
        usageMapCovered(!mayPlay)
        #if DEBUG
        if MapboxCanvas.logsTopThree {
            let picks = tops.map { "\($0.postID.rawValue):\(heardSound($0.postID).map { "\($0)" } ?? "-")" }
            print("MAPFACES heard pick tops=\(picks.joined(separator: ",")) mayPlay=\(mayPlay) "
                + "heard=\(heardFace.faceID ?? "-")")
        }
        #endif
        // The backstop: a cover no signal told of (#2839).
        heardFace.watchWhilePlaying { [weak self] in
            guard let self, heardFaceMayPlay != heardFace.isPlaying else { return }
            refreshHeardFace()
        }
    }
}
