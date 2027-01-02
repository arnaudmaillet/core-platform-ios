import DesignSystem
import LaunchArguments
@preconcurrency import MapboxMaps
import UIKit

// Free navigation (#2996, the owner 2026-12-17; the map's only navigation
// since #3037, Debug and Release): one finger pans with Mapbox's own pan,
// its inertia included. Every move of the viewer's frees the map
// (`gestureManager(_:didBegin:)`, the double tap's and the edge zoom's too —
// but the edge zoom about the heard face keeps it heard, #3066), and while
// it is free no face is heard: the heard one springs back to its
// true point at its plain size, its halo, tether and sound out
// (`MapFacesScene.placedTops`). `MapFreeNav.restDelay` after the rest the
// halo comes back to the post in the viewfinder (#3067), the camera staying
// put, and it grows again (#2923's "free for a moment").
//
// ⚠️ AT ONCE BOTH WAYS (the owner's device check 2026-12-17: "the latency is
// horrible"; his recording: the face shrank ~0.4 s after the map moved, and
// grew ~1.8 s after it visibly stopped). Moving: the heard face goes neutral
// the frame the map is freed, on quick springs (`MapFacesScene+FreeNav`).
// Stopping: the rest no longer waits for Mapbox's inertia to end — the map
// is at rest once it LOOKS still (`MapFreeNavGlide`: the glide is stopped
// there), never for tiles or the map's idle; the hop then waits 0.05 s.
// `MAPFACES freeNav` lines time each edge.
//
// ⚠️ HEARD AT THE LIFT (the owner's device check 2026-12-17: "still a delay
// between the lift and the face growing" — his recording: ~0.5–0.95 s, the
// glide's tail then 0.12 s). A pan let go with a glide: the post that will
// rest in the viewfinder (#3067, `MapFocusViewfinder`) is heard at once, its
// stop worked out from the release velocity (`MapFreeNavGlide.travel`), and
// grows and drifts while the map glides (`faces.freeArea` the free map as it
// will stand at rest); none there, nothing is heard and the rest looks
// again. At rest, a post clearly nearer (`correctionMargin`) takes over, and
// a pick off the reticle is heard no more. A
// finger landing on the glide (a catch) frees the map again; while it stays
// down nothing is heard, and its lift is the rest. The focus spot is the
// free map's centre, marked by a reticle (`MapFacesScene.reticle`, under
// the faces).
//
// ⚠️ A FLING HEARS NOTHING AT ITS LIFT (#3065, the owner's device check
// 2026-12-21: after a very fast swipe "the heard annotation gets carried
// away a little and runs all over the screen"). A pan let go faster than
// `MapFreeNav.flingSpeed` glides a long way: heard at the lift, its face
// grew and drifted across the whole screen. So nothing is heard at a
// fling's lift — every face at its plain size, as under the finger — and
// once the map's own speed on the screen falls under
// `MapFreeNav.flingRehearSpeed`, the post the glide will rest on is heard
// from the travel it still has to run, and grows the short rest of the way.
// A gentle release keeps the lift's at-once hearing above, which the owner
// validated on 2026-12-17: the two speeds differ, so neither flickers.
//
// A GLIDE MAY CURVE ONTO A POST (#3213):
// at the lift, a post near the predicted stop takes the glide's end
// (`MapGlideSteering`), and is the one heard. None there, everything above
// as it is. A short, brisk swipe goes to the first post in its direction
// (#3235, `MapGlideRing`). The reticle leaves for the way to a post, and is
// back under it at the rest, or at once if a finger lands.

