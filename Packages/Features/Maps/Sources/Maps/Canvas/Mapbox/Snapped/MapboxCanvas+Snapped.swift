import CoreLocation
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// Snapped navigation on the Mapbox map (#2803; the map's own since #2944):
// the canvas as the navigator's host — the faces a step may land on, the focus
// spot, the glide, the reach, and the focus put first among the three.

extension MapboxCanvas: MapSnappedNavHost {
    /// Sets the navigator up, once (`init`, after the edge zoom). One
    /// finger steps; two fingers pan freely — Mapbox's own pan, its inertia
    /// included, made to need two touches (the owner 2026-12-08: the pinch
    /// alone did not pan); a long press then a drag pans freely too. No
    /// delay for either.
    func installSnappedNav() {
        // `-map-free-nav` (DEBUG): one finger is Mapbox's pan, no step.
        if MapFlags.freeNav { return installFreeNav() }
        let navigator = snappedNav
        (mapView.gestures.panGestureRecognizer as? UIPanGestureRecognizer)?.minimumNumberOfTouches = 2
        let swipe = UIPanGestureRecognizer(target: navigator, action: #selector(MapSnappedNavigator.swipeMoved(_:)))
        swipe.maximumNumberOfTouches = 1
        let press = UILongPressGestureRecognizer(
            target: navigator, action: #selector(MapSnappedNavigator.pressMoved(_:))
        )
        press.minimumPressDuration = 0.3
        press.allowableMovement = 12
        // A double tap's second touch is the quick zoom's (#2941): the
        // swipe and the press refuse it, so it never steps or scrubs.
        snappedGestureDelegate.quickZoomClaims = { [weak self] in
            self?.edgeZoom?.quickRecognizer.claimsCurrentTouch ?? false
        }
        for recognizer in [swipe, press] as [UIGestureRecognizer] {
            recognizer.delegate = snappedGestureDelegate
            if let edge = edgeZoom?.recognizer { recognizer.require(toFail: edge) }
            mapView.addGestureRecognizer(recognizer)
        }
        installDoubleTapZoom()
        #if DEBUG
        startSwipeHoldIfAsked()
        startSwipePathIfAsked()
        #endif
    }

    #if DEBUG
    /// `-map-swipe-hold <dx>,<dy>[,<seconds>]`: a swipe held on the
    /// focused face, scrubbed every quarter second as a finger held still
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
                let vector = CGVector(dx: translation.x, dy: translation.y)
                navigator.scrub(translation: vector, speed: 0)
                let aim = navigator.aim(translation: vector, speed: 0)
                let said = aim.map { "\($0.target?.id ?? "reach") onScreen=\($0.onScreen)" } ?? "none"
                if said != shown, let faces = self?.faces {
                    print("MAPFACES swipe-hold aims \(said) halo=\(faces.haloID ?? "-")")
                }
                shown = said
                try? await Task.sleep(for: .milliseconds(250))
            }
            print("MAPFACES swipe-hold lifted")
            self?.snappedNav.fingerLifted(translation: CGVector(dx: translation.x, dy: translation.y), speed: 0)
        }
    }
    #endif

    /// Whether a step's camera is under way to a post (till its rest).
    var snappedIsFlying: Bool { snappedNav.isFlying }

    /// Whether the map is free now (the halo out, the sound off).
    var snappedIsFree: Bool { snappedNav.mode.isFree }

    func snappedCandidates() -> [MapSnappedPick.Candidate] {
        // A step lands only on a face drawn on the screen, never on a post
        // that pops up there (#2822, the owner 2026-12-11): the flower shows
        // what a face hides.
        faces.drawnFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
    }

    /// The half size `id`'s face takes once heard (#2811): a media among the
    /// three a third of the screen wide, 4:5; a text post's tile (#2952);
    /// anything else, none.
    func heardFaceHalves(of id: String) -> CGSize {
        if let tile = faces.model.records[id]?.tile {
            let halves = PlacementShape.halves(radius: tile.side / 2, aspect: tile.aspect)
            return CGSize(width: halves.width, height: halves.height)
        }
        guard faces.model.records[id]?.shape == .square,
              let side = faces.model.placement.topMediaDiameters?.first else { return .zero }
        let halves = PlacementShape.halves(radius: side / 2, aspect: 4.0 / 5)
        return CGSize(width: halves.width, height: halves.height)
    }

    func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate] {
        faces.offscreenFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
    }

    var snappedViewSide: CGFloat { max(mapView.bounds.width, mapView.bounds.height) }

    /// Where the pick measures from: `focusSpotHeight` down the free map;
    /// on the free map (DEBUG `-map-free-nav`), its centre, whatever the
    /// focus spot's trial says — where the heard face drifts to and the
    /// reticle stands.
    var snappedFocusSpot: CGPoint {
        let free = topThreeViewport
        let height = MapFlags.freeNav ? 0.5 : snappedNav.tuning.focusSpotHeight
        return CGPoint(x: free.midX, y: free.minY + free.height * height)
    }

    var snappedDefaultFocus: String? { faces.topIDs.first }

    /// The comfort zone (#2923): the free map less `comfortInset` a side.
    var snappedComfortZone: CGRect? {
        let free = topThreeViewport
        let inset = snappedNav.tuning.comfortInset
        return free.insetBy(dx: free.width * inset, dy: free.height * inset)
    }

    var snappedZoom: Double { Double(map.cameraState.zoom) }

    var snappedSatellites: MapSatellites? { faces.activeSatellites }

    /// The heard face's satellites frozen from the faces laid now, at
    /// their true places (#2982, `MapSatellites`: a crown's seats are not
    /// where the posts are — frozen from them, each step would drift; and
    /// the pass's faces before the lens, a face the crown's keep-out dropped
    /// to a dot included): at every focus while snapped (`force`: a step's
    /// commit, the halo back after the viewer's own pan or zoom, a landing),
    /// else when the heard face changed (the opening's pick) or the zoom did
    /// (an edge zoom at rest). Each such crown owes ONE settle (#2982, r23,
    /// the owner: « un seul recalcul »): worked out again once its faces
    /// have stopped arriving (`settleCrown`), then held till the next focus.
    /// Held, a satellite the pass lays no more gives its axis to a face
    /// drawn (`replaceUnlaidSatellites`). Never while a finger aims; never
    /// from a layout they changed.
    func freezeSatellites(force: Bool) {
        // `-map-free-nav` (DEBUG): no satellites, so no crown.
        guard !snappedIsFree, !MapFlags.freeNav, let heard = faces.topIDs.first else { return }
        let zoom = snappedZoom
        let laid = satelliteCandidates()
        if !force, let held = faces.satellites, held.heard == heard,
           abs(held.zoom - zoom) <= PlacementFreeze.zoomTolerance {
            guard !faces.aimHeld else { return }
            crownPassAtRest()
            return replaceUnlaidSatellites(laid)
        }
        var frozen = MapSatellites.freeze(heard: heard, among: laid, zoom: zoom)
        frozen?.touches = fingerWatch.touches
        frozen?.owesSettle = true
        crownSettle.reset()
        faces.setSatellites(frozen)
        #if DEBUG
        if Self.logsTopThree {
            let why = force ? "focus" : "new"
            print("MAPFACES satellites heard=\(heard) \(why) laid=\(laid.count) " + Self.satellitesLine(frozen))
        }
        #endif
        // The opening's pick comes at rest: its wait starts now.
        if !force { crownPassAtRest() }
    }

    /// A pass at rest (#2982, r23): a crown that owes its settle waits
    /// for the faces to stop arriving (`MapCrownSettle`) — the first such
    /// pass is its landing; a step's camera still under way is none.
    func crownPassAtRest() {
        guard faces.frozenSatellites?.owesSettle == true, movers == 0, !fingerWatch.isDown, !snappedIsFlying
        else { return }
        crownSettle.passAtRest(now: CACurrentMediaTime()) { [weak self] in self?.settleCrown() }
    }

    /// The crown's one settle (#2982, r23): worked out again from the faces
    /// laid now, once, then held till the next focus. A finger landed on the
    /// map since the freeze, or the map freed: held as it stands. The map
    /// moving: the next pass at rest waits again.
    func settleCrown() {
        guard let held = faces.frozenSatellites, held.owesSettle else { return }
        var settled = held
        settled.owesSettle = false
        guard !snappedIsFree, held.recomputesAtSettle(touchesNow: fingerWatch.touches), !faces.aimHeld else {
            #if DEBUG
            if Self.logsTopThree { print("MAPFACES satellites heard=\(held.heard) settled held (touched)") }
            #endif
            return faces.setSatellites(settled)
        }
        guard movers == 0, !fingerWatch.isDown, !snappedIsFlying else { return }
        let laid = satelliteCandidates()
        if var frozen = MapSatellites.freeze(heard: held.heard, among: laid, zoom: snappedZoom) {
            frozen.touches = held.touches
            settled = frozen
        }
        faces.setSatellites(settled)
        #if DEBUG
        if Self.logsTopThree {
            print("MAPFACES satellites heard=\(held.heard) settled laid=\(laid.count) " + Self.satellitesLine(settled))
        }
        #endif
    }

    /// A layout drawn (#2982, r23): a way's reserve the lens drew is held
    /// as its satellite (`MapSatellites.holdingDrawn`: a drawn satellite is
    /// never swapped for a better one), and a crown owing its settle counts
    /// the pass if at rest.
    func crownLaidOut() {
        guard let frozen = faces.frozenSatellites, !faces.aimHeld else { return }
        if let crown = faces.lastLayout?.crown, crown.heard == frozen.heard {
            let held = frozen.holdingDrawn(crown.seated)
            if held != frozen {
                faces.setSatellites(held)
                #if DEBUG
                if Self.logsTopThree {
                    print("MAPFACES satellites heard=\(frozen.heard) held " + Self.satellitesLine(held))
                }
                #endif
            }
        }
        crownPassAtRest()
    }

    /// The crown held, each satellite the pass lays no more — hidden in a
    /// neighbour's group, gone — replaced by the nearest face drawn on the
    /// free map that fits its axis (#2982, the owner after r21: a swipe
    /// right met nothing while a face stood there); none, the axis empties.
    private func replaceUnlaidSatellites(_ laid: [MapSnappedPick.Candidate]) {
        guard let held = faces.frozenSatellites else { return }
        let unlaid = faces.unlaidSatellites()
        guard !unlaid.isEmpty else { return }
        let drawn = faces.activeSatellites?.ids ?? []
        let replaced = held.replacing(
            Set(unlaid.map(\.id)), among: laid, shown: faces.shownFaceIDs(on: topThreeViewport), drawn: drawn
        )
        faces.setSatellites(replaced)
        #if DEBUG
        if Self.logsTopThree {
            // `m44<m71`: m44 hidden in m71's group; bare, gone.
            let gone = unlaid.map { face in face.id + (face.hider.map { "<" + $0 } ?? "") }.joined(separator: ",")
            print("MAPFACES satellites heard=\(held.heard) replaced unlaid=\(gone) " + Self.satellitesLine(replaced))
        }
        #endif
    }

    #if DEBUG
    /// The crown as the last layout drew it (#2982, r22), on change:
    /// `MAPFACES satellites heard=m66 drawn E:m35 SW:m70* …
    /// unseated=m62(SW:edge) blocked=m13(S)<m62` — `*` a reserve;
    /// `unseated`, its grid seat refused (#2994, what refused it);
    /// `blocked`, another satellite on its path.
    func logCrownOutcome() {
        guard Self.logsTopThree, let frozen = faces.frozenSatellites, let crown = faces.lastLayout?.crown,
              crown.heard == frozen.heard else { return }
        let primaries = frozen.ids
        let drawn = frozen.drawn(crown.seated).satellites.map { satellite in
            "\(MapSatellites.ways[satellite.way].name):\(satellite.id)" + (primaries.contains(satellite.id) ? "" : "*")
        }
        func way(_ axis: CGVector) -> String { MapSatellites.ways.first { $0.vector == axis }?.name ?? "?" }
        var line = "MAPFACES satellites heard=\(frozen.heard) drawn " + drawn.joined(separator: " ")
        if !crown.unseated.isEmpty {
            line += " unseated=" + crown.unseated.map { "\($0.id)(\(way($0.axis)):\($0.by ?? "-"))" }
                .joined(separator: ",")
        }
        if !crown.blocked.isEmpty {
            line += " blocked=" + crown.blocked.map { "\($0.id)(\(way($0.axis)))<\($0.by ?? "-")" }
                .joined(separator: ",")
        }
        guard line != crownLogged else { return }
        crownLogged = line
        print(line)
    }

    /// A crown as the lines print it: `EΔ25°:m44 NEΔ18°:m42 …`.
    private static func satellitesLine(_ crown: MapSatellites?) -> String {
        let names: [String] = crown?.satellites.map { satellite -> String in
            let off = Int((satellite.offAxis * 180 / .pi).rounded())
            return "\(MapSatellites.ways[satellite.way].name)Δ\(off)°:\(satellite.id)"
        } ?? []
        return names.joined(separator: " ")
    }
    #endif

    /// The faces a crown is frozen among: the faces laid, posts only
    /// (`snappedCandidates`' rule).
    private func satelliteCandidates() -> [MapSnappedPick.Candidate] {
        faces.laidFaces().filter { store.entry($0.id).map { $0.marker is MapAnnotation } ?? false }
    }

    /// The halo out while free; the focus first among the three, at once
    /// (a step's target grows while the camera glides); the heard face then.
    func snappedChanged() {
        #if DEBUG
        if Self.logsTopThree {
            print("MAPFACES snapped \(snappedIsFree ? "free" : "snapped") focus=\(snappedNav.focusedID ?? "-")")
        }
        #endif
        faces.setHaloSuppressed(snappedIsFree)
        // The viewer's step or the map freed: the three may change (#2803).
        topThreeLatch.inputChanged()
        #if DEBUG
        debugOverlay?.latchReset("a step, or the map freed")
        #endif
        if !snappedIsFree {
            let navigator = snappedNav
            let drawn = Set(snappedCandidates().map(\.id))
            let focus = snappedShownFocus(drawn: drawn)
            if let focus, focus != navigator.focusID { navigator.follow(focus) }
            if faces.setTopThree(MapSnappedOrder.three(focus: focus, ranked: faces.topIDs)) {
                accessibility.setNeedsRebuild()
            }
            // The new heard face's satellites, from the faces as they stand
            // (#2982): they grow with it.
            freezeSatellites(force: true)
        }
        // A step's drop of light was for this change only (#2922).
        faces.haloTravelsNext = false
        refreshHeardCover()
        onTopThreeChange?()
    }

    /// The face the focus shows on: the focused face if `drawn`; else the
    /// face a placement gave it to (#2794: the face hiding it stands for
    /// it); else none.
    func snappedShownFocus(drawn: Set<String>) -> String? {
        guard let id = snappedNav.focusID else { return nil }
        return MapSnappedFocus.shown(
            id, drawn: drawn,
            hider: faces.lastLayout?.groups.first { $0.value.contains(id) }?.key, first: faces.topIDs.first
        )
    }

    /// The viewer's own step (#2922): the halo's change it brings travels.
    func snappedUserStepped() {
        faces.haloTravelsNext = true
        onUsage?(.stepped)
        // A step of the viewer's own: the ghost thumb is never owed (#2940).
        teacher.stepped()
    }

    /// The step's glide: the camera carries on in the swipe's direction till
    /// the target sits on the focus spot; Mapbox's inertia gives way.
    func snappedGlide(to target: MapSnappedPick.Candidate) {
        // The new heard face stays where it stands; the others move (#2982).
        faces.pinFocus(target.id)
        let centre = MapSnappedCamera.centre(
            target: target.centre, spot: snappedFocusSpot, free: topThreeViewport,
            viewCentre: CGPoint(x: mapView.bounds.midX, y: mapView.bounds.midY), face: heardFaceHalves(of: target.id),
            tuning: snappedNav.tuning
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
        let glide = snappedNav.tuning.stepGlide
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
        let navigator = snappedNav
        let wanted = Set(ids)
        return MapSnappedSpeech.rotorOrder(
            from: navigator.focusedID, among: snappedCandidates().filter { wanted.contains($0.id) },
            seen: navigator.seen, tuning: navigator.tuning
        )
    }

    /// The rotor's step: focus and glide, then say where the post is from
    /// the one focused before — "2 km south".
    func snappedRotorStep(to id: String, label: String) {
        let before = snappedNav.focusedID.flatMap { store.entry($0)?.marker.coordinate }
        snappedNav.focusByRotor(id)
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
            // The short way round: a pan by hand crosses the antimeridian,
            // and an ease runs the raw longitude.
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

    // MARK: - The reach

    /// From the focused post (else the camera's centre), the swipe as a
    /// bearing, the view grown then the world (`MapSnappedReach.probes`).
    func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field? {
        guard snappedProbe != nil else { return nil }
        let focused = snappedNav.focusedID.flatMap { store.entry($0)?.marker.coordinate }
        let origin = Self.reachPoint(focused ?? map.cameraState.center)
        let region = self.region
        let tuning = snappedNav.tuning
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

    /// No other post on the whole map (#2923, revision 2): the map nudges
    /// that way and comes back — a small rubber band, without words. None under Reduce Motion (the
    /// haptic says it).
    func snappedRebound(_ direction: CGVector) {
        #if DEBUG
        if Self.logsTopThree { print("MAPFACES snapped rebound dir=\(Int(direction.dx)),\(Int(direction.dy))") }
        #endif
        onUsage?(.rebounded)
        let length = hypot(direction.dx, direction.dy)
        guard length > 0, !UIAccessibility.isReduceMotionEnabled else { return }
        let distance = snappedNav.tuning.reboundDistance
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
///
/// ⚠️ A STEP OR A SCRUB ALWAYS STARTS FROM A FIRST TOUCH (#2931, #2941): a
/// double tap's second touch is the quick zoom's, and the swipe and the
/// long press never begin on it.
final class MapSnappedGestureDelegate: NSObject, UIGestureRecognizerDelegate {
    /// Whether the touch down now is a double tap's second (the quick
    /// zoom's).
    var quickZoomClaims: @MainActor () -> Bool = { false }

    func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
        !quickZoomClaims()
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }
}
