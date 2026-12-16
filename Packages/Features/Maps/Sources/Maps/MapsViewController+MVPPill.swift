import QuartzCore
import UIKit

/// What the swipe and the steps tell the heard pill (#2948), from the
/// canvas: the swipe's shown progress and the face it grows (#2931), its
/// release, a step.
enum MapHeardPillCue: Equatable {
    case scrub(Double, target: String?)
    /// Nothing aimed while the finger slides: the faces rewind.
    case aimLost
    case scrubEnded(commits: Bool)
    case stepped
}

// The heard pill follows the swipe (#2948, `MapHeardPillMotion`): it leaves
// the heard face as the slide starts and comes in over the target face as
// that face grows, its words the target's before it shows; released short it
// goes back with the faces' rewind; a step carries it along the faces'
// landing. Every frame it stands over the face it is on (under it near the
// free map's top, #2982 r23), where that face is drawn now.

extension MapsViewController {
    /// The canvas's swipe and steps reach the pill, once (`installMVPPeople`).
    func wireHeardPillMotion() {
        (canvas as? MapboxCanvas)?.onHeardPillCue = { [weak self] cue in self?.heardPillCue(cue) }
        if let pill = mvp.heardPill { wireHeardMenuLift(pill) }
    }

    func heardPillCue(_ cue: MapHeardPillCue) {
        let move = mvp.pillRider.take(cue, motion: &mvp.pillMotion)
        if move == .scrub, case .scrub(_, let target?) = cue { aimPill(at: target) }
        playPill(move)
    }

    /// Plays what the pill's motion answered.
    func playPill(_ move: MapHeardPillMotion.Move, then done: (() -> Void)? = nil) {
        guard let pill = mvp.heardPill else { return }
        #if DEBUG
        if move != .none, move != .scrub {
            print(String(format: "MAPMVP pill %.3f ", CACurrentMediaTime()) + "\(move) → \(mvp.pillMotion.phase)")
        }
        #endif
        pill.isUserInteractionEnabled = mvp.pillMotion.allowsMenu
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        switch move {
        case .none:
            done?()
        case .scrub:
            mvp.pillRider.start { [weak self] progress in self?.ridePill(progress: progress) }
            done?()
        case .rewind:
            mvp.pillRider.rewind { [weak self] in self?.pillRideEnded() }
            done?()
        case .land:
            // A step that showed nothing yet (a flick, the rotor, a tap on
            // another face): its target is the focus, set right after.
            mvp.pillRider.land(
                { [weak self] progress in self?.ridePill(progress: progress) },
                then: { [weak self] in self?.pillRideEnded() }
            )
            done?()
        case .leave:
            // Gone, it names no face: a step from here shows nothing on the
            // face it leaves.
            mvp.pillTarget = nil
            mvp.pillFaceID = nil
            pill.leave(reduceMotion: reduceMotion) {
                pill.transform = .identity
                done?()
            }
        case .arrive:
            mvp.pillRider.hold(for: Self.pillHold) { [weak self] progress in self?.ridePill(progress: progress) }
            pill.arrive(reduceMotion: reduceMotion) { [weak self] in
                guard let self else { return }
                pill.isUserInteractionEnabled = mvp.pillMotion.allowsMenu
                if mvp.pillMotion.allowsMenu { openPendingFaceMenu() }
                done?()
            }
        }
    }

    /// How long a pill at rest keeps to its face after it arrives or moves.
    static let pillHold: TimeInterval = 1

    /// The face the swipe grows (#2931): the pill's target, its words ready.
    private func aimPill(at id: String) {
        guard id != mvp.pillFaceID, mvp.pillTarget?.id != id else { return }
        // Another face aimed while the pill stood on the last one: it goes
        // from there unseen, and comes on the new one with its growth — the
        // new face grows into the slide from its own size (#2948,
        // `MapFacesScrub.catchingUp`), and the pill's arrival with it.
        if mvp.pillTarget != nil, mvp.pillOnTarget { mvp.heardPill?.settlePresence(whole: false) }
        mvp.pillTarget = (id, nil)
        mvp.pillOnTarget = false
        mvp.pillRider.retarget()
    }