/// Free navigation's tunables.
enum MapFreeNav {
    /// How long the map rests before the post in the viewfinder is
    /// heard again (the owner 2026-12-17: 0.4 s, 0.12 s, then "still a
    /// delay": a pan let go with no glide is still at once). A move before
    /// it cancels it. A pan let go with a glide does not wait: heard at the
    /// lift.
    static let restDelay: TimeInterval = 0.05
    /// The pan's glide decays ×this a millisecond (`panDecelerationFactor`):
    /// about half Mapbox's (UIKit's normal scroll, 0.998), so the map lands
    /// sooner — between UIKit's normal and fast (0.99) scrolls.
    static let glideDeceleration: CGFloat = 0.996
    /// At rest, another post takes the lift's pick over only when it stands
    /// this much nearer the focus spot, in points: no flicker.
    static let correctionMargin: CGFloat = 12
    /// The map looks still under this speed of its centre on the screen, in
    /// points a second: a third of a point a frame, too slow to be seen.
    static let stillSpeed: Double = 20
    /// …measured on this many camera changes running.
    static let stillSamples = 2
    /// Camera changes closer than this are measured together.
    static let minSampleInterval: TimeInterval = 0.004
    /// The heard face's springs back to its plain size and true point as the
    /// map is freed — not the faces' 0.4 s (`MapFaceSpringConfig.response`).
    static let unhearResponse: TimeInterval = 0.15
    /// How long after the map is freed the faces still spring at
    /// `unhearResponse`: the neutral pass lands within it.
    static let unhearWindow: TimeInterval = 0.25
    /// A pan let go faster than this, in points a second, is a fling
    /// (#3065): nothing is heard at its lift. Its glide runs about a quarter
    /// of it in points (`glideDeceleration`): 1,500 pt/s carries the map
    /// ~370 pt, over 40 % of a phone's free map, where the face heard at
    /// the lift was seen running across it. DEBUG: `-map-fling-speed`.
    static let flingSpeed = tuned(LaunchArgument.mapFlingSpeed, shipped: 1500)
    /// A fling's post is heard once the map's speed on the screen falls
    /// under this, in points a second: the ~125 pt its glide still runs.
    /// Below `flingSpeed` (hysteresis). DEBUG: `-map-fling-rehear-speed`.
    static let flingRehearSpeed = min(tuned(LaunchArgument.mapFlingRehearSpeed, shipped: 500), flingSpeed)

    /// `shipped`, or in DEBUG `argument`'s value until the owner fixes it.
    static func tuned(_ argument: LaunchArgument, shipped: Double) -> Double {
        #if DEBUG
        return argument.doubleValue() ?? shipped
        #else
        return shipped
        #endif
    }
}

extension MapboxCanvas {
    /// Sets free navigation up, once (`init`, after the edge zoom). The pan
    /// keeps Mapbox's one finger; the double tap stays (#2924). The halo
    /// comes back after `MapFreeNav.restDelay`, to the post in the
    /// viewfinder, a zoom or not.
    func installFreeNav() {
        // A double tap's second touch is the quick zoom's (#2941): the pan
        // waits for it to fail, which a first touch does once slid 10 pt
        // (`MapQuickZoomRule.tapSlop`), about where a pan begins anyway.
        if let quick = edgeZoom?.quickRecognizer {
            mapView.gestures.panGestureRecognizer.require(toFail: quick)
        }
        installDoubleTapZoom()
        mapView.gestures.options.panDecelerationFactor = MapFreeNav.glideDeceleration
        glideSteering.host = self
        northReturn.host = self
        faces.glideChoice = { [weak self] in self?.glideSteering.chosen }
        livePreview.onLook = { [weak self] speed in self?.focusNav.looked(speed) }
        refreshFreeNavReticle()
        // The reticle's ring has become the heard face's halo (#3073): one
        // light tap — never under a finger (a long press hearing its face).
        faces.onReticleHandedOver = { [weak self] in
            guard self?.fingerWatch.isDown != true else { return }
            Haptics.play(.step)
        }
        // Every camera change: the move's first, the glide's speed.
        map.onCameraChanged.observe { [weak self] change in
            self?.freeNavCameraChanged(change.cameraState)
        }.store(in: &cancelables)
    }

    /// A gesture of the viewer's begins: a glide it interrupts is over.
    func freeNavGestureBegan(_ type: GestureType) {
        freeNavGlideOver()
        // One finger pans (#3249): an open preview stays, and looks follow.
        guard type != .pan || !takeMapUnderFinger() else { return }
        livePreviewOver()
        focusNav.viewerMoved()
    }

    /// A finger has the map (#3249): the looks run, the heard face floats
    /// over its neighbours. False with the flag off.
    private func takeMapUnderFinger() -> Bool {
        guard fingerWatch.fingers < 2, livePreview.begin() else { return false }
        faces.heardFloats = true
        return true
    }

    /// The finger lifted, or another gesture has the map: the heard face
    /// drifts again, its neighbours make room.
    func livePreviewOver() {
        faces.heardFloats = false
        livePreview.end()
    }

    /// A gesture of the viewer's ends: the pan's inertia, if it runs, is
    /// watched, and the post it will stop on is heard now.
    func freeNavGestureEnded(_ type: GestureType, willAnimate: Bool) {
        livePreviewOver()
        guard type == .pan, willAnimate else { return }
        freeNavGlide.glideBegan()
        hearAtLift()
    }

