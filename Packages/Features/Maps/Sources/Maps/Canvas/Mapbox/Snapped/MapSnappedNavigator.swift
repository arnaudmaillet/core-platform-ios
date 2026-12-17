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
    /// The heard face's satellites (#2982), frozen when it became heard:
    /// the step's targets. Nil: none.
    var snappedSatellites: MapSatellites? { get }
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
    /// Nothing that way on the whole map: the map nudges `direction` and back.
    func snappedRebound(_ direction: CGVector)
    /// A free pan driven by hand (a long press then a drag, or one finger
    /// where no face is drawn): begins, moves the map by `delta`, ends with
    /// the finger's `velocity` (an inertia).
    func snappedPanBegan()
    func snappedPan(by delta: CGVector)
    func snappedPanEnded(velocity: CGVector)
    /// The focus about to change is the viewer's own step (a swipe, the
    /// rotor, a reach's landing): the halo's drop of light may run (#2922).
    func snappedUserStepped()
    /// The swipe scrubs the step (#2931): the face it grows and how far
    /// along; nil, nothing — the faces rewind.
    func snappedScrub(_ scrub: MapSnappedScrub?)
    /// A finger aims (#2982): from its first slide till it lifts, nothing
    /// moves but the target growing in place — no pass, no push.
    func snappedAimHold(_ holds: Bool)
    /// The scrubbing finger lifted: the step goes on from where the faces
    /// are (`commits`), else they rewind.
    func snappedScrubEnded(commits: Bool)
    /// The ghost thumb's scrub lifted (#2940): the faces rewind, as a
    /// finger's released short would, and nothing is measured.
    func snappedGhostScrubEnded()
    /// A swipe toward an empty way (#2989): the heard face leans toward
    /// `direction` by the finger's `slide` (nil: a flick, out and back);
    /// ended, it springs back.
    func snappedResist(toward direction: CGVector, slide: CGFloat?)
    func snappedResistEnded()
    /// The step keeps the viewer's zoom (#2923, revision 2): a face's post;
    /// how the camera would go to a post, the flick going `direction`
    /// (`MapStepMove`, a bell only if `allowsBell`); the step onto a face
    /// drawn now (a pan, or the map stays), or onto a post (any move, the
    /// halo landing at the rest).
    func snappedPost(ofFace id: String) -> MapSnappedReach.Post?
    func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove
    func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove)
    func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove)
}

extension MapSnappedNavHost {
    func snappedUserStepped() {}
    func snappedScrub(_ scrub: MapSnappedScrub?) {}
    func snappedAimHold(_ holds: Bool) {}
    func snappedScrubEnded(commits: Bool) {}
    func snappedGhostScrubEnded() { snappedScrubEnded(commits: false) }
    func snappedResist(toward direction: CGVector, slide: CGFloat?) {}
    func snappedResistEnded() {}
    func snappedPost(ofFace id: String) -> MapSnappedReach.Post? { nil }
    func snappedStepMove(to post: MapSnappedReach.Post, direction: CGVector, allowsBell: Bool) -> MapStepMove {
        .pan(duration: MapStepMoveTuning.standard.panDurations.lowerBound)
    }
    func snappedStep(to target: MapSnappedPick.Candidate, move: MapStepMove) { snappedGlide(to: target) }
    func snappedStep(toPost post: MapSnappedReach.Post, move: MapStepMove) {}
    /// The comfort zone, in the view's points (#2923): nil, none.
    var snappedComfortZone: CGRect? { nil }
    var snappedSatellites: MapSatellites? { nil }
}

