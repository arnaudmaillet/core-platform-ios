@preconcurrency import MapboxMaps
import UIKit

// `-map-free-nav` (DEBUG, the owner 2026-12-17): the map navigated freely, to
// compare with snapped navigation (#2803). One finger pans with Mapbox's own
// pan, its inertia included, as two fingers do on the snapped map: no swipe,
// so no scrub, no step, no aim cue; and no satellites (`freezeSatellites`),
// so no crown and no keep-out round the heard face. Every move of the
// viewer's frees the map (`gestureManager(_:didBegin:)`, the double tap's
// and the edge zoom's too), and while it is free no face is heard: the heard
// one springs back to its true point at its plain size, its halo, tether and
// sound out (`MapFacesScene.placedTops`). `MapFreeNav.restDelay` after the
// rest the halo hops to the post nearest the focus spot, the camera staying
// put, and it grows again — #2923's "free for a moment", for good.
//
// ⚠️ AT ONCE BOTH WAYS (the owner's device check 2026-12-17: "the latency is
// horrible"; his recording: the face shrank ~0.4 s after the map moved, and
// grew ~1.8 s after it visibly stopped). Moving: the heard face goes neutral
// the frame the map is freed, on quick springs (`MapFacesScene+FreeNav`).
// Stopping: the rest no longer waits for Mapbox's inertia to end — the map
// is at rest once it LOOKS still (`MapFreeNavGlide`: the glide is stopped
// there), never for tiles or the map's idle; the hop then waits 0.12 s.
// `MAPFACES freeNav` lines time each edge.
//
// ⚠️ HEARD AT THE LIFT (the owner's device check 2026-12-17: "still a delay
// between the lift and the face growing" — his recording: ~0.5–0.95 s, the
// glide's tail then 0.12 s). A pan let go with a glide: the post that will
// rest nearest the focus spot is heard at once, its stop worked out from
// the release velocity (`MapFreeNavGlide.travel`), and grows and drifts
// while the map glides (`faces.freeArea` the free map as it will stand at
// rest). At rest, a post clearly nearer (`correctionMargin`) takes over. A
// finger landing on the glide (a catch) frees the map again; while it stays
// down nothing is heard, and its lift is the rest. In free navigation the
// focus spot is the free map's centre, marked by a reticle (`MapFacesScene
// .reticle`, under the faces).

/// The free map's tunables (DEBUG `-map-free-nav`).
enum MapFreeNav {
    /// How long the map rests before the post nearest the focus spot is
    /// heard again (the owner 2026-12-17: 0.4 s, 0.12 s, then "still a
    /// delay": a pan let go with no glide is still at once; the snapped map
    /// keeps `MapSnappedNavTuning.restDelay`). A move before it cancels it.
    /// A pan let go with a glide does not wait: heard at the lift.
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
}

extension MapboxCanvas {
    /// Sets the free map's gestures up, once, in place of the navigator's
    /// swipe and long press (`installSnappedNav`). The pan keeps Mapbox's
    /// one finger; the double tap stays (#2924). The halo hops back after
    /// `MapFreeNav.restDelay`, to the post nearest the focus spot, a zoom
    /// or not.
    func installFreeNav() {
        // A double tap's second touch is the quick zoom's (#2941): the pan
        // waits for it to fail, which a first touch does once slid 10 pt
        // (`MapQuickZoomRule.tapSlop`), about where a pan begins anyway.
        if let quick = edgeZoom?.quickRecognizer {
            mapView.gestures.panGestureRecognizer.require(toFail: quick)
        }
        installDoubleTapZoom()
        let navigator = snappedNav
        navigator.tuning.restDelay = MapFreeNav.restDelay
        navigator.tuning.stillRestDelay = MapFreeNav.restDelay
        navigator.tuning.zoomHopsToLargest = false
        mapView.gestures.options.panDecelerationFactor = MapFreeNav.glideDeceleration
        refreshFreeNavReticle()
        // Every camera change: the move's first, the glide's speed.
        map.onCameraChanged.observe { [weak self] change in
            self?.freeNavCameraChanged(change.cameraState)
        }.store(in: &cancelables)
    }

    /// A gesture of the viewer's begins: a glide it interrupts is over.
    func freeNavGestureBegan() {
        guard MapFlags.freeNav else { return }
        freeNavGlideOver()
    }

    /// A gesture of the viewer's ends: the pan's inertia, if it runs, is
    /// watched, and the post it will stop nearest is heard now.
    func freeNavGestureEnded(_ type: GestureType, willAnimate: Bool) {
        guard MapFlags.freeNav, type == .pan, willAnimate else { return }
        freeNavGlide.glideBegan()
        hearAtLift()
    }

    /// A finger lands on the map (`MapboxTouchDownRecognizer`, before
    /// Mapbox's catch stops the glide): a glide it catches frees the map —
    /// the face heard at the lift goes neutral again.
    func freeNavTouchedDown() {
        guard MapFlags.freeNav, freeNavGlide.isGliding, movers > 0 else { return }
        freeNavGlideOver()
        snappedNav.zoomGestureBegan()
    }

