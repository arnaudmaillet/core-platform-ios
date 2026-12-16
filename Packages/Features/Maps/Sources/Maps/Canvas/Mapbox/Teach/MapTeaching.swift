import CoreGraphics
import Foundation

// The map teaches by playing it (#2940, the UX review's A6): never a
// tutorial screen (World 1-1, Portal), and a prompt only when the viewer can
// act (Fogg). One thing at a time: the step first, once — a ghost thumb on
// the heard post after a few idle seconds, the faces scrubbing under it as
// under a finger, then rewinding; the edge zoom's glow only once the viewer
// has pinched a few times (`MapEdgeZoomHint.pinched`). Nothing else is
// taught (the double tap, the long press, the row). Pure: the teacher
// (`MapGhostTeacher`) plays what these decide.

/// What the map has taught, kept across launches (#2940): plain
/// preferences, like the edge zoom's hint (`MapEdgeZoomHint`).
struct MapTeachingMarks {
    /// The ghost thumb has shown (or its Reduce Motion caption).
    static let ghostShownKey = "maps.teach.ghostShown"
    /// The viewer has stepped on their own: the ghost is never owed again.
    static let steppedKey = "maps.teach.stepped"

    let defaults: UserDefaults

    /// Whether the ghost thumb is still owed: never shown, and the viewer
    /// never stepped.
    var ghostOwed: Bool {
        !defaults.bool(forKey: Self.ghostShownKey) && !defaults.bool(forKey: Self.steppedKey)
    }

    func ghostShown() {
        defaults.set(true, forKey: Self.ghostShownKey)
    }

    /// The viewer stepped: the ghost is never owed again.
    func stepped() {
        guard !defaults.bool(forKey: Self.steppedKey) else { return }
        defaults.set(true, forKey: Self.steppedKey)
    }

    /// Every "shown once" mark forgotten (the debug dashboard, to try them
    /// again): the ghost and the edge zoom's hint are owed again, the
    /// pinches counted from none.
    func reset() {
        for key in [Self.ghostShownKey, Self.steppedKey, MapEdgeZoomHint.key, MapEdgeZoomHint.pinchesKey] {
            defaults.removeObject(forKey: key)
        }
    }
}

/// The ghost thumb's lesson (#2940): once ever, after `idleDelay` seconds
/// without a touch on the map's screen, never after a step of the viewer's
/// own, stopped at once by any touch.
struct MapGhostLesson: Equatable {
    enum Phase: Equatable {
        /// Owed: it shows once the map has been left alone long enough.
        case waiting
        /// The ghost slides (or its caption shows).
        case playing
        /// Shown, or never owed again: nothing more.
        case over
    }

    /// The seconds without a touch before the ghost comes.
    static let idleDelay: TimeInterval = 4

    private(set) var phase: Phase
    /// Since when nobody has touched the screen; nil while a finger is down
    /// or the map is not seen.
    private(set) var idleSince: TimeInterval?

    init(owed: Bool) {
        phase = owed ? .waiting : .over
    }

    /// When the ghost is due; nil while it is not waiting, a finger is down
    /// or the map is not seen.
    var dueAt: TimeInterval? {
        guard phase == .waiting, let idleSince else { return nil }
        return idleSince + Self.idleDelay
    }

    /// Whether the ghost may start at `now`.
    func isDue(at now: TimeInterval) -> Bool {
        dueAt.map { now >= $0 } ?? false
    }

    /// The map is seen from `now`: the idle clock runs.
    mutating func shown(at now: TimeInterval) {
        guard phase == .waiting else { return }
        idleSince = now
    }

    /// The map is left: the clock stops. True when a ghost playing stops.
    mutating func hidden() -> Bool {
        idleSince = nil
        return stopPlaying()
    }

    /// A finger lands anywhere on the screen: the clock stops till every
    /// finger lifts. True when a ghost playing stops — at once.
    mutating func touchDown() -> Bool {
        idleSince = nil
        return stopPlaying()
    }

    /// Every finger lifted at `now`: the clock runs again.
    mutating func touchUp(at now: TimeInterval) {
        guard phase == .waiting else { return }
        idleSince = now
    }

    /// The viewer stepped on their own: never a ghost now. True when one
    /// playing stops.
    mutating func stepped() -> Bool {
        idleSince = nil
        let stopped = stopPlaying()
        phase = .over
        return stopped
    }

    /// The marks were forgotten (the debug dashboard): owed again.
    mutating func owedAgain(at now: TimeInterval) {
        guard phase == .over else { return }
        phase = .waiting
        idleSince = now
    }

    /// It starts: shown once, ever.
    mutating func start() {
        phase = .playing
        idleSince = nil
    }

    /// It played to its end.
    mutating func finished() {
        guard phase == .playing else { return }
        phase = .over
    }