    /// One frame of the ride: during a step, the pill where the progress
    /// puts it — leaving the heard face, unseen, or arriving under the
    /// target — by that face as it is drawn now; at rest, by its face.
    func ridePill(progress: Double) {
        guard let pill = mvp.heardPill, let mapbox = canvas as? MapboxCanvas else { return }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        guard mvp.pillMotion.isStepping else {
            // No step carries it: never a presence held partway (#2948) —
            // whole at rest, gone otherwise.
            if pill.isScrubbingPresence { pill.settlePresence(whole: mvp.pillMotion.phase != .hidden) }
            if let face = pillFaceFrame(mapbox, id: mvp.pillFaceID) { standPill(pill, by: face) }
            return
        }
        let presence = MapHeardPillMotion.presence(progress: progress)
        guard presence.onTarget else {
            if mvp.pillOnTarget { pillChangesFace(pill, toTarget: false) }
            // A pill that was not shown as the step began shows nothing here.
            guard let face = pillFaceFrame(mapbox, id: mvp.pillFaceID) else { return }
            standPill(pill, by: face)
            pill.setPresence(presence.amount, reduceMotion: reduceMotion)
            return
        }
        if mvp.pillTarget == nil, let focus = mapbox.snappedNav.focusedID, focus != mvp.pillFaceID {
            mvp.pillTarget = (focus, nil)
        }
        // Its words become the target's once there is one, and its author
        // is known (asked again each frame until then).
        if let target = mvp.pillTarget, !mvp.pillOnTarget || target.post == nil {
            pillChangesFace(pill, toTarget: true)
        }
        guard let target = mvp.pillTarget, target.post != nil, let face = pillFaceFrame(mapbox, id: target.id),
              Self.targetPillFrame(
                  face: face, heard: pillFaceFrame(mapbox, id: mvp.pillFaceID), size: pill.bounds.size,
                  bounds: view.bounds, insets: chromeInsets
              ) != nil else {
            // No target yet (a flick's focus comes a moment later), no face
            // drawn for it (off the screen), no author to name, or no place
            // off the heard face: nothing shows until there is.
            pill.settlePresence(whole: false)
            return
        }
        standPill(pill, by: face)
        pill.setPresence(presence.amount, reduceMotion: reduceMotion)
    }

    /// Unseen, the pill changes faces: its words and menu become the
    /// target's (or the heard face's again on a rewind) before it shows.
    private func pillChangesFace(_ pill: MapHeardPillView, toTarget: Bool) {
        pill.settlePresence(whole: false)
        mvp.pillOnTarget = toTarget
        let id = toTarget ? mvp.pillTarget?.id : mvp.pillFaceID
        guard let mapbox = canvas as? MapboxCanvas, let id, let marker = mapbox.store.entry(id)?.marker,
              let content = pillContent(for: marker) else {
            if toTarget { mvp.pillTarget?.post = nil }
            return
        }
        let post = (marker as? MapAnnotation)?.pin.postID
        if toTarget { mvp.pillTarget?.post = post }
        mvp.pillPostID = post
        dressHeardPill(pill, content, marker: marker, face: nil)
    }

    /// The step's ride ended: on the new heard face, whole and at rest — or
    /// hidden till the heard face rests, when it found none to stand under —
    /// or back on the heard face after a rewind.
    func pillRideEnded() {
        guard let pill = mvp.heardPill else { return }
        let landing = mvp.pillMotion.phase == .landing
        // Shown only where the ride showed it: a pill the ride hid on its
        // way (its face off the screen, no words yet) is never called at
        // rest while hidden — no pill, no menu (#2948).
        let showing = pill.isScrubbingPresence || !pill.isHidden
        let shown = showing && (landing ? mvp.pillOnTarget && mvp.pillTarget?.post != nil : true)
        // Landed nowhere it could show, it names no face: the heard face at
        // rest brings it (`placeHeardPill`).
        if landing { mvp.pillFaceID = shown ? mvp.pillTarget?.id : nil }
        mvp.pillTarget = nil
        mvp.pillOnTarget = false
        mvp.pillMotion.rideEnded(shown: shown)
        pill.settlePresence(whole: shown)
        pill.isUserInteractionEnabled = mvp.pillMotion.allowsMenu
        #if DEBUG
        print(String(format: "MAPMVP pill %.3f ride ended → ", CACurrentMediaTime()) + "\(mvp.pillMotion.phase)")
        #endif
        guard mvp.pillMotion.allowsMenu else { return placeHeardPillSoon() }
        mvp.pillRider.hold(for: Self.pillHold) { [weak self] progress in self?.ridePill(progress: progress) }
        openPendingFaceMenu()
        // The heard face at rest checks the pill names it.
        placeHeardPillSoon()
    }

    /// Face `id`'s frame as drawn now, in the screen's view.
    private func pillFaceFrame(_ mapbox: MapboxCanvas, id: String?) -> CGRect? {
        guard let id, let face = mapbox.faceFrame(of: id) else { return nil }
        return mapbox.mapView.convert(face.frame, to: view)
    }

