import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// Snapped navigation on the Mapbox map (#2803, `-map-snapped-nav`): the
// canvas as the navigator's host — the faces a step may land on, the focus
// spot, the glide, the reach, and the focus put first among the three.

extension MapboxCanvas: MapSnappedNavHost {
    /// Sets the navigator up, once (`init`, the flag on, after the edge
    /// zoom). One finger steps; two fingers pan freely — Mapbox's own pan,
    /// its inertia included, made to need two touches (the owner
    /// 2026-12-08: the pinch alone did not pan); a long press then a drag
    /// pans freely too. No delay for either.
    func installSnappedNav() {
        let navigator = MapSnappedNavigator(host: self)
        snappedNav = navigator
        (mapView.gestures.panGestureRecognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches = 2
        let swipe = UIPanGestureRecognizer(target: navigator, action: #selector(MapSnappedNavigator.swipeMoved(_:)))
        swipe.maximumNumberOfTouches = 1
        let press = UILongPressGestureRecognizer(
            target: navigator, action: #selector(MapSnappedNavigator.pressMoved(_:))
        )
        press.minimumPressDuration = 0.3
        press.allowableMovement = 12
        for recognizer in [swipe, press] as [UIGestureRecognizer] {
            recognizer.delegate = snappedGestureDelegate
            if let edge = edgeZoom?.installedRecognizer { recognizer.require(toFail: edge) }
            mapView.addGestureRecognizer(recognizer)
        }
        installFreeToggle()
        refreshFreeAction()
        #if DEBUG
        startSwipeHoldIfAsked()
        #endif
    }

    #if DEBUG
    /// `-map-swipe-hold <dx>,<dy>[,<seconds>]` (#2906): a swipe held on the
    /// focused face, re-aimed every quarter second as a finger held still
    /// would be read, then lifted after `seconds` if given.
    private func startSwipeHoldIfAsked() {
        let numbers = LaunchArgument.mapSwipeHold.value()?.split(separator: ",").compactMap { Double($0) } ?? []
        guard numbers.count >= 2 else { return }
        let translation = CGPoint(x: numbers[0], y: numbers[1])
        let seconds = numbers.count > 2 ? numbers[2] : nil
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: .seconds(10))
            let started = CACurrentMediaTime()
            print("MAPFACES swipe-hold down \(translation)")
            var shown: String?
            while let navigator = self?.snappedNav, seconds.map({ CACurrentMediaTime() - started < $0 }) ?? true {
                navigator.showAim(translation: translation, speed: 0)
                let aim = navigator.aim(translation: CGVector(dx: translation.x, dy: translation.y), speed: 0)
                let said = aim.map {
                    "\($0.target?.id ?? "reach") detent=\($0.detent) onScreen=\($0.onScreen)"
                } ?? "none"
                if said != shown, let faces = self?.faces {
                    print("MAPFACES swipe-hold aims \(said) preHalo=\(faces.preHalo.id ?? "-") "
                        + "bridge=\(faces.aimBridge.end.map { "\($0)" } ?? "-") halo=\(faces.haloID ?? "-")")
                }
                shown = said
                try? await Task.sleep(for: .milliseconds(250))
            }
            print("MAPFACES swipe-hold lifted")
            self?.snappedNav?.fingerLifted(translation: CGVector(dx: translation.x, dy: translation.y), speed: 0)
        }
    }
    #endif

    /// Whether a reach's camera is under way (till its rest).
    var snappedIsFlying: Bool { snappedNav?.isFlying ?? false }

    /// Whether the map is free now (the halo out, the sound off).
    var snappedIsFree: Bool { snappedNav?.mode.isFree ?? false }

    /// Whether the lasting free mode is on (#2809): the halo out, the heard
    /// face playing on.
    var snappedIsFreeLocked: Bool { snappedNav?.isFreeLocked ?? false }

    func snappedCandidates() -> [MapSnappedPick.Candidate] {
        let drawn = faces.drawnFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
        // The posts the focused face alone hides stay within a step (#2811:
        // a heard media this large covers its neighbours), where they stand.
        // Not with the spread (#2822, the owner 2026-12-11): a step lands
        // only on a face drawn on the screen, never on a post that pops up
        // there — the flower shows what the face hides.
        guard !MapFacesScene.spreadHidden, let focus = snappedNav?.focusedID else { return drawn }
        let shown = Set(drawn.map(\.id))
        let hidden = faces.hiddenPosts(by: focus).filter {
            !shown.contains($0.id) && (store.entry($0.id).map { $0.marker is MapAnnotation } ?? false)
        }
        return drawn + hidden
    }

