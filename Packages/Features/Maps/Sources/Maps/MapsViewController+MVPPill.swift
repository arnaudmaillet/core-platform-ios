import QuartzCore
import UIKit

/// What the swipe and the steps tell the heard pill (#2948), from the
/// canvas: the swipe's shown progress and the face it grows (#2931), its
/// release, a step.
enum MapHeardPillCue: Equatable {
    case scrub(Double, target: String?)
    case scrubEnded(commits: Bool)
    case stepped
}

// The heard pill follows the swipe (#2948, `MapHeardPillMotion`): it leaves
// the heard face as the slide starts and comes in under the target face as
// that face grows, its words the target's before it shows; released short it
// goes back with the faces' rewind; a step carries it along the faces'
// landing. Every frame it stands under the face it is on, where that face is
// drawn now.

extension MapsViewController {
    /// The canvas's swipe and steps reach the pill, once (`installMVPPeople`).
    func wireHeardPillMotion() {
        (canvas as? MapboxCanvas)?.onHeardPillCue = { [weak self] cue in self?.heardPillCue(cue) }
        if let pill = mvp.heardPill { wireHeardMenuLift(pill) }
    }

    func heardPillCue(_ cue: MapHeardPillCue) {
        switch cue {
        case .scrub(let progress, let target):
            if let target, mvp.pillMotion.allowsMenu || mvp.pillMotion.isStepping { aimPill(at: target) }
            mvp.pillRider.follow(progress)
            playPill(mvp.pillMotion.scrub(progress))
        case .scrubEnded(let commits):
            playPill(mvp.pillMotion.scrubEnded(commits: commits))
        case .stepped:
            playPill(mvp.pillMotion.stepStarted())
        }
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
        // from there unseen, and comes on the new one with its growth.
        if mvp.pillTarget != nil, mvp.pillOnTarget { mvp.heardPill?.settlePresence(whole: false) }
        mvp.pillTarget = (id, nil)
        mvp.pillOnTarget = false
    }

    /// One frame of the ride: during a step, the pill where the progress
    /// puts it — leaving the heard face, unseen, or arriving under the
    /// target — under that face as it is drawn now; at rest, under its face.
    func ridePill(progress: Double) {
        guard let pill = mvp.heardPill, let mapbox = canvas as? MapboxCanvas else { return }
        let reduceMotion = UIAccessibility.isReduceMotionEnabled
        guard mvp.pillMotion.isStepping else {
            if let face = pillFaceFrame(mapbox, id: mvp.pillFaceID) { standPill(pill, under: face) }
            return
        }
        let presence = MapHeardPillMotion.presence(progress: progress)
        guard presence.onTarget else {
            if mvp.pillOnTarget { pillChangesFace(pill, toTarget: false) }
            // A pill that was not shown as the step began shows nothing here.
            guard let face = pillFaceFrame(mapbox, id: mvp.pillFaceID) else { return }
            standPill(pill, under: face)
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
        guard let target = mvp.pillTarget, target.post != nil, let face = pillFaceFrame(mapbox, id: target.id) else {
            // No target yet (a flick's focus comes a moment later), no face
            // drawn for it (off the screen), or no author to name: nothing
            // shows until there is.
            pill.settlePresence(whole: false)
            return
        }
        standPill(pill, under: face)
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
        let shown = landing ? mvp.pillOnTarget && mvp.pillTarget?.post != nil : true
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

    /// The pill under `face` (above it near the row), its menu opening away
    /// from the face (#2948).
    func standPill(_ pill: MapHeardPillView, under face: CGRect) {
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
    private var rewinding: (from: Double, start: CFTimeInterval)?
    private var landing: MapFaceSpring?
    private var holdUntil: CFTimeInterval?
    private var last: CFTimeInterval?
    private var link: CADisplayLink?
    private var onFrame: ((Double) -> Void)?
    private var onEnd: (() -> Void)?

    var isRunning: Bool { link != nil }

    /// The swipe's progress now: the ride eases toward it.
    func follow(_ progress: Double) {
        if link == nil, rewinding == nil { value = progress }
        goal = progress
        rewinding = nil
        landing = nil
        holdUntil = nil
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
        rewinding = (value, CACurrentMediaTime())
    }

    /// A step lands: from where the ride is to the end, on the faces' own
    /// landing spring (their scale's), then `then`.
    func land(_ onFrame: @escaping (Double) -> Void, then: @escaping () -> Void) {
        if link == nil || holdUntil != nil {
            value = 0
            velocity = 0
        }
        holdUntil = nil
        rewinding = nil
        onEnd = then
        let config = MapFaceSpringConfig.default
        var spring = MapFaceSpring(response: config.response, damping: config.scaleDamping, value: value)
        spring.retarget(1, at: CACurrentMediaTime())
        landing = spring
        start(onFrame)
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
    }

    /// Ends the ride and runs what waited for its end.
    private func finish() {
        let end = onEnd
        stop()
        end?()
    }

    fileprivate func tick(_ now: CFTimeInterval) {
        defer { last = now }
        if let holdUntil {
            onFrame?(0)
            if now >= holdUntil { stop() }
            return
        }
        if let landing {
            let shown = landing.evaluate(at: now)
            value = shown.value
            onFrame?(min(value, 1))
            if landing.isSettled(at: now, tolerance: Self.settled) { finish() }
            return
        }
        if let rewinding {
            guard let shown = MapStepScrub.rewound(from: rewinding.from, to: 0, elapsed: now - rewinding.start) else {
                onFrame?(0)
                return finish()
            }
            value = shown
        } else {
            (value, velocity) = MapStepScrub.follow(value: value, velocity: velocity, goal: goal, dt: now - (last ?? now))
        }
        onFrame?(value)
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