    /// The last finger lifted (`lastFingerLifted`, the map at rest): a free
    /// map held under it rests now.
    func freeNavFingerLifted() {
        guard MapFlags.freeNav, snappedIsFree else { return }
        snappedNav.mapRested()
    }

    /// The camera rests (`endMoving`, after the navigator's rest): the stop,
    /// if not seen already; a free map under a finger waits for its lift;
    /// the lift's pick checked.
    func freeNavRested() {
        guard MapFlags.freeNav else { return }
        if freeNavGlide.moveNoted, !freeNavGlide.stillNoted {
            MapFreeNavLog.still(freeNavGlide.isGliding ? "the glide's own end" : "at rest")
        }
        let lift = freeNavGlide.lift
        freeNavGlide.rested()
        faces.freeArea = topThreeViewport
        if snappedIsFree, fingerWatch.isDown {
            // Caught, or held still: nothing grows under the finger.
            snappedNav.mapMoved()
        } else if let id = lift?.id {
            correctLiftPick(id)
        }
    }

    /// The reticle at the focus spot (DEBUG `-map-free-nav`): the free map's
    /// centre, as the chrome stands now.
    func refreshFreeNavReticle() {
        guard MapFlags.freeNav else { return }
        faces.setReticle(snappedFocusSpot)
    }

    /// The pan let go and glides: the post nearest the focus spot where the
    /// glide will stop is heard now; the faces are laid for the map at rest.
    private func hearAtLift() {
        guard let pan = mapView.gestures.panGestureRecognizer as? UIPanGestureRecognizer else { return }
        let velocity = pan.velocity(in: pan.view)
        let fps = mapView.window?.windowScene?.screen.maximumFramesPerSecond ?? 60
        let glide = MapFreeNavGlide.travel(
            velocity: CGVector(dx: velocity.x, dy: velocity.y),
            factor: Double(mapView.gestures.options.panDecelerationFactor),
            frame: 1 / Double(min(max(fps, 30), 120))
        )
        let centre = map.cameraState.center
        let point = map.point(for: centre)
        // The heard face drifts toward the free map's centre as it will be.
        faces.freeArea = topThreeViewport.offsetBy(dx: -glide.dx, dy: -glide.dy)
        let id = snappedNav.hopBackAtLift(glide: glide)
        freeNavGlide.heardAtLift(id, glide: glide, centre: centre, point: point)
        MapFreeNavLog.liftProjected(id, glide: glide)
    }

    /// At rest after a lift's pick: another post clearly nearer the focus
    /// spot (`MapFreeNav.correctionMargin`) is heard instead.
    private func correctLiftPick(_ id: String) {
        guard !snappedIsFree, snappedNav.focusID == id else { return }
        let spot = snappedFocusSpot
        let candidates = snappedCandidates()
        func distance(_ id: String) -> CGFloat? {
            candidates.first { $0.id == id }.map { hypot($0.centre.x - spot.x, $0.centre.y - spot.y) }
        }
        guard let nearest = MapSnappedPick.nearest(to: spot, among: candidates, within: snappedComfortZone),
              nearest != id, let better = distance(nearest) else { return }
        let gain = (distance(id) ?? .infinity) - better
        guard gain > MapFreeNav.correctionMargin else { return }
        MapFreeNavLog.corrected(from: id, to: nearest, gain: gain)
        snappedNav.refocusAtRest(nearest)
    }

    /// The glide is over or caught: the faces laid for the map as it is.
    private func freeNavGlideOver() {
        if freeNavGlide.lift != nil { faces.freeArea = topThreeViewport }
        freeNavGlide.glideEnded()
    }

    /// Every camera change on the free map: the move's first, and the
    /// glide's speed.
    private func freeNavCameraChanged(_ state: CameraState) {
        guard movers > 0 else { return }
        if !freeNavGlide.moveNoted, snappedIsFree {
            freeNavGlide.moveNoted = true
            MapFreeNavLog.move()
        }
        if let lift = freeNavGlide.lift {
            // The free map as it will stand at rest, for a pass mid-glide.
            let remaining = lift.remaining(centreNow: map.point(for: lift.centre))
            faces.freeArea = topThreeViewport.offsetBy(dx: -remaining.dx, dy: -remaining.dy)
        }
        let moved = freeNavGlide.sampledCentre.map { centre -> CGFloat in
            let was = map.point(for: centre), now = map.point(for: state.center)
            return hypot(was.x - now.x, was.y - now.y)
        }
        guard freeNavGlide.looksStill(centre: state.center, moved: moved, at: CACurrentMediaTime()),
              !freeNavGlide.stillNoted else { return }
        freeNavGlide.stillNoted = true
        MapFreeNavLog.still(String(format: "under %.0f pt/s", MapFreeNav.stillSpeed))
        // Stopped out of the camera's event, on the next turn: its inertia
        // was the only move (`movers` 1), so the rest follows at once.
        Task { @MainActor [weak self] in
            guard let self, freeNavGlide.isGliding, movers == 1 else { return }
            mapView.camera.cancelAnimations()
        }
    }
}
