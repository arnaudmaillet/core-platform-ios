import CoreLocation
@preconcurrency import MapboxMaps
import UIKit

// The step keeps the viewer's zoom (#2923, revision 2, the MVP):
// the canvas measures how far a step's post lies (`MapStepMove.choose`) and
// runs the move — a pan, a bell, a cut, or the globe's turn — at the zoom the
// viewer chose. The place's title follows at the rest (#2927's seams).

extension MapboxCanvas {
    /// `id`'s post and where it stands.
    func snappedPost(ofFace id: String) -> MapSnappedReach.Post? {
        guard let marker = store.entry(id)?.marker, let annotation = marker as? MapAnnotation else { return nil }
        return MapSnappedReach.Post(id: annotation.pin.postID.rawValue, point: Self.reachPoint(marker.coordinate))
    }

    /// Whether the globe is on the screen: a step turns it.
    private var stepsOnThePlanet: Bool {
        let tuning = snappedNav.tuning.move
        return Double(map.cameraState.zoom) < tuning.planetZoom
    }

    /// Where the camera's centre goes so `point` sits on the focus spot at
    /// the zoom, bearing and tilt now: the camera moved by what lies between
    /// the point under the spot and `point` — on the flat map a move is a
    /// translation, so it lands exactly, tilted or not. On the globe, the
    /// post itself at the centre. The longitude is not unwrapped: the move
    /// picks its way round.
    func stepCentre(for point: MapSnappedReach.Point) -> CLLocationCoordinate2D {
        let target = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        guard !stepsOnThePlanet else { return target }
        let state = map.cameraState
        let spot = map.coordinate(for: snappedFocusSpot)
        guard CLLocationCoordinate2DIsValid(spot) else { return target }
        let longitude = MapSnappedReach.unwrapped(target.longitude, near: spot.longitude) - spot.longitude
        var centre = MapPoint(state.center)
        centre.y = min(max(centre.y + MapPoint(target).y - MapPoint(spot).y, 0), WebMercator.worldSide)
        let moved = MapSnappedReach.unwrapped(state.center.longitude + longitude, near: 0)
        return CLLocationCoordinate2D(latitude: centre.coordinate.latitude, longitude: moved)
    }