    /// The half size `id`'s face takes once heard (#2811): a media among the
    /// three a third of the screen wide, 4:5; anything else, none.
    func heardFaceHalves(of id: String) -> CGSize {
        guard MapFacesScene.heardMediaLarge, faces.model.records[id]?.shape == .square,
              let side = faces.model.placement.topMediaDiameters?.first else { return .zero }
        let halves = PlacementShape.halves(radius: side / 2, aspect: 4.0 / 5)
        return CGSize(width: halves.width, height: halves.height)
    }

    func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] {
        faces.offscreenFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
    }

    var snappedViewSide: CGFloat { max(mapView.bounds.width, mapView.bounds.height) }

    var snappedFocusSpot: CGPoint {
        let free = topThreeViewport
        let height = snappedNav?.tuning.focusSpotHeight ?? MapSnappedNavTuning.standard.focusSpotHeight
        return CGPoint(x: free.midX, y: free.minY + free.height * height)
    }

    var snappedDefaultFocus: String? { faces.topIDs.first }

    /// The comfort zone (#2923): the free map less `comfortInset` a side.
    var snappedComfortZone: CGRect? {
        let free = topThreeViewport
        let inset = snappedNav?.tuning.comfortInset ?? MapSnappedNavTuning.standard.comfortInset
        return free.insetBy(dx: free.width * inset, dy: free.height * inset)
    }

    var snappedZoom: Double { Double(map.cameraState.zoom) }

    /// The halo out while free; the focus first among the three, at once
    /// (a step's target grows while the camera glides); the heard face then.
    func snappedChanged() {
        #if DEBUG
        if Self.logsTopThree {
            print("MAPFACES snapped \(snappedIsFree ? "free" : "snapped") focus=\(snappedNav?.focusedID ?? "-")")
        }
        #endif
        faces.setHaloSuppressed(snappedIsFree)
        // The lasting free mode looks through its loupe at once (#2809).
        if snappedIsFreeLocked { scheduleTopThreePick() }
        if !snappedIsFree, let navigator = snappedNav {
            let drawn = Set(snappedCandidates().map(\.id))
            // A reach's landing face may not be drawn yet: the halo waits
            // on it and rides its entrance (`landHalo`), boosted from its
            // first frame.
            let focus = snappedShownFocus(drawn: drawn)
            if let focus, focus != navigator.focusID { navigator.follow(focus) }
            if let focus, navigator.arrivingID == focus { faces.landHalo(on: focus) }
            if faces.setTopThree(MapSnappedOrder.three(focus: focus, ranked: faces.topIDs)) {
                accessibility.setNeedsRebuild()
            }
        }
        // A step's drop of light was for this change only (#2922).
        faces.haloTravelsNext = false
        refreshHeardCover()
        onTopThreeChange?()
    }

    /// The face the focus shows on: the focused face if `drawn` (or a
    /// reach's landing face, not drawn yet); else the face a placement gave
    /// it to (#2794: the face hiding it stands for it); else none.
    func snappedShownFocus(drawn: Set<String>) -> String? {
        guard let navigator = snappedNav, let id = navigator.focusID else { return nil }
        return MapSnappedFocus.shown(
            id, drawn: drawn, arriving: navigator.arrivingID,
            hider: faces.lastLayout?.groups.first { $0.value.contains(id) }?.key, first: faces.topIDs.first
        )
    }

    /// The viewer's own step (#2922): the halo's change it brings travels.
    func snappedUserStepped() {
        faces.haloTravelsNext = true
        onUsage?(.stepped)
    }

    /// The step's glide: the camera carries on in the swipe's direction till
    /// the target sits on the focus spot; Mapbox's inertia gives way.
    func snappedGlide(to target: MapSnappedPick.Candidate) {
        let centre = MapSnappedCamera.centre(
            target: target.centre, spot: snappedFocusSpot, free: topThreeViewport,
            viewCentre: CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY), face: heardFaceHalves(of: target.id),
            tuning: snappedNav?.tuning ?? .standard
        )
        #if DEBUG
        if Self.logsTopThree { print("MAPFACES snapped step to=\(target.id) recentres=\(centre != nil)") }
        #endif
        // The step holds the faces' layout (#2863, `PlacementFreeze`), the
        // map moving or not, when its target is one of them; a face the
        // layout does not hold (off the screen) is laid as the camera goes.
        let holds = faces.lastLayout?.entries.contains { $0.id == target.id } ?? false
        if holds { faces.holdLayout() } else { faces.releaseLayout() }
        // Landing in the comfort zone: the map stays.
        guard let centre else { return }
        mapView.camera.cancelAnimations()
        let glide = snappedNav?.tuning.stepGlide ?? MapSnappedNavTuning.standard.stepGlide
        let motion: MapCameraMotion = UIAccessibility.isReduceMotionEnabled
            ? .ease(duration: 0.15, curve: .easeInOut) : .ease(duration: glide, curve: .easeOut)
        // The short way round: an ease runs the raw longitude, so -170° to
        // 120° crossed the Atlantic, not the Pacific (the owner 2026-12-09).
        let point = map.coordinate(for: centre)
        let longitude = MapSnappedReach.shortWay(
            to: point.longitude, from: map.cameraState.center.longitude,
            eastOnTie: target.centre.x >= mapView.bounds.midX
        )
        let target = CLLocationCoordinate2D(latitude: point.latitude, longitude: longitude)
        usageCause = .step
        move(to: CameraOptions(center: target), motion: motion, holdsFaces: holds)
    }

    /// The VoiceOver rotor's posts, in its order (#2803), among `ids`.
    func snappedRotorOrder(_ ids: [String]) -> [String] {
        guard let navigator = snappedNav else { return ids }
        let wanted = Set(ids)
        return MapSnappedSpeech.rotorOrder(
            from: navigator.focusedID, among: snappedCandidates().filter { wanted.contains($0.id) },
            seen: navigator.seen, tuning: navigator.tuning
        )
    }

    /// The rotor's step: focus and glide, then say where the post is from
    /// the one focused before — "2 km south".
    func snappedRotorStep(to id: String, label: String) {
        let before = snappedNav?.focusedID.flatMap { store.entry($0)?.marker.coordinate }
        snappedNav?.focusByRotor(id)
        guard let after = store.entry(id)?.marker.coordinate else { return }
        var words = label
        if let before {
            let from = CLLocation(latitude: before.latitude, longitude: before.longitude)
            let to = CLLocation(latitude: after.latitude, longitude: after.longitude)
            words += ", " + MapSnappedSpeech.whereabouts(
                distance: from.distance(from: to),
                bearing: MapSnappedReach.initialBearing(from: Self.reachPoint(before), to: Self.reachPoint(after))
            )
        }
        UIAccessibility.post(notification: .announcement, argument: words)
    }

    static func reachPoint(_ coordinate: CLLocationCoordinate2D) -> MapSnappedReach.Point {
        MapSnappedReach.Point(latitude: coordinate.latitude, longitude: coordinate.longitude)
    }

    func snappedPanBegan() {
        mapView.camera.cancelAnimations()
        // The viewer moves the map: the faces are laid again (#2863).
        faces.releaseLayout()
        usageCause = .finger
        beginMoving()
    }

    /// The map follows the finger by `delta`, at once.
    func snappedPan(by delta: CGVector) {
        let point = CGPoint(x: mapView.bounds.midX - delta.dx, y: mapView.bounds.midY - delta.dy)
        map.setCamera(to: CameraOptions(center: map.coordinate(for: point)))
    }

    /// The release: an inertia along the finger's velocity, eased out.
    func snappedPanEnded(velocity: CGVector) {
        let speed = hypot(velocity.dx, velocity.dy)
        if speed > 80 {
            let travel = min(speed * 0.25, 900) / speed
            let point = CGPoint(
                x: mapView.bounds.midX - velocity.dx * travel, y: mapView.bounds.midY - velocity.dy * travel
            )
            // The short way round (#2809): free, one finger crosses the
            // antimeridian, and an ease runs the raw longitude.
            let landing = map.coordinate(for: point)
            let longitude = MapSnappedReach.shortWay(
                to: landing.longitude, from: map.cameraState.center.longitude, eastOnTie: velocity.dx < 0
            )
            let centre = CLLocationCoordinate2D(latitude: landing.latitude, longitude: longitude)
            // The viewer's own pan: it holds no layout (#2863).
            move(
                to: CameraOptions(center: centre), motion: .ease(duration: 0.6, curve: .easeOut), holdsFaces: false,
                automatic: false
            )
        }
        endMoving()
    }

    /// The halo's lean while a swipe is read; none under Reduce Motion, and
    /// none once the swipe aims (#2906: the bridge says where it goes).
    func snappedLean(_ offset: CGVector) {
        faces.setHaloLean(UIAccessibility.isReduceMotionEnabled ? .zero : offset)
    }

    /// The swipe's target (#2832): on the screen it wears the quiet
    /// pre-halo and the dotted bridge runs to it (#2906); off it — or the
    /// reach — a short arc of the edge light where the line from the focused
    /// face toward it leaves the screen, the bridge running to that arc.
    func snappedAim(_ aim: MapSnappedAim.Aim?, from origin: CGPoint?) {
        guard let aim, !aim.onScreen, let origin else {
            aimArc?.hideArc()
            faces.setAim(target: aim?.onScreen == true ? aim?.target : nil, edge: nil)
            return
        }
        let towards = aim.target.map { CGVector(dx: $0.centre.x - origin.x, dy: $0.centre.y - origin.y) } ?? aim.direction
        let arc = aimArc ?? makeAimArc()
        guard let point = MapSnappedAim.edgePoint(
            from: origin, direction: towards, in: arc.bounds, corner: MapFreeGlowLook.displayCorner(of: arc)
        ) else {
            arc.hideArc()
            faces.setAim(target: nil, edge: nil)
            return
        }
        arc.showArc(at: point)
        faces.setAim(target: nil, edge: arc.convert(point, to: mapView))
    }

    /// The arc's light, as the free mode's edge light: over the map, under
    /// the chrome.
    private func makeAimArc() -> MapFreeGlowMetalView {
        let arc = MapFreeGlowMetalView(arcLength: MapSnappedAimTuning.standard.arcLength)
        arc.frame = container.bounds
        arc.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        container.addSubview(arc)
        arc.layoutIfNeeded()
        aimArc = arc
        return arc
    }

    // MARK: - The reach

    /// From the focused post (else the camera's centre), the swipe as a
    /// bearing, the view grown then the world (`MapSnappedReach.probes`).
    func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? {
        guard snappedProbe != nil else { return nil }
        let focused = snappedNav?.focusedID.flatMap { store.entry($0)?.marker.coordinate }
        let origin = Self.reachPoint(focused ?? map.cameraState.center)
        let region = self.region
        let tuning = snappedNav?.tuning ?? .standard
        return MapSnappedReach.Field(
            origin: origin,
            bearing: MapSnappedReach.bearing(of: direction, cameraBearing: Double(map.cameraState.bearing)),
            probes: MapSnappedReach.probes(
                around: origin, latitudeSpan: region.span.latitudeDelta, longitudeSpan: region.span.longitudeDelta,
                tuning: tuning
            )
        )
    }

    func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void) {
        guard let probe = snappedProbe else { return done([]) }
        Task { @MainActor in done(await probe(viewport)) }
    }

    func snappedFaceID(of post: MapSnappedReach.Post) -> String? {
        store.order.first { id in
            (store.entry(id)?.marker as? MapAnnotation)?.pin.postID.rawValue == post.id
        }
    }

    func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool {
        let centre = map.cameraState.center
        guard MapSnappedReach.isOnNearSide(
            post.point, of: MapSnappedReach.Point(latitude: centre.latitude, longitude: centre.longitude)
        ) else { return false }
        return snappedScreenPoint(of: post).map { mapView.bounds.contains($0) } ?? false
    }

    /// Mapbox answers (-1, -1) for a point it cannot place (the globe's far
    /// side): nil.
    func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint? {
        let coordinate = CLLocationCoordinate2D(latitude: post.point.latitude, longitude: post.point.longitude)
        let point = map.point(for: coordinate)
        guard point.x.isFinite, point.y.isFinite, point != CGPoint(x: -1, y: -1) else { return nil }
        return point
    }

    /// The camera that holds `origin` and `target` inside the free map,
    /// `reachMargin` in, at the zoom now or wider — never closer in — the
    /// target's longitude brought the short way round; one ease there.
    func snappedFly(to target: MapSnappedReach.Post, from origin: MapSnappedReach.Point, bearing: Double) {
        let tuning = snappedNav?.tuning ?? .standard
        let longitude = MapSnappedReach.flightLongitude(to: target.point, from: origin, bearing: bearing)
        let landing = CLLocationCoordinate2D(latitude: target.point.latitude, longitude: longitude)
        // Farther than a quarter turn the globe cannot hold both (the owner
        // 2026-12-09, Paris to its antipode): the target alone, the way the
        // swipe went.
        let together = MapSnappedReach.fitTogether(origin, target.point)
        let coordinates = together
            ? [CLLocationCoordinate2D(latitude: origin.latitude, longitude: origin.longitude), landing] : [landing]
        let free = topThreeViewport, bounds = mapView.bounds, margin = tuning.reachMargin
        let padding = UIEdgeInsets(
            top: free.minY - bounds.minY + margin, left: free.minX - bounds.minX + margin,
            bottom: bounds.maxY - free.maxY + margin, right: bounds.maxX - free.maxX + margin
        )
        let state = map.cameraState
        guard var camera = try? map.camera(
            for: coordinates, camera: CameraOptions(bearing: state.bearing, pitch: state.pitch),
            coordinatesPadding: padding, maxZoom: Double(state.zoom), offset: nil
        ) else { return }
        // The fit wraps its centre back into ±180°, and an ease runs the raw
        // longitude: the short way from where the camera stands (the owner
        // 2026-12-09: Asia to North America crossed Africa); for a tie (the
        // antipode), the way `longitude` goes from the origin.
        if let centre = camera.center {
            let start = state.center.longitude, east = MapSnappedReach.isEastward(bearing)
            let end = MapSnappedReach.isTie(origin, target.point)
                ? MapSnappedReach.way(to: centre.longitude, from: start, eastward: east)
                : MapSnappedReach.shortWay(to: centre.longitude, from: start, eastOnTie: east)
            camera.center = CLLocationCoordinate2D(latitude: centre.latitude, longitude: end)
        }
        #if DEBUG
        if Self.logsTopThree {
            print("MAPFACES snapped reach to=\(target.id) zoom=\(state.zoom)→\(camera.zoom ?? state.zoom)")
        }
        #endif
        mapView.camera.cancelAnimations()
        // The landing's posts first, so the faces on the way are the ones
        // it lands on (the owner 2026-12-09: they all changed at the end).
        onSnappedFlight?(region(for: camera))
        let motion: MapCameraMotion = UIAccessibility.isReduceMotionEnabled
            ? .ease(duration: 0.15, curve: .easeInOut)
            : together ? .ease(duration: tuning.reachGlide, curve: .easeInOut) : .fly(duration: tuning.farFlight)
        // A reach lands where the held layout has no face (#2863): laid as
        // the camera goes. The MVP (the owner 2026-12-15): the zoom out that
        // frames both is the viewer's own flick, one ease as asked (≤ 1 s);
        // past a quarter turn, the calm camera's far cut (#2923's dip), the
        // place's title at its rest (#2927) — never a long flight.
        usageCause = .step
        if style.isCalm, together {
            let glide = min(tuning.reachGlide, MapCalmCamera.longest)
            let ease = MapCameraMotion.ease(duration: glide, curve: .easeInOut)
            return move(to: camera, motion: ease, holdsFaces: false, automatic: false)
        }
        move(to: camera, motion: motion, holdsFaces: false)
    }

    /// Nothing that way on the whole map: the map nudges that way and comes
    /// back. None under Reduce Motion (the haptic says it).
    func snappedRebound(_ direction: CGVector) {
        #if DEBUG
        if Self.logsTopThree { print("MAPFACES snapped rebound dir=\(Int(direction.dx)),\(Int(direction.dy))") }
        #endif
        // The MVP (#2923): nothing that way within reach says so.
        if style.isCalm { onNothingThisWay?() }
        onUsage?(.rebounded)
        let length = hypot(direction.dx, direction.dy)
        guard length > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        let distance = snappedNav?.tuning.reboundDistance ?? MapSnappedNavTuning.standard.reboundDistance
        let home = map.cameraState.center
        let nudge = CGPoint(
            x: mapView.bounds.midX + direction.dx / length * distance,
            y: mapView.bounds.midY + direction.dy / length * distance
        )
        mapView.camera.cancelAnimations()
        usageCause = .step
        move(
            to: CameraOptions(center: map.coordinate(for: nudge)), motion: .ease(duration: 0.12, curve: .easeOut),
            automatic: false
        )
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { [weak self] in
            MainActor.assumeIsolated {
                self?.usageCause = .step
                self?.move(
                    to: CameraOptions(center: home), motion: .ease(duration: 0.22, curve: .easeInOut), automatic: false
                )
            }
        }
    }
}

/// The snapped gestures recognise alongside the map's own: a second finger
/// starts Mapbox's pinch while the swipe gives way (`swipeAbandoned`).
final class MapSnappedGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
