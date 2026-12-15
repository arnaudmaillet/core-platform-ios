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
        // The largest of the three is the best post with a sound (#2809).
        mapbox.postHasSound = { [weak self] postID in self?.heardSound(postID) != nil }
        mapbox.onTopThreeChange = { [weak self, weak mapbox] in
            // Snapped navigation (#2803): free stops the sound at once; a
            // focus waits its dwell, so a run of fast steps starts no sound
            // but the last one's.
            if let navigator = mapbox?.snappedNav, !navigator.mode.isFree {
                navigator.afterDwell { self?.refreshHeardFace() }
            } else if mapbox?.snappedIsFreeLocked == true, mapbox?.facesCameraIsMoving == true {
                // The loupe's three follow the finger; the heard face keeps
                // playing till the map rests (#2809).
            } else {
                self?.refreshHeardFace()
            }
            // Its posts warm first, and the face is chosen again after.
            self?.prewarmVisiblePosts()
            // The halo may stand on another face: the pill follows (#2925).
            self?.placeHeardPillSoon()
        }
        heardFace.onFaceChange = { [weak self, weak mapbox] faceID, _ in
            mapbox?.faces.setHeard(faceID)
            mapbox?.accessibility.setNeedsRebuild()
            self?.heardFaceChanged()
            self?.usageHeardChanged()
            // The speaker shows on the face heard (#2929).
            self?.soundToggle?.setFaceHeard(faceID != nil)
        }
        if let soundToggle { view.addSubview(soundToggle.view) }
        heardFace.onFrame = { [weak mapbox] faceID, frame in mapbox?.faces.heardFrame(frame, for: faceID) }
        heardFace.followVoiceFloor { [weak self] in self?.refreshHeardFace() }
        // A sheet or Notification Centre gone, the face held under it plays
        // on now — a sheet's dismissal calls no appearance method (#2839).
        heardFace.followCovers(window: { [weak self] in self?.viewIfLoaded?.window }) { [weak self] in
            self?.refreshHeardFace()
        }
        // Snapped navigation's reach (#2803) asks the feature for the posts
        // farther that way, then for its landing's. Open countries' only: a
        // locked country's face is a teaser no step lands on (the owner
        // 2026-12-09: the halo went back to the post playing).
        mapbox.onSnappedFlight = { [weak self] region in self?.queryFlightLanding(region) }
        mapbox.snappedProbe = { [weak self] viewport in
            guard let self else { return [] }
            return await viewModel.probe(viewport).filter { self.isInUnlockedCountry($0) }.map { pin in
                MapSnappedReach.Post(
                    id: pin.postID.rawValue,
                    point: MapSnappedReach.Point(latitude: pin.latitude, longitude: pin.longitude)
                )
            }
        }
    }

    /// The speaker on the heard face (#2929): its choice's changes reach the
    /// face heard. The composition root set the feed's sound session from
    /// the same change first (it observed the choice before any screen).
    func makeSoundToggle() -> MapSoundToggle? {
        guard let soundChoice else { return nil }
        return MapSoundToggle(
            choice: soundChoice,
            faceFrame: { [weak self] in (self?.canvas as? MapboxCanvas)?.heardFaceFrame },
            onChange: { [weak self] _ in self?.heardFace.soundChoiceChanged() }
        )
    }

    /// Whether the heard face may play now: the screen on top and uncovered,
    /// the map seen, the app active, no voice holding the floor — and not a
    /// moment's free move (two fingers, a long press): the lasting free mode
    /// plays on (#2809, the owner 2026-12-09: the sound went with it).
    var heardFaceMayPlay: Bool {
        guard let mapbox = canvas as? MapboxCanvas, isViewLoaded, view.window != nil, !isHeardSuspended,
              presentedViewController == nil, offerSheet == nil, !heardFace.voiceHoldsFloor,
              !mapbox.snappedIsFree || mapbox.snappedIsFreeLocked else { return false }
        if let navigationController, navigationController.topViewController !== self { return false }
        return mapbox.heardFaceMayPlay
    }

    /// Whether the map, on top and in front, is only covered for a while
    /// (#2839): a sheet over it, the offer, a voice holding the floor, the
    /// app inactive (Notification or Control Centre, a call's banner). The
    /// heard face holds on its frame then, rather than stopping.
    var heardFaceIsCovered: Bool {
        guard isViewLoaded, view.window != nil, !isHeardSuspended else { return false }
        if let navigationController, navigationController.topViewController !== self { return false }
        return presentedViewController != nil || offerSheet != nil || heardFace.voiceHoldsFloor
            || UIApplication.shared.applicationState == .inactive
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