    /// How the camera would go to `post` now (`MapStepMove.choose`), the
    /// flick going `direction` on the screen: the map stays when the post
    /// is drawn in the comfort zone; else by how far its centre moves, in
    /// screens along the move and in metres.
    func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove {
        let tuning = snappedNav.tuning
        if let point = snappedScreenPoint(of: post), snappedIsOnScreen(post), MapSnappedCamera.centre(
            target: point, spot: snappedFocusSpot, free: topThreeViewport,
            viewCentre: CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY),
            face: snappedFaceID(of: post).map { heardFaceHalves(of: $0) } ?? .zero, tuning: tuning
        ) == nil {
            return .stay
        }
        let state = map.cameraState
        let centre = stepCentre(for: post.point)
        let from = Self.reachPoint(state.center), to = Self.reachPoint(centre)
        let metres = MapSnappedReach.distance(from: from, to: to)
        let points = MapboxCameraMath.worldPoints(zoom: Double(state.zoom))
        let east = (MapSnappedReach.unwrapped(centre.longitude, near: state.center.longitude) - state.center.longitude)
            / 360 * points
        let south = (MapPoint(centre).y - MapPoint(state.center).y) / WebMercator.worldSide * points
        // The map's north and east on the screen's axes: the map turned by
        // its bearing.
        let angle = -state.bearing * .pi / 180
        let offset = CGVector(
            dx: east * cos(angle) - south * sin(angle), dy: east * sin(angle) + south * cos(angle)
        )
        let compass = MapSnappedReach.bearing(of: direction, cameraBearing: state.bearing)
        return MapStepMove.choose(
            screens: MapStepMove.screens(offset: offset, in: mapView.bounds.size), metres: metres,
            planet: stepsOnThePlanet, arc: metres / MapSnappedReach.halfTurn * 180,
            eastward: MapStepMove.turnsEastward(bearing: compass, tuning: tuning.move), allowsBell: allowsBell,
            reducesMotion: UIAccessibility.isReduceMotionEnabled, tuning: tuning.move
        )
    }

    /// A step onto a face drawn now (a pan, or the map stays): the faces'
    /// layout held as the glide holds it (#2863) — the faces slide with the
    /// map, nothing is re-laid — and the pan the viewer's own, as long as
    /// its distance says (250–600 ms), with no overshoot.
    func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove) {
        guard move.keepsFaces, let post = snappedPost(ofFace: target.id) else { return snappedGlide(to: target) }
        // The new heard face stays where it stands; the others move (#2982).
        faces.pinFocus(target.id)
        let holds = faces.lastLayout?.entries.contains { $0.id == target.id } ?? false
        if holds { faces.holdLayout() } else { faces.releaseLayout() }
        // In the comfort zone: the map stays.
        guard case .pan(let duration) = move else { return }
        mapView.camera.cancelAnimations()
        usageCause = .step
        self.move(
            to: CameraOptions(center: shortWay(to: stepCentre(for: post.point), eastward: nil)),
            motion: .ease(duration: duration, curve: .easeOut), holdsFaces: holds, automatic: false
        )
    }

    /// A step onto `post` with `move`, the halo out on the way and landing
    /// at the camera's rest (`MapSnappedNavigator.travel`): the landing's
    /// posts asked for first, then the pan, the bell, the cut or the turn.
    func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove) {
        let state = map.cameraState
        let centre = stepCentre(for: post.point)
        mapView.camera.cancelAnimations()
        onSnappedFlight?(region(for: CameraOptions(center: centre, zoom: state.zoom)))
        #if DEBUG
        print("MAPMVP step to=\(post.id) \(move)")
        #endif
        // The move's cause for the usage measure (#2935): a step, or a cut.
        usageCause = move.usageCause
        switch move {
        case .stay, .pan:
            let duration = move == .stay ? MapStepMoveTuning.standard.panDurations.lowerBound : move.duration
            self.move(
                to: CameraOptions(center: shortWay(to: centre, eastward: nil)),
                motion: .ease(duration: duration, curve: .easeOut), holdsFaces: false, automatic: false
            )
        case .bell(let levels, let duration):
            runBell(to: shortWay(to: centre, eastward: nil), levels: levels, duration: duration, post: post)
        case .cut:
            // The calm camera's dip (#2923): the place's title at its rest.
            faces.releaseLayout()
            calmMoveToken += 1
            dip(to: CameraOptions(center: centre, zoom: state.zoom))
        case .turn(let duration, let eastward):
            // The globe turns the way of the flick (replacing #2803's
            // shortest way): an ease runs the raw longitude.
            self.move(
                to: CameraOptions(center: shortWay(to: centre, eastward: eastward)),
                motion: .ease(duration: duration, curve: .easeInOut), holdsFaces: false, automatic: false
            )
        }
    }

    /// `centre` with its longitude unwrapped from the camera's: east or west
    /// as asked, else the short way round.
    private func shortWay(to centre: CLLocationCoordinate2D, eastward: Bool?) -> CLLocationCoordinate2D {
        let start = map.cameraState.center.longitude
        let longitude = eastward.map { MapSnappedReach.way(to: centre.longitude, from: start, eastward: $0) }
            ?? MapSnappedReach.shortWay(to: centre.longitude, from: start, eastOnTie: true)
        return CLLocationCoordinate2D(latitude: centre.latitude, longitude: longitude)
    }

    /// The bell: out `levels` to the midpoint, then in to `end` at the zoom
    /// it left, each half over half of `duration` — the faces frozen on the
    /// way out and swapped once at the top (`MapFacesScene+Bell`). A touch
    /// stops it (`stopCalmMove`): the faces are laid where the map is.
    private func runBell(
        to end: CLLocationCoordinate2D, levels: Double, duration: TimeInterval, post: MapSnappedReach.Post
    ) {
        let state = map.cameraState
        let zoom = Double(state.zoom)
        let top = max(MapboxCameraMath.zoomRange.lowerBound, zoom - levels)
        let middle = CLLocationCoordinate2D(
            latitude: (state.center.latitude + end.latitude) / 2, longitude: (state.center.longitude + end.longitude) / 2
        )
        calmMoveToken += 1
        let token = calmMoveToken
        faces.beginBell(MapFacesBell(startZoom: zoom, topZoom: top, endZoom: zoom), arrival: end) { [weak self] in
            self?.snappedFaceID(of: post)
        }
        beginMoving()
        mapView.camera.ease(
            to: CameraOptions(center: middle, zoom: CGFloat(top)), duration: duration / 2, curve: .easeIn
        ) { [weak self] position in
            MainActor.assumeIsolated {
                guard let self else { return }
                defer { self.endMoving() }
                guard position == .end, token == self.calmMoveToken else { return self.faces.endBell(completed: false) }
                self.faces.bellReachedTop()
                self.beginMoving()
                self.mapView.camera.ease(
                    to: CameraOptions(center: end, zoom: CGFloat(zoom)), duration: duration / 2, curve: .easeOut
                ) { [weak self] position in
                    MainActor.assumeIsolated {
                        guard let self else { return }
                        self.faces.endBell(completed: position == .end && token == self.calmMoveToken)
                        self.endMoving()
                    }
                }
            }
        }
    }
}