/// Snapped navigation's live half (#2803, the owner 2026-12-08: no delay for
/// either gesture). One finger steps, two fingers pan freely:
///
/// - **One finger** never drags the map: a swipe scrubs the step (#2931) and
///   steps at its release. Where no face is drawn — the widest globe — one
///   finger pans.
/// - **Two fingers** (Mapbox's pinch, which pans as it zooms), the quick zoom,
///   the edge zoom, and **a long press then a drag** (`.held`) are free: the
///   halo goes out and the sound with it, and hops back to the post nearest
///   the focus spot in the comfort zone once the map has rested a moment
///   (#2923).
///
/// Holding one finger's pan back until it could be told from a step cost
/// every free drag a delay, however short; two gestures from the first touch
/// cost none (Google's cooperative gestures on embedded maps).
@MainActor
final class MapSnappedNavigator: NSObject {
    /// The map; read by the debug overlay's picks too (#2981).
    unowned let host: any MapSnappedNavHost
    var tuning = MapSnappedNavTuning.standard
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
    /// The post a step travels to (a bell, a cut, a reach), till it is
    /// focused at the camera's rest.
    private(set) var landing: MapSnappedReach.Post?
    /// That step's post till the camera rests.
    private var flight: MapSnappedReach.Post?
    /// Whether such a step's camera is under way (till its rest).
    var isFlying: Bool { flight != nil }
    /// The face an edge zoom zooms about, from its start to its rest (#2808):
    /// the post stays put under the zoom and keeps the halo.
    private(set) var zoomAnchorID: String?
    /// How far the edge zoom has centred that post, 0 to 1
    /// (`MapSnappedCamera.centringProgress`).
    var zoomCentring = 0.0
    /// The swipe's target, as a key, to tick at each change (#2832, the
    /// owner 2026-12-15: kept, always on); nil, nothing aimed.
    private var aimKey: String?
    /// The session's steps, like a browser's Back and Forward (#2924): a
    /// flick against the last step's way goes back with the same move
    /// backwards, one the next step's way forward again.
    private(set) var trail = MapStepTrail()
    /// The swipe scrubs the step (#2931): the target grows with the finger.
    /// The face it grows — the swipe's live target (`MapSnappedAim`), held
    /// by the aim's hysteresis — and the threshold's tick.
    private(set) var scrubTarget: MapSnappedPick.Candidate?
    private var aimLatch = MapAimLatch()
    private var arming = MapScrubArming()
    /// Where the scrubbed swipe's corridor starts (#2982): the focused
    /// face's drawn centre when the aim began, kept for the swipe.
    private var swipeOrigin: CGPoint?
    /// ⚠️ NOTHING MOVES WHILE THE FINGER AIMS (#2982, the owner 2026-12-16):
    /// the faces as drawn when the swipe's scrub began, held — no pass, no
    /// push — till the finger lifts (`snappedAimHold`). The aim reads these,
    /// never the target growing over its neighbours. Nil: no swipe aims.
    private var aimFrames: [MapSnappedPick.Candidate]?
    /// This gesture met an empty way (#2989): its haptic played, once.
    private(set) var resisted = false
    /// The heard face leans toward an empty way with the finger (#2989).
    private var leaning = false
    #if DEBUG
    /// The debug overlay (#2981): told what the gestures and the steps do.
    weak var debugObserver: (any MapSnappedNavDebugObserving)?
    #endif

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
            resisted = false
            // A long press's drag is the press's: no step at its release.
            swipeAbandoned = pressPoint != nil
            pansByHand = !swipeAbandoned && host.snappedCandidates().isEmpty
            #if DEBUG
            if !pansByHand { debugNote(.swipeBegan(at: recognizer.location(in: view))) }
            #endif
            if pansByHand {
                goFree()
                trail.viewerMovedMap()
                host.snappedPanBegan()
                recognizer.setTranslation(.zero, in: view)
            }
        case .changed:
            let translation = recognizer.translation(in: view)
            #if DEBUG
            if !pansByHand {
                debugNote(.swipeMoved(
                    at: recognizer.location(in: view), translation: CGVector(dx: translation.x, dy: translation.y),
                    speed: Self.length(recognizer.velocity(in: view))
                ))
            }
            #endif
            if pansByHand {
                host.snappedPan(by: CGVector(dx: translation.x, dy: translation.y))
                recognizer.setTranslation(.zero, in: view)
            } else if recognizer.numberOfTouches > 1 || swipeAbandoned || pressPoint != nil {
                swipeAbandoned = true
                clearAim()
            } else if !mode.isFree {
                let velocity = recognizer.velocity(in: view)
                scrub(translation: CGVector(dx: translation.x, dy: translation.y), speed: Self.length(velocity))
            }
        case .ended:
            let velocity = recognizer.velocity(in: view)
            if pansByHand {
                clearAim()
                pansByHand = false
                host.snappedPanEnded(velocity: CGVector(dx: velocity.x, dy: velocity.y))
                mode.freeReleased(at: now(), speed: Self.length(velocity), tuning: tuning)
                return
            }
            let translation = recognizer.translation(in: view)
            fingerLifted(translation: CGVector(dx: translation.x, dy: translation.y), speed: Self.length(velocity))
        case .cancelled, .failed:
            #if DEBUG
            if !pansByHand { debugNote(.released(.cancelled("the gesture was cancelled"))) }
            #endif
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

