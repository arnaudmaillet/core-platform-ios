import DesignSystem
import QuartzCore
import UIKit

/// What the navigator asks of the map (#2803): the faces a step may land on,
/// where the focus sits, and the moves. `MapboxCanvas` in the app, a fake in
/// tests.
@MainActor
protocol MapSnappedNavHost: AnyObject {
    /// The post faces drawn now, where they are on the screen.
    func snappedCandidates() -> [MapSnappedPick.Candidate]
    /// The posts the map holds off the screen, where they would be.
    func snappedOffscreenCandidates() -> [MapSnappedPick.Candidate]
    /// The screen's longer side: the off-screen reach's unit.
    var snappedViewSide: CGFloat { get }
    /// Where the focused post sits: the upper middle of the free map.
    var snappedFocusSpot: CGPoint { get }
    /// The face focused when nothing was chosen: the largest of the three.
    var snappedDefaultFocus: String? { get }
    /// The camera's zoom now.
    var snappedZoom: Double { get }
    /// The mode or the focus changed: the halo, the three's order and the
    /// heard face follow.
    func snappedChanged()
    /// A step to `target`: the camera holds still if it lands in the comfort
    /// zone, else re-centres it on the focus spot (`MapSnappedCamera`).
    func snappedGlide(to target: MapSnappedPick.Candidate)
    /// Nothing that way within reach (`MapSnappedReach`): where the reach
    /// starts and the regions it asks for; nil, no reach (a rebound).
    func snappedReachField(_ direction: CGVector) -> MapSnappedReach.Field?
    /// The posts in `viewport`, asked aside: nothing changes on the map.
    func snappedFetch(_ viewport: MapViewport, done: @escaping @MainActor ([MapSnappedReach.Post]) -> Void)
    /// Whether `post` stands on the screen now: a reach goes beyond.
    func snappedIsOnScreen(_ post: MapSnappedReach.Post) -> Bool
    /// The face drawn for `post` now, if any.
    func snappedFaceID(of post: MapSnappedReach.Post) -> String?
    /// Where `post` stands on the screen, nil when it is not on it.
    func snappedScreenPoint(of post: MapSnappedReach.Post) -> CGPoint?
    /// The reach's move: the camera backs out and glides in one ease till
    /// `target` is in view with `origin`, never closer in.
    func snappedFly(to target: MapSnappedReach.Post, from origin: MapSnappedReach.Point, bearing: Double)
    /// Nothing that way on the whole map: the map nudges `direction` and back.
    func snappedRebound(_ direction: CGVector)
    /// The halo leans by `offset` while a swipe is read (zero: upright).
    func snappedLean(_ offset: CGVector)
    /// What the swipe aims at while the finger is down (#2832), from the
    /// focused face at `origin`: the target wears a quiet pre-halo and a
    /// dotted bridge runs to it (#2906), or — off the screen, or the reach —
    /// a short arc of the edge light points to it, the bridge to the arc.
    /// Nil: nothing.
    func snappedAim(_ aim: MapSnappedAim.Aim?, from origin: CGPoint?)
    /// A free pan driven by hand (a long press then a drag, or one finger
    /// where no face is drawn): begins, moves the map by `delta`, ends with
    /// the finger's `velocity` (an inertia).
    func snappedPanBegan()
    func snappedPan(by delta: CGVector)
    func snappedPanEnded(velocity: CGVector)
    /// The lasting free mode turned on or off (#2809), from a double tap at
    /// `point` (nil: from VoiceOver's action or the pill): the ripple, the
    /// edge light, the announcement. Turned off, `landing` is the face the
    /// halo goes back to, where the ripple closes in from the edges.
    func snappedFreeLockChanged(_ isOn: Bool, at point: CGPoint?, landing: MapSnappedPick.Candidate?)
    /// The focus about to change is the viewer's own step (a swipe, the
    /// rotor, a reach's landing): the halo's drop of light may run (#2922).
    func snappedUserStepped()
    /// The swipe scrubs the step (#2931, the MVP): the face it grows and
    /// how far along; nil, nothing — the faces rewind. In place of
    /// `snappedAim`'s pre-halo and bridge.
    func snappedScrub(_ scrub: MapSnappedScrub?)
    /// The scrubbing finger lifted: the step goes on from where the faces
    /// are (`commits`), else they rewind.
    func snappedScrubEnded(commits: Bool)
    /// The step keeps the viewer's zoom (#2923, revision 2, the MVP): a
    /// face's post; how the camera would go to a post, the flick going
    /// `direction` (`MapStepMove`, a bell only if `allowsBell`); the step
    /// onto a face drawn now (a pan, or the map stays), or onto a post (any
    /// move, the halo landing at the rest).
    func snappedPost(ofFace id: String) -> MapSnappedReach.Post?
    func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove
    func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove)
    func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove)
}