    /// A finger lands on the map (`MapboxTouchDownRecognizer`, before
    /// Mapbox's catch stops the glide): a glide it catches frees the map —
    /// the face heard at the lift goes neutral again.
    func freeNavTouchedDown() {
        guard freeNavGlide.isGliding, movers > 0 else { return }
        freeNavGlideOver()
        if !takeMapUnderFinger() { focusNav.viewerMoved() }
        glideSteering.caught()
    }

    /// The last finger lifted (`lastFingerLifted`, the map at rest): a free
    /// map held under it rests now.
    func freeNavFingerLifted() {
        if livePreview.takeRestLook(), !focusIsFree { focusNav.checkAtRest() }
        guard focusIsFree else { return }
        focusNav.mapRested()
    }

    /// The camera rests (`endMoving`, after the navigator's rest): the stop,
    /// if not seen already; a free map under a finger waits for its lift;
    /// the lift's pick checked.
    func freeNavRested() {
        if freeNavGlide.moveNoted, !freeNavGlide.stillNoted {
            MapFreeNavLog.still(freeNavGlide.isGliding ? "the glide's own end" : "at rest")
        }
        let lift = freeNavGlide.lift, looksOnce = livePreview.takeRestLook()
        freeNavGlide.rested()
        faces.freeArea = topThreeViewport
        if focusIsFree, fingerWatch.isDown {
            // Caught, or held still: nothing grows under the finger.
            focusNav.mapMoved()
        } else if !restedOnSteeredFace() {
            if let id = lift?.id {
                correctLiftPick(id)
            } else if looksOnce, !focusIsFree {
                // Let go with no glide, a preview open (#3249).
                focusNav.checkAtRest()
            }
        }
        faces.setReticleAway(false, after: focusIsFree ? 0 : MapReticleFade.settling)
    }

    /// The reticle at the focus spot: the free map's centre, as the chrome
    /// stands now.
    func refreshFreeNavReticle() {
        faces.setReticle(focusSpot)
    }

    /// The pan let go and glides: the post in the viewfinder where the
    /// glide will stop is heard now — a fling's once its glide has slowed
    /// (#3065); the faces are laid for the map at rest.
    private func hearAtLift() {
        guard let pan = mapView.gestures.panGestureRecognizer as? UIPanGestureRecognizer else { return }
        let released = pan.velocity(in: pan.view)
        let velocity = CGVector(dx: released.x, dy: released.y)
        // Let go faster than a preview bears (#3249): it closes here, and the
        // glide's own rules hear the next one.
        if livePreview.owesRestLook, Double(hypot(velocity.dx, velocity.dy)) > MapFreeNav.liveCloseSpeed {
            focusNav.viewerMoved()
        }
        let fps = mapView.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        let release = MapGlideRelease(
            velocity: velocity, finger: pan.location(in: pan.view),
            factor: Double(mapView.gestures.options.panDecelerationFactor),
            frame: 1 / Double(min(max(fps, 30), 120)), time: CACurrentMediaTime()
        )
        if let steered = glideSteering.released(release) {
            steer(along: steered, hears: !MapFreeNavGlide.isFling(velocity))
            glideSteering.run(steered)
            return
        }
        let glide = MapFreeNavGlide.travel(velocity: velocity, factor: release.factor, frame: release.frame)
        let centre = map.cameraState.center
        let point = map.point(for: centre)
        // The heard face drifts toward the free map's centre as it will be.
        faces.freeArea = topThreeViewport.offsetBy(dx: -glide.dx, dy: -glide.dy)
        // Not decided yet (#3213), or the map still turns back to north
        // (#3275): nothing heard till it is, as a fling — never one post, then
        // a glide onto another.
        guard !MapFreeNavGlide.isFling(velocity), !glideSteering.isUndecided, !northReturn.isRunning else {
            if livePreview.owesRestLook { focusNav.keepThroughUndecidedLift(glide: glide) }
            freeNavGlide.flung(glide: glide, centre: centre, point: point)
            MapFreeNavLog.flung(velocity: velocity, glide: glide)
            return
        }
        let id = heardWhereItStops(glide)
        freeNavGlide.heardAtLift(id, glide: glide, centre: centre, point: point)
        MapFreeNavLog.liftProjected(id, glide: glide)
    }

    /// The post heard where the glide will stop; one left open by the finger
    /// (#3249) may keep its place.
    private func heardWhereItStops(_ glide: CGVector) -> String? {
        livePreview.owesRestLook ? focusNav.carryThroughLift(glide: glide) : focusNav.hopBackAtLift(glide: glide)
    }

