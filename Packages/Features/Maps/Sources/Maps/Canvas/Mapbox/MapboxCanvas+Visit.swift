import CoreModels
import UIKit

// A new window every visit (#2938) on the canvas: the posts the opening
// keeps out of the three, each face's largest tier this visit, and the faces
// the viewer saw. The screen decides (`MapsViewController+Visit`); the
// canvas applies.

extension MapboxCanvas {
    /// A visit opens: the posts `heard` in the last two visits stay out of
    /// the three while others are in view, the heard post first, for the
    /// whole visit; the focus a step left goes; the three are picked again
    /// at rest — the opening's one change.
    func openVisit(heard: [PostID: Date]) {
        visitHeard = heard
        snappedNav.forgetFocus()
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

    /// Each face's largest tier this visit, `ceiling` of its post: every
    /// face's `atOpening`, else only the faces not drawn yet
    /// (`MapFacesModel.setCeiling`).
    func setFaceCeilings(atOpening: Bool, _ ceiling: (MapPin) -> MapFaceCeiling) {
        var ceilings: [String: MapFaceCeiling] = [:]
        for marker in store.markers {
            guard let pin = (marker as? MapAnnotation)?.pin, let id = store.entry(for: marker)?.id else { continue }
            ceilings[id] = ceiling(pin)
        }
        faces.setCeilings(ceilings, atOpening: atOpening)
    }

    /// The posts whose faces stand on the screen now, with their likes:
    /// what a visit saw.
    var visitPostsOnScreen: [PostID: Int64] {
        let screen = mapView.bounds
        var seen: [PostID: Int64] = [:]
        for face in faces.drawnFaces() where screen.contains(face.centre) {
            guard let pin = (store.entry(face.id)?.marker as? MapAnnotation)?.pin else { continue }
            seen[pin.postID] = pin.likeCount
        }
        return seen
    }
}