extension MapSnappedNavHost {
    func snappedUserStepped() {}
    func snappedScrub(_ scrub: MapSnappedScrub?) {}
    func snappedScrubEnded(commits: Bool) {}
    func snappedPost(ofFace id: String) -> MapSnappedReach.Post? { nil }
    func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove {
        .pan(duration: MapStepMoveTuning.standard.panDurations.lowerBound)
    }
    func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove) { snappedGlide(to: target) }
    func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove) {}
    /// The comfort zone, in the view's points (#2923): nil, none.
    var snappedComfortZone: CGRect? { nil }
}

/// Snapped navigation's live half (#2803, the owner 2026-12-08: no delay for
/// either gesture). One finger steps, two fingers pan freely:
///
/// - **One finger** never drags the map: a swipe is a step at its release
///   (the halo leans while it is read). Where no face is drawn — the widest
///   globe — one finger pans as today.
/// - **Two fingers** (Mapbox's pinch, which pans as it zooms), the quick zoom,
///   the edge zoom, and **a long press then a drag** (`.held`) are free: the
///   halo goes out and the sound with it, and snapped comes back once the map
///   has rested a moment.
///
/// Holding one finger's pan back until it could be told from a step cost
/// every free drag a delay, however short; two gestures from the first touch
/// cost none (Google's cooperative gestures on embedded maps).
@MainActor
final class MapSnappedNavigator: NSObject {
    private unowned let host: any MapSnappedNavHost
    var tuning = MapSnappedNavTuning.launch()
    private(set) var mode = MapSnappedNavMode()
    /// The post focused by choice (its face); nil: the largest face, as today.
    private(set) var focusID: String?
    /// The posts focused this session: a step prefers the others.
    private(set) var seen: Set<String> = []
    /// The zoom when the map went free: a zoom since puts the focus back on
    /// the largest face, as on arriving.
    private var zoomAtFree: Double?
    private var dwellToken = 0
    /// The one-finger pan drives the map by hand (no face drawn).
    private var pansByHand = false
    /// A second finger joined the swipe: it is the pinch's, not a step.
    private var swipeAbandoned = false
    /// The long press's drag: its last point and time, for the inertia.
    private var pressPoint: CGPoint?
    private var pressVelocity = CGVector.zero
    private var pressTime: TimeInterval = 0
    /// The reach under way: a newer gesture drops its answers.
    private var reachToken = 0
    /// The post a reach flies to, till it is focused: as soon as its face
    /// is drawn, mid-flight, else at the camera's rest.
    private(set) var landing: MapSnappedReach.Post?
    /// The reach's post till the camera rests, its face focused or not.
    private var flight: MapSnappedReach.Post?
    /// Whether a reach's camera is under way (till its rest).
    var isFlying: Bool { flight != nil }
    /// The face a reach landed on mid-flight, till the camera's rest: the
    /// halo lands on it from nowhere (no drop from the old face) and, if
    /// it is not drawn yet, waits on it and rides its entrance.
    private(set) var arrivingID: String?
    /// The face an edge zoom zooms about, from its start to its rest (#2808):
    /// the post stays put under the zoom and keeps the halo.
    private(set) var zoomAnchorID: String?
    /// How far the edge zoom has centred that post, 0 to 1
    /// (`MapSnappedCamera.centringProgress`).
    var zoomCentring = 0.0
    /// The lasting free mode (#2809): a double tap on the map's ground turns
    /// it on, the next one off. One finger pans as a classic map; nothing
    /// snaps back at rest.
    private(set) var isFreeLocked = false
    /// The swipe's target shown while the finger is down (#2832,
    /// `-map-swipe-target`); the bow — a longer swipe aims farther, one
    /// candidate per detent (`-map-swipe-draw`); a tick at each change of
    /// target (`-map-swipe-target-tick`, always on with the bow).
    var aimsLive = MapFlags.swipeTarget()
    var drawsBow = MapFlags.swipeDraw()
    var ticksAim = MapFlags.swipeTargetTick()
    var aimTuning = MapSnappedAimTuning.standard
    /// What the swipe aims at now, as a key (target and detent), to tick on
    /// a change; nil, nothing aimed.
    private var aimKey: String?
    /// The session's steps, like a browser's Back and Forward (#2924, the
    /// MVP): a flick against the last step's way goes back with the same
    /// move backwards, one the next step's way forward again.
    private(set) var trail = MapStepTrail()
    private var aiming: Bool { aimsLive || drawsBow }
    /// The swipe scrubs the step (#2931, the MVP): the faces follow the
    /// finger instead of the pre-halo and the bridge (#2906, kept with the
    /// flag off). The face it grows, held by the aim's hysteresis, and the
    /// threshold's tick.
    var scrubs = MapFlags.mvp
    private(set) var scrubTarget: MapSnappedPick.Candidate?
    private var scrubDetent = 0
    private var aimLatch = MapAimLatch()
    private var arming = MapScrubArming()

