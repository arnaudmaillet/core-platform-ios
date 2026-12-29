@preconcurrency import MapboxMaps
import UIKit

// The canvas as the host of the steered glide (#3213, `MapGlideSteering`):
// what it decides on, and Mapbox's inertia handed over to it.

extension MapboxCanvas: MapGlideSteeringHost {
    /// Nil where a glide is never steered: on the globe and while it turns
    /// into the flat map, with two fingers, with another move under way.
    func glideScene() -> MapGlideScene? {
        guard fingerWatch.mostAtOnce <= 1, movers == 1, let frame = faces.lastFrame, frame.phase == 0 else {
            return nil
        }
        let map: MapboxMap = self.map
        return MapGlideScene(
            spot: focusSpot, height: mapView.bounds.height, centre: MapPoint(map.cameraState.center),
            faces: focusCandidates().compactMap { candidate in
                // Its face and its true point from the same frame.
                guard let record = faces.model.records[candidate.id], let anchor = frame.screenPoint(record.anchor)
                else { return nil }
                return MapGlideScene.Face(
                    id: candidate.id, point: MapPoint(record.drawnCoordinate),
                    offset: CGVector(dx: candidate.centre.x - anchor.x, dy: candidate.centre.y - anchor.y),
                    outline: candidate.outline
                )
            },
            under: { MapPoint(map.coordinate(for: $0)) }
        )
    }

    func glideFacesAreLaid(within radius: CGFloat, of stop: MapPoint) -> Bool {
        faces.areLaid(within: Double(radius), of: stop, at: glidePoint(for: stop.coordinate))
    }

    /// Where `coordinate` stands on the screen, or past its edges.
    /// ⚠️ `point(for:)` SAYS (-1, -1) PAST AN EDGE, where a long glide starts
    /// or ends: the last frame's matrices say it then.
    func glidePoint(for coordinate: CLLocationCoordinate2D) -> CGPoint {
        let point = map.point(for: coordinate)
        guard point.x < 0 || point.y < 0, let frame = faces.lastFrame else { return point }
        return frame.project(MapFaceAnchor(coordinate)).point
    }

    /// What `lift`'s glide has left to run.
    func remainingGlide(_ lift: MapFreeNavGlide.Lift) -> CGVector {
        lift.remaining(centreNow: glidePoint(for: lift.centre))
    }

    /// Ours first, Mapbox's inertia cancelled inside it: the map never comes
    /// to a rest between the two.
    func glideWillSteer() {
        beginMoving()
        map.beginGesture()
        map.beginAnimation()
        mapView.camera.cancelAnimations()
    }

    func glideMoves(to centre: MapPoint) {
        map.setCamera(to: CameraOptions(center: centre.coordinate))
    }

    func glideDidSteer() {
        map.endAnimation()
        map.endGesture()
        guard movers > 0 else { return }
        endMoving()
    }

    /// The glide curves onto `glide`'s post: heard now if `hears`, the faces
    /// laid for the map as it will rest, its true point on the focus spot.
    func steer(along glide: MapSteeredGlide, hears: Bool) {
        let coordinate = glide.point.coordinate
        let point = glidePoint(for: coordinate), spot = focusSpot
        let travel = CGVector(dx: spot.x - point.x, dy: spot.y - point.y)
        faces.freeArea = topThreeViewport.offsetBy(dx: -travel.dx, dy: -travel.dy)
        // What is left to run is read off the post itself: exact, tilted or
        // not.
        if hears {
            focusNav.hear(glide.id)
            freeNavGlide.heardAtLift(glide.id, glide: travel, centre: coordinate, point: point)
        } else {
            freeNavGlide.flung(glide: travel, centre: coordinate, point: point)
        }
        MapFreeNavLog.steered(glide, hears: hears)
    }

    /// The post `glide` ends on is heard, unless it left the map meanwhile.
    func hearSteered(_ glide: MapSteeredGlide) -> String? {
        guard faces.model.records[glide.id] != nil else { return nil }
        focusNav.hear(glide.id)
        return glide.id
    }

    /// At rest where the arc ended: its face stands under the reticle by
    /// construction, so nothing is looked at again.
    /// ⚠️ NEVER `checkAtRest` HERE: it measures the face where the pass laid it
    /// among its neighbours, not where it grew to, and would hear it no more.
    func restedOnSteeredFace() -> Bool {
        guard let id = glideSteering.takeArrival(), let record = faces.model.records[id], record.tier?.isFace == true
        else { return false }
        if focusIsFree { focusNav.hear(id) }
        let point = map.point(for: record.drawnCoordinate), spot = focusSpot
        MapFreeNavLog.arrived(id, off: hypot(point.x - spot.x, point.y - spot.y))
        return true
    }
}