    /// Where the pill stands on a step's target `face`: over it, as at rest
    /// (`pillFrame`) — or nil where it would lie on the `heard` face it
    /// leaves. Pure.
    ///
    /// ⚠️ OVER A TARGET UNDER THE HEARD FACE IS ON THE HEARD FACE (#2982,
    /// r24: a capture at the opening showed "Chloé · 2d · Top nearby",
    /// half materialized, over the bottom of the heard face). The ghost
    /// thumb's lesson (#2940, `MAPTEACH ghost … way=0.08,1.00 toward=m47`)
    /// scrubbed toward the S satellite, and the pill arrived on it with the
    /// scrub's presence — over it since r23, so in the crown's 8 pt gap and
    /// 32 pt into the heard face; the ghost lifted and the pill went back
    /// over the heard face. Any swipe toward the S, SW or SE ways did the
    /// same. There the pill stays unseen: it shows on the target once it
    /// stands clear of the face it leaves, else at rest, over the new heard
    /// face, where it fades in (`placeHeardPill`).
    nonisolated static func targetPillFrame(
        face: CGRect, heard: CGRect?, size: CGSize, bounds: CGRect, insets: UIEdgeInsets
    ) -> CGRect? {
        let frame = pillFrame(face: face, size: size, bounds: bounds, insets: insets)
        guard let heard, frame.intersects(heard) else { return frame }
        return nil
    }

    /// The pill over `face` (under it near the free map's top, #2982 r23),
    /// its menu opening away from the face (#2948).
    func standPill(_ pill: MapHeardPillView, by face: CGRect) {
        let frame = Self.pillFrame(face: face, size: pill.bounds.size, bounds: view.bounds, insets: chromeInsets)
        pill.center = CGPoint(x: frame.midX, y: frame.midY)
        pill.surface.opensUpward = MapHeardMenuLift.side(pill: frame, face: face) == .above
    }
}

/// The pill's ride (#2948): a display link while the swipe scrubs, for the
/// rewind of a short release and for a step's landing. The progress reaches
/// the pill through the faces' own follow (`MapStepScrub.follow`), rewind
/// (`MapStepScrub.rewound`) and landing spring (`MapFaceSpringConfig`'s
/// scale), so the pill comes and goes in step with the faces it rides; its
/// place is read off the face each frame.
@MainActor
final class MapHeardPillRider {
    private var goal = 0.0
    private var value = 0.0
    private var velocity = 0.0
    /// After the aim turned mid-slide (`retarget`): the new target's growth,
    /// restarted from nothing, catches up with the finger as that face does
    /// (`MapFacesScrub.catchingUp`); meanwhile the pill is past the heard
    /// face (`floor`) and unseen till the face has grown.
    private var catchingUp = false
    private var floor: Double?
    private var rewinding: (from: Double, start: CFTimeInterval)?
    private var landing: MapFaceSpring?
    private var holdUntil: CFTimeInterval?
    private var last: CFTimeInterval?
    private var link: CADisplayLink?
    private var onFrame: ((Double) -> Void)?
    private var onEnd: (() -> Void)?

    var isRunning: Bool { link != nil }
    var isLanding: Bool { landing != nil }
    var isRewinding: Bool { rewinding != nil }
    /// The progress the pill is shown at now.
    var shown: Double { max(floor ?? value, value) }

    /// ⚠️ THE MOTION DECIDES FIRST, THE RIDE FOLLOWS ONLY WHAT IT TOOK
    /// (#2948, the owner's recording 2026-12-15: a pill gone for good, or
    /// left almost clear, and no menu). The ride followed every scrub the
    /// canvas sent before the motion was asked — and the canvas sends one
    /// for each move of a finger under the scrub's start too. A touch on the
    /// map while a step landed took the landing's spring away (`follow`), so
    /// the ride never ended: the pill stayed `landing` at the presence it had
    /// — no arrival, no menu, ever. Now a scrub the motion does not take
    /// (a landing under way; a rewind the finger has not taken back) leaves
    /// the ride alone, and every ride reaches its end (`pillRideEnded`).
    func take(_ cue: MapHeardPillCue, motion: inout MapHeardPillMotion) -> MapHeardPillMotion.Move {
        switch cue {
        case .scrub(let progress, _):
            let move = motion.scrub(progress)
            if move == .scrub { follow(progress) }
            return move
        case .aimLost:
            return motion.aimLost()
        case .scrubEnded(let commits):
            return motion.scrubEnded(commits: commits)
        case .stepped:
            return motion.stepStarted()
        }
    }

    /// The swipe's progress now: the ride eases toward it.
    func follow(_ progress: Double) {
        if link == nil, rewinding == nil {
            value = progress
            catchingUp = false
            floor = nil
        }
        goal = progress
        rewinding = nil
        landing = nil
        holdUntil = nil
    }