    /// The clock, the haptics and the scheduler: injected by the tests.
    var now: () -> TimeInterval = { CACurrentMediaTime() }
    var playHaptic: (Haptic) -> Void = { Haptics.play($0) }
    var after: (TimeInterval, @escaping @MainActor () -> Void) -> Void = { delay, body in
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { body() } }
    }

    init(host: any MapSnappedNavHost) {
        self.host = host
    }

    /// The focused face: chosen, else the largest.
    var focusedID: String? { focusID ?? host.snappedDefaultFocus }

    // MARK: - One finger

    /// The one-finger swipe (`maximumNumberOfTouches` 1).
    @objc func swipeMoved(_ recognizer: UIPanGestureRecognizer) {
        let view = recognizer.view
        switch recognizer.state {
        case .began:
            // A long press's drag is the press's: no step at its release.
            swipeAbandoned = pressPoint != nil
            pansByHand = !swipeAbandoned && (isFreeLocked || host.snappedCandidates().isEmpty)
            if pansByHand {
                goFree()
                trail.viewerMovedMap()
                host.snappedPanBegan()
                recognizer.setTranslation(.zero, in: view)
            }
        case .changed:
            let translation = recognizer.translation(in: view)
            if pansByHand {
                host.snappedPan(by: CGVector(dx: translation.x, dy: translation.y))
                recognizer.setTranslation(.zero, in: view)
            } else if recognizer.numberOfTouches > 1 || swipeAbandoned || pressPoint != nil {
                swipeAbandoned = true
                host.snappedLean(.zero)
                clearAim()
            } else if aiming, !mode.isFree {
                let velocity = recognizer.velocity(in: view)
                showAim(translation: translation, speed: Self.length(velocity))
            } else {
                host.snappedLean(lean(forTranslation: translation))
            }
        case .ended:
            let velocity = recognizer.velocity(in: view)
            if pansByHand {
                host.snappedLean(.zero)
                clearAim()
                pansByHand = false
                host.snappedPanEnded(velocity: CGVector(dx: velocity.x, dy: velocity.y))
                mode.freeReleased(at: now(), speed: Self.length(velocity), tuning: tuning)
                return
            }
            let translation = recognizer.translation(in: view)
            fingerLifted(translation: CGVector(dx: translation.x, dy: translation.y), speed: Self.length(velocity))
        case .cancelled, .failed:
            host.snappedLean(.zero)
            clearAim()
            if pansByHand {
                pansByHand = false
                host.snappedPanEnded(velocity: .zero)
                mode.freeReleased(at: now(), speed: 0, tuning: tuning)
            }
        default:
            break
        }
    }

    /// The swiping finger lifts: the lean and the aim go, and the step runs
    /// unless the swipe was given up. The aim goes first: its pre-halo
    /// fades, and the step's halo takes it over (#2906).
    func fingerLifted(translation: CGVector, speed: CGFloat) {
        host.snappedLean(.zero)
        if scrubs, aiming { return scrubLifted(translation: translation, speed: speed) }
        clearAim()
        guard !swipeAbandoned, pressPoint == nil else { return }
        released(translation: translation, speed: speed)
    }

    /// A released swipe: a step if quick or long enough; a free map snaps
    /// back first, on the post nearest the spot, and steps from it.
    func released(translation: CGVector, speed: CGFloat) {
        guard MapSwipeClassifier.isStep(
            distance: hypot(translation.dx, translation.dy), speed: speed, tuning: tuning
        ) else { return }
        if mode.isFree {
            mode.snappedBack()
            zoomAtFree = nil
            landing = nil
            flight = nil
            arrivingID = nil
            focusID = MapSnappedPick.nearest(
                to: host.snappedFocusSpot, among: host.snappedCandidates(), within: comfortZone
            )
        }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: translation)
        // The trail first (#2924): back, or forward again.
        if retraceIfAsked(direction) { return }
        // The bow (#2832): the candidate its detent holds, as it showed.
        guard drawsBow, let aim = aim(translation: translation, speed: speed) else { return step(direction) }
        stepped()
        land(aim.target, direction: aim.direction)
    }

    // MARK: - The aim (#2832)

    /// What a swipe of `translation` at `speed` aims at now, from the
    /// focused face: the release's own rule (`MapSnappedAim.aim`).
    func aim(translation: CGVector, speed: CGFloat, scrubbing: Bool = false) -> MapSnappedAim.Aim? {
        let candidates = host.snappedCandidates()
        let distance = hypot(translation.dx, translation.dy)
        // The trail shows as it lands (#2924) — from the scrub's start: its
        // face, on the screen or just off it; farther, nothing grows and the
        // release retraces it all the same.
        if scrubbing
            ? distance >= MapStepScrub.start
            : MapSwipeClassifier.isStep(distance: distance, speed: speed, tuning: tuning) {
            let direction = MapSwipeClassifier.stepDirection(forTranslation: translation)
            if let retrace = retrace(direction) {
                guard let face = retrace.target.face,
                      let target = (candidates + host.snappedOffscreenCandidates()).first(where: { $0.id == face })
                else { return nil }
                let onScreen = candidates.contains { $0.id == face }
                return MapSnappedAim.Aim(target: target, direction: direction, detent: 0, onScreen: onScreen)
            }
        }
        let focused = focusedID
        let swipe = MapSnappedAim.Swipe(
            translation: translation, speed: speed, origin: aimOrigin(candidates), onScreen: candidates,
            offScreen: { self.host.snappedOffscreenCandidates() }, reach: tuning.offscreenReach * host.snappedViewSide,
            focused: focused, seen: seen, draws: drawsBow, scrubs: scrubbing
        )
        return MapSnappedAim.aim(swipe, tuning: tuning, aimTuning: aimTuning)
    }

    /// Where a step starts: the focused face, else the focus spot.
    private func aimOrigin(_ candidates: [MapSnappedPick.Candidate]) -> CGPoint {
        let focused = focusedID
        return candidates.first { $0.id == focused }?.centre ?? host.snappedFocusSpot
    }

    /// The aim while the finger is down: the target wears its pre-halo and
    /// the bridge runs to it (or to the edge's arc pointing to it), and a
    /// change of target ticks when asked. ⚠️ NO LEAN ONCE IT AIMS (#2906,
    /// the owner 2026-12-13: the bridge says it better, one effect fewer):
    /// the halo stands upright. Below a step, no target: the lean with the
    /// finger, as before.
    func showAim(translation: CGPoint, speed: CGFloat) {
        if scrubs { return scrub(translation: CGVector(dx: translation.x, dy: translation.y), speed: speed) }
        let aim = aim(translation: CGVector(dx: translation.x, dy: translation.y), speed: speed)
        host.snappedAim(aim, from: aimOrigin(host.snappedCandidates()))
        host.snappedLean(aim == nil ? lean(forTranslation: translation) : .zero)
        let key = aim.map { "\($0.target?.id ?? "reach")#\($0.detent)" }
        if let key, key != aimKey, drawsBow || ticksAim { playHaptic(.tick) }
        aimKey = key
    }

    /// Nothing aimed any more: the pre-halo, the bridge and the arc fade —
    /// or, scrubbing, the faces rewind.
    private func clearAim() {
        guard aiming else { return }
        aimKey = nil
        guard scrubs else { return host.snappedAim(nil, from: nil) }
        let wasScrubbing = scrubTarget != nil
        resetScrub()
        if wasScrubbing { host.snappedScrubEnded(commits: false) }
    }

    // MARK: - The scrub (#2931)

    /// The swipe scrubs the step (the MVP): the face it aims at grows with
    /// the slide toward the reach, the heard face shrinks, and crossing
    /// it ticks once. The aim switches faces only past the hysteresis (or at
    /// a detent of the bow); no lean, no pre-halo, no bridge.
    private func scrub(translation: CGVector, speed: CGFloat) {
        host.snappedLean(.zero)
        let candidates = host.snappedCandidates()
        let origin = aimOrigin(candidates)
        let aim = aim(translation: translation, speed: speed, scrubbing: true)
        let distance = hypot(translation.dx, translation.dy)
        if arming.update(MapStepScrub.progress(distance: distance)) { playHaptic(.armed) }
        let progress = MapStepScrub.shownProgress(distance: distance)
        guard let aim, let best = aim.target else {
            resetScrub(keepingArming: true)
            return host.snappedScrub(nil)
        }
        let latched = scrubTarget.flatMap { held in
            (candidates + host.snappedOffscreenCandidates()).first { $0.id == held.id }
        }
        let holds = latched.map { held in
            let way = CGVector(dx: held.centre.x - origin.x, dy: held.centre.y - origin.y)
            return MapStepScrub.angle(way, aim.direction) <= (tuning.cones.last ?? 70)
        } ?? false
        let id = aimLatch.update(
            best: best.id, direction: aim.direction, latchedHolds: holds, forced: aim.detent != scrubDetent
        )
        scrubDetent = aim.detent
        let target = id == best.id ? best : latched ?? best
        let key = "\(target.id)#\(aim.detent)"
        if key != aimKey, drawsBow || ticksAim { playHaptic(.tick) }
        aimKey = key
        scrubTarget = target
        host.snappedScrub(MapSnappedScrub(
            target: target, onScreen: candidates.contains { $0.id == target.id }, progress: progress, origin: origin
        ))
    }

    /// The scrubbing finger lifts: past the reach, or projected past it
    /// with its speed (`MapStepScrub.commits`), the step lands on the face
    /// it grew — what showed is what lands — from where the faces are; else
    /// they rewind. A flick too quick to have shown a face steps as before
    /// (`isStep`).
    private func scrubLifted(translation: CGVector, speed: CGFloat) {
        let target = scrubTarget
        let shown = target != nil
        resetScrub()
        aimKey = nil
        let distance = hypot(translation.dx, translation.dy)
        // A face shown: the reach, or the release projected past it (iOS's
        // rule); none shown yet, a quick flick steps as before.
        let commits = !swipeAbandoned && pressPoint == nil && (shown
            ? MapStepScrub.commits(distance: distance, speed: speed)
            : MapSwipeClassifier.isStep(distance: distance, speed: speed, tuning: tuning))
        if shown { host.snappedScrubEnded(commits: commits) }
        guard commits else { return }
        guard let target, !mode.isFree else { return released(translation: translation, speed: speed) }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: translation)
        // The trail's face grew (#2924): back, or forward again.
        if retraceIfAsked(direction) { return }
        stepped()
        land(target, direction: direction)
    }

    private func resetScrub(keepingArming: Bool = false) {
        scrubTarget = nil
        scrubDetent = 0
        aimLatch.reset()
        if !keepingArming { arming = MapScrubArming() }
    }

    // MARK: - Free

    /// A long press then a drag: the map pans freely, by hand.
    @objc func pressMoved(_ recognizer: UILongPressGestureRecognizer) {
        let point = recognizer.location(in: recognizer.view)
        switch recognizer.state {
        case .began:
            pressBegan(at: point)
        case .changed:
            guard let last = pressPoint else { return }
            let delta = CGVector(dx: point.x - last.x, dy: point.y - last.y)
            let elapsed = max(now() - pressTime, 1.0 / 120)
            pressVelocity = CGVector(dx: delta.dx / elapsed, dy: delta.dy / elapsed)
            pressPoint = point
            pressTime = now()
            host.snappedPan(by: delta)
        case .ended, .cancelled, .failed:
            guard pressPoint != nil else { return }
            pressPoint = nil
            // A finger that stopped before lifting leaves no inertia.
            let velocity = now() - pressTime > 0.08 ? .zero : pressVelocity
            host.snappedPanEnded(velocity: velocity)
            mode.freeReleased(at: now(), speed: hypot(velocity.dx, velocity.dy), tuning: tuning)
        default:
            break
        }
    }

    /// The long press is recognised: `.held`, free, the drag pans by hand.
    func pressBegan(at point: CGPoint) {
        playHaptic(.held)
        goFree()
        trail.viewerMovedMap()
        host.snappedPanBegan()
        pressPoint = point
        pressVelocity = .zero
        pressTime = now()
    }

    // MARK: - The lasting free mode (#2809)

    /// A double tap on the map's ground at `point` (nil: VoiceOver's action
    /// or the pill): free until the next one, with `.toggleOn`; back to
    /// snapped, silently (the owner 2026-10-29), on the post nearest the
    /// focus spot.
    func toggleFreeLock(at point: CGPoint?) {
        if isFreeLocked {
            isFreeLocked = false
            let candidates = host.snappedCandidates()
            let landing = MapSnappedPick.nearest(to: host.snappedFocusSpot, among: candidates)
            host.snappedFreeLockChanged(false, at: point, landing: candidates.first { $0.id == landing })
            mode.snappedBack()
            zoomAtFree = nil
            focus(landing)
        } else {
            // Locked before it frees the map: the heard face sees the
            // lasting mode at once and plays on, with no break.
            isFreeLocked = true
            goFree()
            playHaptic(.toggleOn)
            host.snappedFreeLockChanged(true, at: point, landing: nil)
        }
    }

    /// Two fingers, a pinch, the quick zoom, or the edge zoom with the halo
    /// out: free.
    func zoomGestureBegan() {
        goFree()
        trail.viewerMovedMap()
    }

    /// The edge zoom begins (#2808, the owner 2026-12-09). With the halo lit
    /// on a drawn face it zooms about that post and keeps it: no free, its
    /// sound and preview carry on, nothing is picked again at rest. With the
    /// halo out (free, a reach in flight, nothing drawn), free as before.
    func edgeZoomBegan() {
        guard !mode.isFree, flight == nil, let id = focusedID,
              host.snappedCandidates().contains(where: { $0.id == id }) else {
            zoomAnchorID = nil
            return zoomGestureBegan()
        }
        host.snappedLean(.zero)
        // The viewer's own zoom (#2924): the trail holds, its way back
        // chosen again from where the map will be.
        trail.viewerMovedMap()
        zoomAnchorID = id
        zoomCentring = 0
        // Chosen, not the largest by default: the largest changes as the
        // map scales; the post the viewer looks at does not.
        if focusID != id { focus(id) }
    }

    /// The edge zoom is over, glide included. The focus hidden by the zoom
    /// out went to the face hiding it (`follow`); hidden by none, it goes
    /// to the largest face.
    func edgeZoomEnded() {
        guard zoomAnchorID != nil else { return }
        zoomAnchorID = nil
        guard !mode.isFree, let id = focusID,
              !host.snappedCandidates().contains(where: { $0.id == id }) else { return }
        focus(nil)
    }

    /// Free: the halo out. The trail holds (#2924): a pan or a zoom of the
    /// viewer's own does not break it.
    private func goFree() {
        clearAim()
        zoomAnchorID = nil
        reachToken += 1
        landing = nil
        flight = nil
        arrivingID = nil
        guard !mode.isFree else { return }
        host.snappedLean(.zero)
        zoomAtFree = host.snappedZoom
        mode.becameFree()
        host.snappedChanged()
    }

    // MARK: - The step

    /// A step begins: the reach under way and its landing go.
    private func stepped() {
        mode.stepped()
        reachToken += 1
        flight = nil
        arrivingID = nil
    }

    /// The step lands on `target`, else reaches farther that way. With the
    /// MVP (#2923, revision 2) at the zoom the viewer chose: a face a pan
    /// reaches takes the focus at once; farther — a bell, a cut, the globe's
    /// turn — the halo goes out and lands once the camera rests.
    private func land(_ target: MapSnappedPick.Candidate?, direction: CGVector) {
        guard let target else { return reachFarther(direction) }
        let post = host.snappedPost(ofFace: target.id)
        let move = tuning.keepsZoom
            ? post.map { host.snappedStepMove(to: $0, direction: direction, allowsBell: true) } : nil
        record(to: MapStepTrail.Spot(face: target.id, post: post), direction: direction, move: move ?? .stay)
        go(to: target, post: post, move: move)
    }

    /// Onto `target` (its `post`) with `move`: a face a pan reaches takes
    /// the focus at once; farther (#2923, revision 2), the halo goes out and
    /// lands once the camera rests. No move: #2803's glide.
    private func go(to target: MapSnappedPick.Candidate, post: MapSnappedReach.Post?, move: MapStepMove?) {
        if let move, let post, !move.keepsFaces { return travel(to: post, move: move) }
        host.snappedUserStepped()
        focus(target.id)
        guard let move else { return host.snappedGlide(to: target) }
        host.snappedStep(to: target, move: move)
    }

    /// A new step on the trail (#2924), from the focused face; what lay
    /// ahead dropped.
    private func record(to target: MapStepTrail.Spot, direction: CGVector, move: MapStepMove) {
        guard tuning.flickBackReturns, let from = focusedID, from != target.face else { return }
        let start = MapStepTrail.Spot(face: from, post: host.snappedPost(ofFace: from))
        trail.record(MapStepTrail.Step(from: start, to: target, direction: direction, move: move))
    }

    /// What a flick `direction` retraces on the trail (#2924), if anything.
    func retrace(_ direction: CGVector) -> MapStepTrail.Retrace? {
        guard tuning.flickBackReturns else { return nil }
        return trail.retrace(direction)
    }

    /// A flick that retraces the trail goes there (#2924): back to the post
    /// the last step left, or forward to the one the next step reached —
    /// with the step's own move, backwards going back, while the camera is
    /// where the trail left it; after the viewer's own move, a pan or a cut
    /// from where the map is. False: a new step.
    private func retraceIfAsked(_ direction: CGVector) -> Bool {
        guard let retrace = retrace(direction) else { return false }
        let spot = retrace.target
        let drawn = spot.face.flatMap { face in host.snappedCandidates().first { $0.id == face } }
        guard drawn != nil || spot.post != nil else { return false }
        let move = trail.move(for: retrace)
            ?? spot.post.map { host.snappedStepMove(to: $0, direction: direction, allowsBell: false) }
        stepped()
        trail.retraced(retrace)
        guard let drawn else {
            if let post = spot.post { travel(to: post, move: move ?? .cut) }
            return true
        }
        go(to: drawn, post: spot.post, move: tuning.keepsZoom ? move : nil)
        return true
    }

    /// One step in `direction` from the focused post.
    func step(_ direction: CGVector) {
        // The trail first (#2924), whatever the scores.
        if retraceIfAsked(direction) { return }
        let candidates = host.snappedCandidates()
        stepped()
        land(Self.next(
            from: aimOrigin(candidates), direction: direction, onScreen: candidates,
            offScreen: { self.host.snappedOffscreenCandidates() }, reach: tuning.offscreenReach * host.snappedViewSide,
            excluding: focusedID, seen: seen, tuning: tuning
        ), direction: direction)
    }

    /// Nothing that way, on the screen or within reach (the owner
    /// 2026-12-09: a page turned into nothing left the map free): the
    /// regions farther that way, nearest first, until one holds a post in
    /// the cone; the camera then backs out and glides till it is in view,
    /// the halo out on the way and landing on it once the map rests.
    /// Nothing on the whole map: a rebound, with `.boundary`.
    private func reachFarther(_ direction: CGVector) {
        // The MVP too (the owner 2026-12-15): never a dead end while a post
        // lies that way — the map reaches it, as an endless scroll would.
        guard let field = host.snappedReachField(direction) else {
            rebound(direction)
            return
        }
        probe(field, index: 0, direction: direction, token: reachToken)
    }

    private func probe(_ field: MapSnappedReach.Field, index: Int, direction: CGVector, token: Int) {
        guard index < field.probes.count else {
            rebound(direction)
            return
        }
        host.snappedFetch(field.probes[index]) { [weak self] posts in
            guard let self, token == reachToken else { return }
            let beyond = posts.filter { !self.host.snappedIsOnScreen($0) }
            // The MVP (#2923, revision 2): the flick always finds a post —
            // the last probe, the world's, takes the post closest to its way
            // anywhere; only an empty map rebounds.
            let last = index == field.probes.count - 1
            guard let target = MapSnappedReach.pick(
                from: field.origin, bearing: field.bearing, among: beyond, tuning: tuning
            ) ?? (last && tuning.anyWay ? MapSnappedReach.pick(
                from: field.origin, bearing: field.bearing, among: posts, tuning: tuning, anyWay: true
            ) : nil) else {
                probe(field, index: index + 1, direction: direction, token: token)
                return
            }
            guard tuning.keepsZoom else { return fly(to: target, from: field.origin, bearing: field.bearing) }
            let move = host.snappedStepMove(to: target, direction: direction, allowsBell: true)
            record(to: MapStepTrail.Spot(face: host.snappedFaceID(of: target), post: target), direction: direction, move: move)
            travel(to: target, move: move)
        }
    }

    private func fly(to target: MapSnappedReach.Post, from origin: MapSnappedReach.Point, bearing: Double) {
        goFree()
        landing = target
        flight = target
        host.snappedFly(to: target, from: origin, bearing: bearing)
        watchLanding(token: reachToken)
    }

    /// The step to `target` at the zoom the viewer chose (#2923, revision 2,
    /// the MVP): the halo out on the way, landing on its face once the camera
    /// rests — never mid-move: a bell's faces change once, at its top, and a
    /// cut's at the end.
    private func travel(to target: MapSnappedReach.Post, move: MapStepMove) {
        goFree()
        landing = target
        flight = target
        host.snappedStep(toPost: target, move: move)
    }

    /// The halo knows where the flight goes (the owner 2026-12-09: it waited
    /// for the camera's rest, then for the face to have grown): looked for
    /// every `landingWatch` during the flight, the post's face is focused as
    /// soon as the map holds it, drawn or not yet — the halo appears with
    /// the face and grows with it, while the camera still glides.
    private func watchLanding(token: Int, attempt: Int = 0) {
        after(tuning.landingWatch) { [weak self] in
            guard let self, token == reachToken, flight != nil, let post = landing else { return }
            if let face = host.snappedFaceID(of: post) {
                arrivingID = face
                settle(on: face)
            } else if attempt < tuning.landingWatchTries {
                watchLanding(token: token, attempt: attempt + 1)
            }
        }
    }

    private func drawnFace(of post: MapSnappedReach.Post?) -> String? {
        guard let post, let face = host.snappedFaceID(of: post) else { return nil }
        return host.snappedCandidates().contains { $0.id == face } ? face : nil
    }

    private func settle(on face: String?) {
        landing = nil
        mode.snappedBack()
        zoomAtFree = nil
        host.snappedUserStepped()
        focus(face)
    }

    private func rebound(_ direction: CGVector) {
        playHaptic(.boundary)
        host.snappedRebound(direction)
    }

    /// The reach lands at the camera's rest, with no rest delay: on its
    /// post's face, looked for a few frames if not drawn yet (its posts were
    /// asked for at the flight's start), else `landingFace`.
    private func land(attempt: Int = 0) {
        guard let post = landing else { return }
        let face = drawnFace(of: post)
        if face == nil, attempt < tuning.landingTries {
            after(tuning.landingRetry) { [weak self] in self?.land(attempt: attempt + 1) }
            return
        }
        settle(on: face ?? landingFace(post))
    }

    /// Landed mid-flight, the camera at rest: the focused face is drawn (a
    /// few looks, it may still be placed), else — the final zoom hides it —
    /// the one drawn nearest the post takes the focus.
    private func confirmArrival(_ post: MapSnappedReach.Post, token: Int, attempt: Int = 0) {
        guard token == reachToken, let id = focusID else {
            arrivingID = nil
            return
        }
        if host.snappedCandidates().contains(where: { $0.id == id }) {
            arrivingID = nil
            return
        }
        if attempt < tuning.landingTries {
            after(tuning.landingRetry) { [weak self] in self?.confirmArrival(post, token: token, attempt: attempt + 1) }
            return
        }
        arrivingID = nil
        focus(landingFace(post))
    }

    /// The face a reach lands on: its post's, else the face drawn nearest
    /// where it stands (another face may hide it at this zoom), else the
    /// one nearest the spot.
    private func landingFace(_ post: MapSnappedReach.Post) -> String? {
        let candidates = host.snappedCandidates()
        if let face = host.snappedFaceID(of: post), candidates.contains(where: { $0.id == face }) { return face }
        let point = host.snappedScreenPoint(of: post) ?? host.snappedFocusSpot
        return MapSnappedPick.nearest(to: point, among: candidates)
    }

    /// The step's target: a post drawn on the screen in the cone first; else
    /// the nearest off the screen in the cone, within `reach` of `origin` —
    /// the camera then glides it in (the owner 2026-12-09: a swipe towards
    /// the screen's empty edge only rebounded). Nil: the map reaches.
    static func next(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning
    ) -> MapSnappedPick.Candidate? {
        // The live aim's ranking, its first (#2832): what the swipe shows
        // while the finger is down is what the release lands on.
        MapSnappedAim.ranked(
            from: origin, direction: direction, onScreen: onScreen, offScreen: offScreen, reach: reach,
            excluding: focused, seen: seen, tuning: tuning, whole: false
        ).first
    }

    /// The rotor's step (VoiceOver, #2803): focus `id` and glide to it.
    func focusByRotor(_ id: String) {
        guard let target = host.snappedCandidates().first(where: { $0.id == id }) else { return }
        // A step the trail cannot hold: what lay ahead goes (#2924).
        trail.dropAhead()
        mode.stepped()
        host.snappedUserStepped()
        focus(id)
        host.snappedGlide(to: target)
    }

    /// A new visit (#2924): a new trail.
    func startTrail() {
        trail.reset()
    }

    /// The focus moves to the face hiding it (`snappedShownFocus`): the
    /// host draws it there already. A reach's landing follows it too.
    func follow(_ id: String) {
        if arrivingID == focusID { arrivingID = id }
        focusID = id
        seen.insert(id)
    }

    private func focus(_ id: String?) {
        focusID = id
        if let id { seen.insert(id) }
        host.snappedChanged()
    }

    // MARK: - The map's motion

    func mapMoved() {
        mode.mapMoved()
    }

    /// The map is at rest: free comes back to snapped after its delay.
    func mapRested() {
        mode.mapRested(at: now())
        if let post = flight {
            flight = nil
            if landing != nil { return land() }
            return confirmArrival(post, token: reachToken)
        }
        guard mode.isFree, !isFreeLocked else { return }
        guard landing == nil else { return land() }
        after(mode.delay(tuning) + 0.02) { [weak self] in self?.snapBackIfDue() }
    }

    private func snapBackIfDue() {
        guard !isFreeLocked, mode.snapsBack(at: now(), tuning: tuning) else { return }
        mode.snappedBack()
        let zoomed = zoomAtFree.map { abs(host.snappedZoom - $0) > tuning.zoomChange } ?? false
        zoomAtFree = nil
        if zoomed {
            focusID = nil
            host.snappedChanged()
            return
        }
        focus(MapSnappedPick.nearest(to: host.snappedFocusSpot, among: host.snappedCandidates(), within: comfortZone))
    }

    /// Where the halo hops back to after a free move (#2923): the comfort
    /// zone with the MVP, anywhere today.
    private var comfortZone: CGRect? {
        tuning.hopsInComfortZone ? host.snappedComfortZone : nil
    }

    // MARK: - The dwell

    /// `body` after the dwell, unless asked again meanwhile: a run of fast
    /// steps starts no sound but the last one's.
    func afterDwell(_ body: @escaping @MainActor () -> Void) {
        dwellToken += 1
        let token = dwellToken
        after(tuning.dwell) { [weak self] in
            guard let self, dwellToken == token else { return }
            body()
        }
    }

    // MARK: - Geometry

    /// The halo's lean for a swipe that moved by `translation`: towards where
    /// the step goes (`stepDirection`), growing to `tuning.lean` over the
    /// first 40 points — as if thrown.
    func lean(forTranslation translation: CGPoint) -> CGVector {
        let length = Self.length(translation)
        guard length > 0 else { return .zero }
        let amount = tuning.lean * min(1, length / 40)
        return CGVector(dx: -translation.x / length * amount, dy: -translation.y / length * amount)
    }

    private static func length(_ point: CGPoint) -> CGFloat { hypot(point.x, point.y) }
}
