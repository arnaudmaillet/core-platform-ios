import CoreModels
import UIKit

// A new window every visit (#2938) on the canvas: the posts the opening
// keeps out of the three and the heard post. The screen decides
// (`MapsViewController+Visit`); the canvas applies.

extension MapboxCanvas {
    /// A visit opens: the posts `heard` in the last two visits stay out of
    /// the three while others are in view, the heard post first, for the
    /// whole visit; the focus a step left goes; the three are picked again
    /// at rest — the opening's one change.
    func openVisit(heard: [PostID: Date]) {
        visitHeard = heard
        snappedNav.forgetFocus()
        // The opening's crown owes no step's rest (#2982): none left over.
        faces.satellitesFollowStep = false
        guard MapFingerWatch.mayPick(movers: movers, fingers: fingerWatch.fingers) else { return }
        scheduleTopThreePick()
    }

    /// The pick's candidates heard in the last two visits, by face, with
    /// when.
    func visitHeardFaces(_ candidates: [PlacementTopThree.Candidate]) -> [String: Date] {
        guard !visitHeard.isEmpty else { return [:] }
        var heard: [String: Date] = [:]
        for candidate in candidates {
            guard let post = (store.entry(candidate.id)?.marker as? MapAnnotation)?.pin.postID,
                  let date = visitHeard[post] else { continue }
            heard[candidate.id] = date
        }
        return heard
    }
}