    /// The aim turned to another face mid-slide (#2948): that face grows
    /// into the slide from its own size, on the faces' catch-up spring, and
    /// the pill — already off the heard face — arrives with it, never at the
    /// slide's presence at once. A pill still on the heard face goes on.
    func retarget() {
        guard rewinding == nil, landing == nil, shown >= MapHeardPillMotion.handover else { return }
        value = 0
        velocity = 0
        floor = MapHeardPillMotion.handover
        catchingUp = true
    }

    func start(_ onFrame: @escaping (Double) -> Void) {
        self.onFrame = onFrame
        guard link == nil else { return }
        let target = MapHeardPillRiderTick(self)
        let link = CADisplayLink(target: target, selector: #selector(MapHeardPillRiderTick.tick(_:)))
        link.add(to: .main, forMode: .common)
        self.link = link
        last = nil
    }

    /// At rest: the pill keeps to its face for `seconds` — the face's
    /// springs settle after an arrival (a heard media grows to its size),
    /// and a pill placed once would be left inside it.
    func hold(for seconds: Double, _ onFrame: @escaping (Double) -> Void) {
        guard rewinding == nil, landing == nil, link == nil || holdUntil != nil else { return }
        value = 0
        goal = 0
        velocity = 0
        catchingUp = false
        floor = nil
        onEnd = nil
        holdUntil = CACurrentMediaTime() + seconds
        start(onFrame)
    }

    /// A short release: back to the heard face in the faces' rewind, then
    /// `then`.
    func rewind(then: @escaping () -> Void) {
        guard link != nil else { return then() }
        onEnd = then
        holdUntil = nil
        landing = nil
        rewinding = (shown, CACurrentMediaTime())
        catchingUp = false
        floor = nil
    }

    /// A step lands: from where the ride is to the end, on the faces' own
    /// landing spring (their scale's), then `then`.
    func land(_ onFrame: @escaping (Double) -> Void, then: @escaping () -> Void) {
        if link == nil || holdUntil != nil {
            value = 0
            velocity = 0
        } else {
            value = shown
        }
        catchingUp = false
        floor = nil
        holdUntil = nil
        rewinding = nil
        onEnd = then
        let config = MapFaceSpringConfig.default
        var spring = MapFaceSpring(response: config.response, damping: config.scaleDamping, value: value)
        spring.retarget(1, at: CACurrentMediaTime())
        landing = spring
        start(onFrame)
    }

    /// A long press asks for the menu during a rewind or a landing (#2948):
    /// the ride takes its last frame now — on the heard face after a rewind,
    /// on the new one after a landing — and ends, the pill at rest.
    func settleNow() {
        if landing != nil {
            onFrame?(1)
        } else if rewinding != nil {
            onFrame?(0)
        } else {
            return
        }
        finish()
    }

    func stop() {
        link?.invalidate()
        link = nil
        rewinding = nil
        landing = nil
        holdUntil = nil
        onEnd = nil
        velocity = 0
        value = 0
        goal = 0
        catchingUp = false
        floor = nil
    }

    /// Ends the ride and runs what waited for its end.
    private func finish() {
        let end = onEnd
        stop()
        end?()
    }

    /// One frame at `now` (the display link's; the tests' own clock).
    func tick(_ now: CFTimeInterval) {
        defer { last = now }
        if let holdUntil {
            onFrame?(0)
            if now >= holdUntil { stop() }
            return
        }
        if let landing {
            value = landing.evaluate(at: now).value
            onFrame?(min(value, 1))
            if landing.isSettled(at: now, tolerance: Self.settled) { finish() }
            return
        }
        if let rewinding {
            guard let back = MapStepScrub.rewound(from: rewinding.from, to: 0, elapsed: now - rewinding.start) else {
                onFrame?(0)
                return finish()
            }
            value = back
        } else {
            let response = catchingUp ? MapStepScrub.catchUpResponse : MapStepScrub.followResponse
            (value, velocity) = MapStepScrub.follow(
                value: value, velocity: velocity, goal: goal, dt: now - (last ?? now), response: response
            )
            if catchingUp, abs(value - goal) < MapStepScrub.caughtUp {
                catchingUp = false
                floor = nil
            }
        }
        onFrame?(shown)
    }

    /// Within this of its end and nearly still, a landing is over.
    static let settled = 0.004
}

/// The link's target, weak: a rider gone stops its link.
private final class MapHeardPillRiderTick: NSObject {
    weak var rider: MapHeardPillRider?
    init(_ rider: MapHeardPillRider) { self.rider = rider }
    @MainActor @objc func tick(_ link: CADisplayLink) {
        guard let rider else { return link.invalidate() }
        rider.tick(link.timestamp)
    }
}