    /// The glide its lift could not decide (#3213), if it can be now: onto its
    /// post on the next turn, out of the camera's own event.
    private func decideLate() {
        guard let late = glideSteering.lateDecision(at: CACurrentMediaTime()) else { return }
        steer(along: late, hears: late.arc.speed < MapFreeNav.flingRehearSpeed)
        glideSteering.runNext(late) { [weak self] in self?.freeNavGlide.isGliding == true && self?.movers == 1 }
    }

    /// A fling's glide slowed under `MapFreeNav.flingRehearSpeed` (#3065):
    /// the post in the viewfinder where it will stop is heard now, from the
    /// travel it still has to run.
    private func hearAsTheFlingSlows() {
        guard let lift = freeNavGlide.lift else { return }
        let steered = glideSteering.running
        let remaining = remainingGlide(lift)
        faces.freeArea = topThreeViewport.offsetBy(dx: -remaining.dx, dy: -remaining.dy)
        // A fling already curved onto its post hears that one.
        let id = steered.map { hearSteered($0) } ?? heardWhereItStops(remaining)
        freeNavGlide.heardOnSlowdown(id)
        MapFreeNavLog.slowed(id, speed: freeNavGlide.speed ?? 0, remaining: remaining)
    }

    /// At rest after a lift's pick: the viewfinder looked at again (#3067)
    /// — another post clearly nearer the focus spot
    /// (`MapFreeNav.correctionMargin`) is heard instead, and the pick off
    /// the reticle by more than the keep margin leaves nothing heard.
    private func correctLiftPick(_ id: String) {
        guard !focusIsFree, focusNav.focusID == id else { return }
        focusNav.checkAtRest()
        guard focusNav.focusID != id else { return }
        MapFreeNavLog.corrected(from: id, to: focusNav.focusID)
    }

    /// The app moves the map while it still glides (#3278): the glide is over.
    /// ⚠️ Left watched, the soft start of a travel looked like the glide
    /// standing still, and the travel was stopped where it was.
    func freeNavGlideGivesWay() {
        guard freeNavGlide.isGliding else { return }
        freeNavGlideOver()
    }

    /// The glide is over or caught: the faces laid for the map as it is.
    private func freeNavGlideOver() {
        faces.setReticleAway(false)
        if freeNavGlide.lift != nil { faces.freeArea = topThreeViewport }
        freeNavGlide.glideEnded()
    }

    /// Every camera change: the move's first, and the glide's speed.
    private func freeNavCameraChanged(_ state: CameraState) {
        guard movers > 0 else { return }
        noteLiveMove(to: state.center)
        if !freeNavGlide.moveNoted, focusIsFree {
            freeNavGlide.moveNoted = true
            MapFreeNavLog.move()
        }
        if let lift = freeNavGlide.lift {
            // The free map as it will stand at rest, for a pass mid-glide.
            let remaining = remainingGlide(lift)
            faces.freeArea = topThreeViewport.offsetBy(dx: -remaining.dx, dy: -remaining.dy)
        }
        let moved = freeNavGlide.sampledCentre.map { centre -> CGFloat in
            let was = map.point(for: centre), now = map.point(for: state.center)
            return hypot(was.x - now.x, was.y - now.y)
        }
        let still = freeNavGlide.looksStill(centre: state.center, moved: moved, at: CACurrentMediaTime())
        if glideSteering.isUndecided { decideLate() }
        if !glideSteering.isUndecided, !northReturn.isRunning, freeNavGlide.slowedForHearing() { hearAsTheFlingSlows() }
        guard still, !freeNavGlide.stillNoted else { return }
        freeNavGlide.stillNoted = true
        MapFreeNavLog.still(String(format: "under %.0f pt/s", MapFreeNav.stillSpeed))
        // Stopped out of the camera's event, on the next turn: its inertia
        // was the only move (`movers` 1), so the rest follows at once.
        Task { @MainActor [weak self] in
            guard let self, freeNavGlide.isGliding, movers == 1 else { return }
            mapView.camera.cancelAnimations()
        }
    }

    /// The map's way on the screen since the last change, for the looks.
    private func noteLiveMove(to centre: CLLocationCoordinate2D) {
        defer { liveCentre = livePreview.isLooking ? centre : nil }
        guard livePreview.isLooking, let last = liveCentre else { return }
        let was = map.point(for: last), now = map.point(for: centre)
        livePreview.moved(Double(hypot(was.x - now.x, was.y - now.y)))
    }
}
