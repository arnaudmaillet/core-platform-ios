#if DEBUG
import CoreLocation
import LaunchArguments
import UIKit

/// The camera soak's count (#2725): what `-maps-soak-camera` opened, what
/// the hit test refused, and the faces gone from the frame.
struct FaceSoakTally {
    var opens = 0
    var refused = 0
    var offScreen = 0
    var heroMissing = 0
    /// Frames of the new camera drawn more than 4 s after it landed: the
    /// map caught up (after a jump round the world, say), it was not dead.
    var lateFrames = 0
    /// The zoom the soak started at, which the tilt and the pinch return to.
    var baseZoom: Double?
}

/// `-maps-soak <n> -maps-soak-camera` (#2725): every cycle first moves the
/// camera the way a long session does — a turn right and a turn left, past
/// 180° both ways, back to north, the zoom tilt (#2668) and back, the date
/// line crossed east and then west, a pinch with a turn — centred on the
/// marker it picked, then taps the face nearest the centre through the hit
/// test (`MapboxCanvas.debugTapCentralFace`). Each cycle prints the camera, whether the
/// hero has its take-off frame and how many VoiceOver items the faces give,
/// and the running count; every 25th cycle switches tabs and back first.
/// A refused tap logs its reason (`MAPFACES refused`) and the soak moves on.
extension MapsViewController {
    enum FaceSoakStep: String, CaseIterable {
        case turnRight, turnLeft, pastHalfRight, pastHalfLeft, north
        case tilt, untilt, dateLineEast, dateLineWest, pinch
    }

    /// Opens `marker` for soak cycle `cycle`: through the faces after a
    /// camera step with `-maps-soak-camera`, by selection otherwise.
    func soakOpen(_ marker: any MapMarker, cycle: Int) {
        guard LaunchArgument.mapsSoakCamera.isPassed(), let mapbox = canvas as? MapboxCanvas else {
            return canvas.selectMarker(marker)
        }
        if faceSoak.baseZoom == nil { faceSoak.baseZoom = mapbox.debugCamera.zoom }
        let step = FaceSoakStep.allCases[(cycle - 1) % FaceSoakStep.allCases.count]
        let move: @MainActor () -> Void = { [weak self] in
            self?.moveCamera(step, around: marker.coordinate, on: mapbox) {
                self?.tapWhenDrawn(marker, step: step, cycle: cycle, on: mapbox)
            }
        }
        guard cycle % 25 == 0, let tabs = tabBarController, let count = tabs.viewControllers?.count, count > 1 else {
            return move()
        }
        // A tab switch and back, as a session does now and then.
        let here = tabs.selectedIndex
        tabs.selectedIndex = (here + 1) % count
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            tabs.selectedIndex = here
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { move() }
        }
    }

    /// Lands `step` centred on `target`, in hops where a finger would pan.
    private func moveCamera(
        _ step: FaceSoakStep, around target: CLLocationCoordinate2D, on mapbox: MapboxCanvas,
        then done: @escaping @MainActor () -> Void
    ) {
        let now = mapbox.debugCamera
        let base = faceSoak.baseZoom ?? now.zoom
        var hops: [(lon: Double, zoom: Double, bearing: Double, pitch: Double)]
        switch step {
        case .turnRight: hops = [(target.longitude, base, 17, 0)]
        case .turnLeft: hops = [(target.longitude, base, -17, 0)]
        case .pastHalfRight: hops = [(target.longitude, base, 200, 0)]
        case .pastHalfLeft: hops = [(target.longitude, base, -200, 0)]
        case .north: hops = [(target.longitude, base, 0, 0)]
        case .tilt: hops = [(target.longitude, max(base, 14.5), now.bearing, 55)]
        case .untilt: hops = [(target.longitude, base, now.bearing, 0)]
        // Once round the world, a quarter at a time: the date line is
        // crossed once each way, and the camera may come back unwrapped.
        case .dateLineEast: hops = (1...4).map { (now.center.longitude + Double($0) * 90, base, 0, 0) }
        case .dateLineWest: hops = (1...4).map { (now.center.longitude - Double($0) * 90, base, 0, 0) }
        case .pinch: hops = [(target.longitude, base + 1.5, 40, 0), (target.longitude, base, 40, 0)]
        }
        // The last hop lands on the target, in whatever writing it reached.
        let landingLon = hops.last.map { target.longitude + (($0.lon - target.longitude) / 360).rounded() * 360 }
            ?? target.longitude
        mapbox.debugGesture(true)
        func run(_ index: Int) {
            guard index < hops.count else {
                mapbox.debugGesture(false)
                return done()
            }
            let hop = hops[index]
            let last = index == hops.count - 1
            let center = CLLocationCoordinate2D(
                latitude: last ? target.latitude : now.center.latitude, longitude: last ? landingLon : hop.lon
            )
            mapbox.debugSetCamera(center: center, zoom: hop.zoom, bearing: hop.bearing, pitch: hop.pitch)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { run(index + 1) }
        }
        run(0)
    }

    /// Taps the face nearest the centre once a frame of the new camera draws
    /// one, or after 10 s, when the tap says why it could not: a frame that
    /// never comes is the dead map's signature (#2725). The camera is
    /// centred on `marker`; the face there may be its group's (#2676).
    private func tapWhenDrawn(
        _ marker: any MapMarker, step: FaceSoakStep, cycle: Int, on mapbox: MapboxCanvas, waited: Double = 0
    ) {
        guard mapbox.debugCentralFace() != nil || waited >= 10 else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.tapWhenDrawn(marker, step: step, cycle: cycle, on: mapbox, waited: waited + 0.1)
            }
            return
        }
        let camera = mapbox.debugCamera
        if waited > 4, waited < 10 { faceSoak.lateFrames += 1 }
        let voiceOver = mapbox.facesAccessibilityItems().count
        let (result, hero) = mapbox.debugTapCentralFace()
        switch result {
        case .opened: faceSoak.opens += 1
        case .refused: faceSoak.refused += 1
        case .offScreen: faceSoak.offScreen += 1
        }
        if result == .opened, !hero { faceSoak.heroMissing += 1 }
        let tally = faceSoak
        print(String(
            format: "[soak] faces cycle %d step=%@ camera=(lat %.4f lon %.4f z %.2f b %.2f p %.1f) "
                + "hero=%@ a11y=%d waited=%.1fs -> %@ | opens=%d refused=%d offscreen=%d heroMissing=%d late=%d",
            cycle, step.rawValue, camera.center.latitude, camera.center.longitude, camera.zoom, camera.bearing,
            camera.pitch, hero ? "ok" : "none", voiceOver, waited, result.rawValue,
            tally.opens, tally.refused, tally.offScreen, tally.heroMissing, tally.lateFrames
        ))
        if soakCyclesRemaining == 0 {
            print("[soak] faces DONE opens=\(tally.opens) refused=\(tally.refused) offscreen=\(tally.offScreen)"
                  + " heroMissing=\(tally.heroMissing) late=\(tally.lateFrames)")
        }
        // Nothing opened: the gate never leaves idle, so the next cycle is ours to start.
        if result != .opened {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in self?.advanceSoakIfNeeded() }
        }
    }
}
#endif