    private mutating func stopPlaying() -> Bool {
        guard phase == .playing else { return false }
        phase = .over
        return true
    }
}

/// How the ghost's lesson shows (#2940).
enum MapGhostForm: Equatable {
    /// The translucent thumb slides, the faces scrubbing under it.
    case thumb
    /// Reduce Motion: no moving thumb, no scrub — one glass line instead.
    case caption

    /// The caption's words.
    static let words = "Slide to the next post"
    /// How long the caption stays, in seconds.
    static let captionShowing: TimeInterval = 3

    /// VoiceOver: nothing new (its "Posts" rotor already steps); Reduce
    /// Motion: the caption; else the thumb.
    static func choose(reducesMotion: Bool, voiceOver: Bool) -> MapGhostForm? {
        guard !voiceOver else { return nil }
        return reducesMotion ? .caption : .thumb
    }
}

/// Where the ghost thumb goes (#2940): from the heard face, the way a real
/// finger would slide to step onto the nearest face — toward it when the
/// swipe points the way (#2982), away from it with the drag
/// (`MapSwipeClassifier.fingerWay`).
struct MapGhostRoute: Equatable {
    /// The heard face's centre, where the thumb lands.
    let origin: CGPoint
    /// The finger's way, a unit vector.
    let way: CGVector
    /// The face the step would land on.
    let neighbour: String

    /// From `heard` among `candidates` (the faces drawn): nil when no other
    /// face stands apart from it. `pointsTheWay`: the navigator's.
    static func toward(
        nearestTo heard: MapSnappedPick.Candidate, among candidates: [MapSnappedPick.Candidate],
        pointsTheWay: Bool = MapSnappedNavTuning.standard.pointsTheWay
    ) -> MapGhostRoute? {
        let others = candidates.filter { $0.id != heard.id }.map { candidate in
            (candidate, hypot(candidate.centre.x - heard.centre.x, candidate.centre.y - heard.centre.y))
        }
        guard let (nearest, distance) = others.min(by: { $0.1 < $1.1 }), distance > 1 else { return nil }
        let step = CGVector(
            dx: (nearest.centre.x - heard.centre.x) / distance, dy: (nearest.centre.y - heard.centre.y) / distance
        )
        let way = MapSwipeClassifier.fingerWay(forStep: step, pointsTheWay: pointsTheWay)
        return MapGhostRoute(origin: heard.centre, way: way, neighbour: nearest.id)
    }

    /// The finger's translation `distance` points along the way.
    func translation(_ distance: CGFloat) -> CGVector {
        CGVector(dx: way.dx * distance, dy: way.dy * distance)
    }
}

/// The ghost thumb's motion (#2940), seconds from its start: it comes and
/// presses on the heard face, slides to just short of the scrub's reach,
/// holds a beat, then lifts — the faces rewinding in the scrub's own
/// rewind. It never reaches the reach: no tick, never a step.
enum MapGhostPath {
    enum Stage: Equatable {
        case appearing, sliding, holding, lifting, done
    }

    static let appear: TimeInterval = 0.35
    static let slide: TimeInterval = 1.1
    static let hold: TimeInterval = 0.3
    /// The thumb's lift; the faces rewind in `MapStepScrub.rewindDuration`.
    static let lift: TimeInterval = 0.3
    static let duration = appear + slide + hold + lift
    /// How far short of the reach the slide stops, in points.
    static let shortOfReach: CGFloat = 12
    /// The slide's end: the scrub well along, its reach never crossed.
    static let peak = MapStepScrub.reach - shortOfReach
    /// The thumb's side, in points: a fingertip's.
    static let side: CGFloat = 46

    static func stage(at time: TimeInterval) -> Stage {
        if time < appear { return .appearing }
        if time < appear + slide { return .sliding }
        if time < appear + slide + hold { return .holding }
        if time < duration { return .lifting }
        return .done
    }

    /// How far the ghost finger has slid at `time`: none while it comes,
    /// eased in and out to `peak`, held there through the lift (the faces
    /// rewind from the release, not with the thumb).
    static func distance(at time: TimeInterval) -> CGFloat {
        let fraction = min(max((time - appear) / slide, 0), 1)
        let eased = fraction * fraction * (3 - 2 * fraction)
        return peak * CGFloat(eased)
    }

    /// The thumb's opacity and scale at `time`: it fades in pressing down
    /// (from a little larger), then rises and fades out as it lifts.
    static func look(at time: TimeInterval) -> (alpha: Double, scale: Double) {
        switch stage(at: time) {
        case .appearing:
            let fraction = max(time, 0) / appear
            return (fraction, 1.2 - 0.2 * fraction)
        case .sliding, .holding:
            return (1, 1)
        case .lifting:
            let fraction = (time - appear - slide - hold) / lift
            return (1 - fraction, 1 + 0.15 * fraction)
        case .done:
            return (0, 1.15)
        }
    }
}