    /// The swiping finger lifts: past the reach, or projected past it with
    /// its speed (`MapStepScrub.commits`), the step lands on the face the
    /// scrub grew — what showed is what lands — from where the faces are;
    /// else they rewind. A flick too quick to have shown a face steps as a
    /// plain release (`isStep`). A swipe given up does nothing.
    func fingerLifted(translation: CGVector, speed: CGFloat) {
        // The gesture ends here: the next meets an empty way afresh (#2989).
        defer { resisted = false }
        stopLeaning()
        let target = scrubTarget
        let shown = target != nil
        resetScrub()
        aimKey = nil
        let distance = hypot(translation.dx, translation.dy)
        let commits = !swipeAbandoned && pressPoint == nil && (shown
            ? MapStepScrub.commits(distance: distance, speed: speed)
            : MapSwipeClassifier.isStep(distance: distance, speed: speed, tuning: tuning))
        if shown { host.snappedScrubEnded(commits: commits) }
        #if DEBUG
        debugNote(.released(Self.debugRelease(
            commits: commits, shown: shown, abandoned: swipeAbandoned, pressed: pressPoint != nil, distance: distance,
            speed: speed
        )))
        #endif
        guard commits else { return }
        guard let target, !mode.isFree else { return released(translation: translation, speed: speed) }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: translation)
        // The trail's face grew (#2924): back, or forward again.
        if retraceIfAsked(direction, onto: target.id) { return }
        stepped()
        land(target, direction: direction)
    }

    /// A released swipe that showed no face: a step if quick or long enough;
    /// a free map is snapped again first, on the post nearest the spot in
    /// the comfort zone, and steps from it.
    func released(translation: CGVector, speed: CGFloat) {
        guard MapSwipeClassifier.isStep(
            distance: hypot(translation.dx, translation.dy), speed: speed, tuning: tuning
        ) else { return }
        if mode.isFree {
            mode.snappedAgain()
            zoomAtFree = nil
            landing = nil
            flight = nil
            focusID = MapSnappedPick.nearest(
                to: host.snappedFocusSpot, among: host.snappedCandidates(), within: host.snappedComfortZone
            )
        }
        step(MapSwipeClassifier.stepDirection(forTranslation: translation))
    }

    // MARK: - The aim (#2832)

    /// What a swipe of `translation` at `speed` aims at now, from the
    /// focused face, once it has slid past the scrub's start: the release's
    /// own rule (`MapSnappedAim.aim`), the faces as drawn now. The trail's
    /// face (#2924) only when it is that face (#2982): the way back never
    /// jumps over a face.
    func aim(
        translation: CGVector, speed: CGFloat, candidates drawn: [MapSnappedPick.Candidate]? = nil
    ) -> MapSnappedAim.Aim? {
        let candidates = drawn ?? aimCandidates()
        let swipe = MapSnappedAim.Swipe(
            translation: translation, origin: aimOrigin(candidates), onScreen: candidates,
            offScreen: { self.host.snappedOffscreenCandidates() }, reach: tuning.offscreenReach * host.snappedViewSide,
            focused: focusedID, seen: seen, satellites: satellites
        )
        return MapSnappedAim.aim(swipe, tuning: tuning)
    }

    /// The focused face's satellites (#2982, `MapSatellites`): the step's
    /// targets; nil when the map holds none for it.
    var satellites: MapSatellites? {
        host.snappedSatellites.flatMap { $0.heard == focusedID && !$0.satellites.isEmpty ? $0 : nil }
    }

    /// The faces the swipe aims at (#2982): as they stood when its scrub
    /// began, held still till the finger lifts; else as drawn now.
    func aimCandidates() -> [MapSnappedPick.Candidate] {
        aimFrames ?? host.snappedCandidates()
    }

    /// Where a step starts: the focused face's drawn centre (#2982) — as it
    /// was when a scrubbed swipe's aim began — else the focus spot.
    func aimOrigin(_ candidates: [MapSnappedPick.Candidate]) -> CGPoint {
        if let swipeOrigin { return swipeOrigin }
        let focused = focusedID
        return candidates.first { $0.id == focused }?.aimCentre ?? host.snappedFocusSpot
    }

    /// Nothing aimed any more: the faces rewind.
    private func clearAim() {
        stopLeaning()
        aimKey = nil
        let wasScrubbing = scrubTarget != nil
        resetScrub()
        if wasScrubbing { host.snappedScrubEnded(commits: false) }
    }

    // MARK: - An empty way (#2989)

    /// The finger points at an empty way: the light haptic, once per
    /// gesture; the heard face leans by `slide`, or, a flick (nil), out and
    /// back. Nothing steps, no other face moves.
    private func resist(_ direction: CGVector, slide: CGFloat?) {
        if !resisted {
            resisted = true
            playHaptic(.boundary)
        }
        leaning = slide != nil
        host.snappedResist(toward: direction, slide: slide)
    }

    /// The lean, if any, springs back.
    private func stopLeaning() {
        guard leaning else { return }
        leaning = false
        host.snappedResistEnded()
    }

    // MARK: - The scrub (#2931)

    /// The swipe scrubs the step: the face it aims at grows in place with
    /// the slide toward the reach, nothing else moves (#2982), and the aim's
    /// halo bridge forms to it as it locks (r26, r28): a light impact once a
    /// release now steps (`MapStepScrub.commitProgress` at 1, the target's
    /// pre-halo up to full with it), once per crossing, again only after
    /// falling back under `MapStepScrub.rearmBelow`.
    /// The aim switches faces only past the hysteresis; the first target and
    /// each change of target tick (#2832, the owner 2026-12-15: "garde le
    /// tick"). Without `haptics` (the ghost thumb's, #2940), neither plays.
    func scrub(translation: CGVector, speed: CGFloat, haptics: Bool = true) {
        if aimFrames == nil {
            // The first slide: the faces hold still from here (#2982).
            aimFrames = host.snappedCandidates()
            host.snappedAimHold(true)
        }
        let candidates = aimCandidates()
        let origin = aimOrigin(candidates)
        let aim = aim(translation: translation, speed: speed, candidates: candidates)
        if aim != nil, swipeOrigin == nil { swipeOrigin = origin }
        let distance = hypot(translation.dx, translation.dy)
        let fill = MapStepScrub.commitProgress(distance: distance, speed: speed)
        let filled = arming.update(fill)
        let progress = MapStepScrub.shownProgress(distance: distance)
        guard let aim, let best = aim.target else {
            resetScrub(keepingArming: true)
            // An empty way (#2989): the heard face leans, the finger's only.
            if let aim, aim.isEmptyWay, haptics { resist(aim.direction, slide: distance) } else { stopLeaning() }
            #if DEBUG
            debugNote(.aimed(target: nil, best: nil))
            #endif
            return host.snappedScrub(nil)
        }
        let latched = scrubTarget.flatMap { held in
            (candidates + host.snappedOffscreenCandidates()).first { $0.id == held.id }
        }
        let holds = latched.map { held in
            let centre = held.aimCentre
            let way = CGVector(dx: centre.x - origin.x, dy: centre.y - origin.y)
            return MapStepScrub.angle(way, aim.direction) <= (tuning.cones.last ?? 70)
        } ?? false
        stopLeaning()
        let id = aimLatch.update(best: best.id, direction: aim.direction, latchedHolds: holds)
        let target = id == best.id ? best : latched ?? best
        if target.id != aimKey, haptics { playHaptic(.tick) }
        // A release now steps (r24, r28): a light impact, a target aimed only.
        if filled, haptics { playHaptic(.step) }
        aimKey = target.id
        scrubTarget = target
        #if DEBUG
        debugNote(.aimed(target: target.id, best: best.id))
        #endif
        host.snappedScrub(MapSnappedScrub(
            target: target, onScreen: candidates.contains { $0.id == target.id }, progress: progress, origin: origin,
            armed: fill >= 1
        ))
    }

    /// Nothing aimed. `keepingArming`: the finger still slides (back under
    /// the aim's start), the faces still held; else the swipe is over and
    /// the faces are let go (#2982).
    private func resetScrub(keepingArming: Bool = false) {
        scrubTarget = nil
        swipeOrigin = nil
        aimLatch.reset()
        guard !keepingArming else { return }
        arming = MapScrubArming()
        guard aimFrames != nil else { return }
        aimFrames = nil
        host.snappedAimHold(false)
    }

    // MARK: - The ghost thumb (#2940)

    /// The ghost thumb slides by `translation`: the finger's own scrub, the
    /// faces following as they would under a finger, silent — no tick.
    func ghostScrub(translation: CGVector) {
        guard !mode.isFree else { return }
        scrub(translation: translation, speed: 0, haptics: false)
    }

    /// The ghost thumb lifts: the faces rewind in the scrub's fixed rewind.
    /// A ghost never steps, whatever it slid.
    func ghostLifted() {
        aimKey = nil
        let wasScrubbing = scrubTarget != nil
        resetScrub()
        if wasScrubbing { host.snappedGhostScrubEnded() }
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
        guard !mode.isFree else { return }
        zoomAtFree = host.snappedZoom
        mode.becameFree()
        #if DEBUG
        debugNote(.wentFree)
        #endif
        host.snappedChanged()
    }

    // MARK: - The step

    /// A step begins: the reach under way and its landing go.
    private func stepped() {
        mode.stepped()
        reachToken += 1
        flight = nil
    }

    /// The step lands on `target`, else reaches farther that way, at the
    /// zoom the viewer chose (#2923, revision 2): a face a pan reaches takes
    /// the focus at once; farther — a bell, a cut, the globe's turn — the
    /// halo goes out and lands once the camera rests.
    private func land(_ target: MapSnappedPick.Candidate?, direction: CGVector) {
        guard let target else { return reachFarther(direction) }
        let post = host.snappedPost(ofFace: target.id)
        let move = post.map { host.snappedStepMove(to: $0, direction: direction, allowsBell: true) }
        #if DEBUG
        debugNote(.stepped(to: target.id, post: post?.id, move: move, way: .new))
        #endif
        record(to: MapStepTrail.Spot(face: target.id, post: post), direction: direction, move: move ?? .stay)
        go(to: target, post: post, move: move)
    }

    /// Onto `target` (its `post`) with `move`: a face a pan reaches takes
    /// the focus at once; farther (#2923, revision 2), the halo goes out and
    /// lands once the camera rests. No post, so no move: #2803's glide.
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
        guard let from = focusedID, from != target.face else { return }
        let start = MapStepTrail.Spot(face: from, post: host.snappedPost(ofFace: from))
        trail.record(MapStepTrail.Step(from: start, to: target, direction: direction, move: move))
    }

    /// What a flick `direction` retraces on the trail (#2924), if anything.
    func retrace(_ direction: CGVector) -> MapStepTrail.Retrace? {
        trail.retrace(direction)
    }

    /// A flick that retraces the trail goes there (#2924): back to the post
    /// the last step left, or forward to the one the next step reached —
    /// with the step's own move, backwards going back, while the camera is
    /// where the trail left it; after the viewer's own move, a pan or a cut
    /// from where the map is. Only when that post's face is the one the
    /// step lands on, `face` (#2982): the first the finger points at. False:
    /// a new step.
    private func retraceIfAsked(_ direction: CGVector, onto face: String?) -> Bool {
        guard let planned = plannedRetrace(direction, onto: face) else { return false }
        let retrace = planned.retrace, drawn = planned.drawn
        let spot = retrace.target
        let move = trail.move(for: retrace)
            ?? spot.post.map { host.snappedStepMove(to: $0, direction: direction, allowsBell: false) }
        #if DEBUG
        debugNote(.stepped(to: spot.face, post: spot.post?.id, move: move, way: retrace.backwards ? .back : .forward))
        #endif
        stepped()
        trail.retraced(retrace)
        guard let drawn else {
            if let post = spot.post { travel(to: post, move: move ?? .cut) }
            return true
        }
        go(to: drawn, post: spot.post, move: move)
        return true
    }

    /// The retrace a flick `direction` takes (#2924), and the trail's face
    /// drawn now: nil when the trail holds nothing that way, nothing there
    /// to go to, or when its face is not the step's own target `face` — the
    /// first the finger points at (#2982): a re-composed layout, a long step
    /// or a pan put another face on the way, and the geometry wins. The step
    /// reads it, and the debug overlay (#2981).
    func plannedRetrace(
        _ direction: CGVector, onto face: String?
    ) -> (retrace: MapStepTrail.Retrace, drawn: MapSnappedPick.Candidate?)? {
        guard let face, let retrace = retrace(direction), retrace.target.face == face else { return nil }
        let spot = retrace.target
        let drawn = spot.face.flatMap { face in host.snappedCandidates().first { $0.id == face } }
        guard drawn != nil || spot.post != nil else { return nil }
        return (retrace, drawn)
    }

    /// The face a new step `direction` lands on among `candidates` (the
    /// faces drawn now); nil, the map reaches farther. The step reads it,
    /// and the debug overlay (#2981), which hands it the faces off the
    /// screen read once for a whole turn (`offScreen`; nil: the map's now).
    func plannedStep(
        _ direction: CGVector, candidates: [MapSnappedPick.Candidate],
        offScreen: (() -> [MapSnappedPick.Candidate])? = nil
    ) -> MapSnappedPick.Candidate? {
        Self.next(
            from: aimOrigin(candidates), direction: direction, onScreen: candidates,
            offScreen: offScreen ?? { self.host.snappedOffscreenCandidates() },
            reach: tuning.offscreenReach * host.snappedViewSide, excluding: focusedID, seen: seen, tuning: tuning,
            satellites: satellites
        )
    }

    /// One step in `direction` from the focused post: to the first face
    /// that way (#2982), back or forward on the trail when it is the trail's
    /// (#2924).
    func step(_ direction: CGVector) {
        let target = plannedStep(direction, candidates: host.snappedCandidates())
        // An empty way of the crown (#2989): nothing steps — the resistance,
        // once per gesture (a scrub toward it has given it already).
        if target == nil, satellites != nil {
            if !resisted { resist(direction, slide: nil) }
            return
        }
        if retraceIfAsked(direction, onto: target?.id) { return }
        stepped()
        land(target, direction: direction)
    }

    /// Nothing that way, on the screen or within reach (the owner
    /// 2026-12-09: a page turned into nothing left the map free): the
    /// regions farther that way, nearest first, until one holds a post in
    /// the cone — the last, the world's, any post closest to the way; the
    /// step goes there at the zoom it is at, the halo out on the way and
    /// landing on it once the map rests. Nothing on the whole map: a
    /// rebound, with `.boundary`.
    private func reachFarther(_ direction: CGVector) {
        // Never a dead end while a post lies that way (the owner 2026-12-15):
        // the map reaches it, as an endless scroll would.
        guard let field = host.snappedReachField(direction) else {
            rebound(direction)
            return
        }
        #if DEBUG
        debugNote(.reaching(probes: field.probes.count))
        #endif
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
            // The flick always finds a post (#2923, revision 2): the last
            // probe, the world's, takes the post closest to its way
            // anywhere; only an empty map rebounds.
            let last = index == field.probes.count - 1
            guard let target = MapSnappedReach.pick(
                from: field.origin, bearing: field.bearing, among: beyond, tuning: tuning
            ) ?? (last ? MapSnappedReach.pick(
                from: field.origin, bearing: field.bearing, among: posts, tuning: tuning, anyWay: true
            ) : nil) else {
                probe(field, index: index + 1, direction: direction, token: token)
                return
            }
            let move = host.snappedStepMove(to: target, direction: direction, allowsBell: true)
            #if DEBUG
            debugNote(.stepped(to: host.snappedFaceID(of: target), post: target.id, move: move, way: .reach(probe: index)))
            #endif
            record(to: MapStepTrail.Spot(face: host.snappedFaceID(of: target), post: target), direction: direction, move: move)
            travel(to: target, move: move)
        }
    }

    /// The step to `target` at the zoom the viewer chose (#2923, revision
    /// 2): the halo out on the way, landing on its face once the camera
    /// rests — never mid-move: a bell's faces change once, at its top, and a
    /// cut's at the end.
    private func travel(to target: MapSnappedReach.Post, move: MapStepMove) {
        goFree()
        landing = target
        flight = target
        host.snappedStep(toPost: target, move: move)
    }

    private func drawnFace(of post: MapSnappedReach.Post?) -> String? {
        guard let post, let face = host.snappedFaceID(of: post) else { return nil }
        return host.snappedCandidates().contains { $0.id == face } ? face : nil
    }

    private func settle(on face: String?) {
        landing = nil
        mode.snappedAgain()
        zoomAtFree = nil
        host.snappedUserStepped()
        focus(face)
    }

    private func rebound(_ direction: CGVector) {
        #if DEBUG
        debugNote(.rebounded)
        #endif
        playHaptic(.boundary)
        host.snappedRebound(direction)
    }

    /// The step lands at the camera's rest, with no rest delay: on its
    /// post's face, looked for a few frames if not drawn yet (its posts were
    /// asked for at the move's start), else `landingFace`.
    private func land(attempt: Int = 0) {
        guard let post = landing else { return }
        let face = drawnFace(of: post)
        if face == nil, attempt < tuning.landingTries {
            after(tuning.landingRetry) { [weak self] in self?.land(attempt: attempt + 1) }
            return
        }
        settle(on: face ?? landingFace(post))
    }

    /// The face a step lands on: its post's, else the face drawn nearest
    /// where it stands (another face may hide it at this zoom), else the
    /// one nearest the spot.
    private func landingFace(_ post: MapSnappedReach.Post) -> String? {
        let candidates = host.snappedCandidates()
        if let face = host.snappedFaceID(of: post), candidates.contains(where: { $0.id == face }) { return face }
        let point = host.snappedScreenPoint(of: post) ?? host.snappedFocusSpot
        return MapSnappedPick.nearest(to: point, among: candidates)
    }

    /// The step's target: the first face drawn on the screen that way (the
    /// corridor's, else the nearest within ±45°, #2982); else the nearest
    /// off the screen in the cone, within `reach` of `origin` — the camera
    /// then glides it in (the owner 2026-12-09: a swipe towards the screen's
    /// empty edge only rebounded). Nil: the map reaches.
    /// With `satellites` (#2982), the satellite answering that way, else
    /// the first off the screen.
    static func next(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning, satellites: MapSatellites? = nil
    ) -> MapSnappedPick.Candidate? {
        // The live aim's ranking, its first (#2832): what the swipe shows
        // while the finger is down is what the release lands on.
        MapSnappedAim.first(
            from: origin, direction: direction, onScreen: onScreen, offScreen: offScreen, reach: reach,
            excluding: focused, seen: seen, tuning: tuning, satellites: satellites
        )
    }

    /// A crown's VoiceOver action (#2990): the step to satellite `id`, as a
    /// swipe toward its way lands — back on the trail when it is the
    /// trail's, else a new step. False: the map is free (no crown to step
    /// through), or `id` is no satellite drawn round the focused face.
    func stepToSatellite(_ id: String) -> Bool {
        guard !mode.isFree, let satellite = satellites?.satellites.first(where: { $0.id == id }),
              let target = host.snappedCandidates().first(where: { $0.id == id }) else { return false }
        let direction = MapSatellites.ways[satellite.way].vector
        if retraceIfAsked(direction, onto: id) { return true }
        stepped()
        land(target, direction: direction)
        return true
    }

    /// The rotor's step (VoiceOver, #2803): focus `id` and glide to it.
    func focusByRotor(_ id: String) {
        guard let target = host.snappedCandidates().first(where: { $0.id == id }) else { return }
        // A step the trail cannot hold: what lay ahead goes (#2924).
        trail.dropAhead()
        mode.stepped()
        #if DEBUG
        debugNote(.stepped(to: id, post: nil, move: nil, way: .rotor))
        #endif
        host.snappedUserStepped()
        focus(id)
        host.snappedGlide(to: target)
    }

    /// A new visit (#2924): a new trail.
    func startTrail() {
        trail.reset()
    }

    /// A new visit opens (#2938): the focus a step left goes, and the
    /// opening's pick decides the heard post.
    func forgetFocus() {
        focusID = nil
    }

    /// The focus moves to the face hiding it (`snappedShownFocus`): the
    /// host draws it there already.
    func follow(_ id: String) {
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

    /// The map is at rest: a step's landing lands; a free map's halo hops
    /// back after its delay.
    func mapRested() {
        mode.mapRested(at: now())
        if flight != nil {
            flight = nil
            return land()
        }
        guard mode.isFree else { return }
        guard landing == nil else { return land() }
        after(mode.delay(tuning) + 0.02) { [weak self] in self?.hopBackIfDue() }
    }

    /// The halo hops back after a free move (#2923): to the post nearest
    /// the focus spot in the comfort zone, the camera staying where it came
    /// to rest; after a zoom, to the largest face.
    private func hopBackIfDue() {
        guard mode.hopsBack(at: now(), tuning: tuning) else { return }
        mode.snappedAgain()
        let zoomed = tuning.zoomHopsToLargest
            && (zoomAtFree.map { abs(host.snappedZoom - $0) > tuning.zoomChange } ?? false)
        zoomAtFree = nil
        if zoomed {
            focusID = nil
            #if DEBUG
            debugNote(.snappedAgain(focus: nil, why: "zoomed: the largest face"))
            #endif
            host.snappedChanged()
            return
        }
        let nearest = MapSnappedPick.nearest(
            to: host.snappedFocusSpot, among: host.snappedCandidates(), within: host.snappedComfortZone
        )
        #if DEBUG
        debugNote(.snappedAgain(focus: nearest, why: "nearest the focus spot"))
        #endif
        focus(nearest)
    }

    /// The free map's pan let go, its glide still to carry the map `glide`
    /// on the screen (DEBUG `-map-free-nav`, the owner 2026-12-17): the halo
    /// hops back now, not at rest, to the post nearest the focus spot where
    /// the glide will leave it. The post picked, if any.
    func hopBackAtLift(glide: CGVector) -> String? {
        guard mode.isFree else { return nil }
        mode.snappedAgain()
        zoomAtFree = nil
        let ahead = host.snappedCandidates().map { candidate in
            MapSnappedPick.Candidate(
                id: candidate.id, centre: CGPoint(x: candidate.centre.x + glide.dx, y: candidate.centre.y + glide.dy)
            )
        }
        let nearest = MapSnappedPick.nearest(to: host.snappedFocusSpot, among: ahead, within: host.snappedComfortZone)
        #if DEBUG
        debugNote(.snappedAgain(focus: nearest, why: "nearest the focus spot where the glide stops"))
        #endif
        focus(nearest)
        return nearest
    }

    /// The free map rests nearer another post than the one its lift picked
    /// (DEBUG `-map-free-nav`): that one is heard instead.
    func refocusAtRest(_ id: String) {
        guard !mode.isFree, focusID != id else { return }
        #if DEBUG
        debugNote(.snappedAgain(focus: id, why: "nearer the focus spot at rest than the lift's pick"))
        #endif
        focus(id)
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

    private static func length(_ point: CGPoint) -> CGFloat { hypot(point.x, point.y) }
}
