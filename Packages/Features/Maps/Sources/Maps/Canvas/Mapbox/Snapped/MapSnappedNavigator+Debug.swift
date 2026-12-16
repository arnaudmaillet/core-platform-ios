// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
import Foundation

/// What the navigator tells the debug overlay (#2981): the swipe, its aim,
/// its release, and each step with its way and its move. Read only: the
/// overlay never answers.
enum MapNavDebugEvent {
    /// How a swipe ended.
    enum Release {
        /// Past the reach, or projected past it: a step.
        case committed(distance: CGFloat, speed: CGFloat)
        /// A face grew, the release fell short: the faces rewound.
        case rewound(distance: CGFloat, speed: CGFloat)
        /// No face grew and the flick was neither quick nor long enough.
        case tooShort(distance: CGFloat, speed: CGFloat)
        /// The swipe did nothing, and why.
        case cancelled(String)
    }

    /// Which way a step went.
    enum Way: Equatable {
        case new
        case back
        case forward
        /// Found by the reach's `probe`-th region (from 0).
        case reach(probe: Int)
        case rotor

        var text: String {
            switch self {
            case .new: "new"
            case .back: "back"
            case .forward: "forward"
            case .reach(let probe): "reach (region \(probe + 1))"
            case .rotor: "rotor"
            }
        }
    }

    /// One finger landed at `at` (the map view's points).
    case swipeBegan(at: CGPoint)
    case swipeMoved(at: CGPoint, translation: CGVector, speed: CGFloat)
    /// The face the swipe grows now (`target`, the aim's hysteresis held)
    /// and the ranking's best; nil, none.
    case aimed(target: String?, best: String?)
    case released(Release)
    /// A step towards face `to` (its `post`), with its camera `move`.
    case stepped(to: String?, post: String?, move: MapStepMove?, way: Way)
    /// Nothing that way within reach: `probes` regions asked, nearest first.
    case reaching(probes: Int)
    /// Nothing on the whole map: the rebound.
    case rebounded
    /// The halo went out: a free gesture.
    case wentFree
    /// Snapped again after a free move, on `focus`.
    case snappedAgain(focus: String?, why: String)
}

/// The debug overlay, as the navigator sees it (#2981).
@MainActor
protocol MapSnappedNavDebugObserving: AnyObject {
    func navigatorNoted(_ event: MapNavDebugEvent)
}

extension MapSnappedNavigator {
    /// What a flick `direction` would do from here (#2981's swipe reach):
    /// the navigator's own step, run without its effects — the new step's
    /// face (`plannedStep`), by the trail when it is the trail's
    /// (`plannedRetrace`, #2982); none, the map reaches farther.
    enum DebugPick: Equatable {
        case face(MapSnappedPick.Candidate)
        case retrace(MapStepTrail.Retrace, drawn: MapSnappedPick.Candidate?)
        case reach

        /// The face it lands on now, if drawn or held off the screen.
        var faceID: String? {
            switch self {
            case .face(let candidate): candidate.id
            case .retrace(let retrace, let drawn): drawn?.id ?? retrace.target.face
            case .reach: nil
            }
        }
    }

    /// `step(direction)`'s choice, from the same functions; nothing moves.
    /// `offScreen`: the faces off the screen, read once for a whole turn.
    func debugPick(
        _ direction: CGVector, candidates: [MapSnappedPick.Candidate],
        offScreen: (() -> [MapSnappedPick.Candidate])? = nil
    ) -> DebugPick {
        let face = plannedStep(direction, candidates: candidates, offScreen: offScreen)
        if let planned = plannedRetrace(direction, onto: face?.id) {
            return .retrace(planned.retrace, drawn: planned.drawn)
        }
        return face.map(DebugPick.face) ?? .reach
    }

    /// The step's ranking towards `direction`, each candidate with its
    /// distance, angle, stage and key (`MapSnappedAim.scored`): its first is
    /// `plannedStep`'s.
    func debugRanking(
        _ direction: CGVector, candidates: [MapSnappedPick.Candidate],
        offScreen: (() -> [MapSnappedPick.Candidate])? = nil
    ) -> [MapSnappedAim.Ranked] {
        MapSnappedAim.scored(
            from: aimOrigin(candidates), direction: direction, onScreen: candidates,
            offScreen: offScreen ?? { self.host.snappedOffscreenCandidates() },
            reach: tuning.offscreenReach * host.snappedViewSide, excluding: focusedID, seen: seen, tuning: tuning,
            whole: false
        )
    }

    func debugNote(_ event: @autoclosure () -> MapNavDebugEvent) {
        debugObserver?.navigatorNoted(event())
    }

    /// How a swipe ended, from what `fingerLifted` decided.
    static func debugRelease(
        commits: Bool, shown: Bool, abandoned: Bool, pressed: Bool, distance: CGFloat, speed: CGFloat
    ) -> MapNavDebugEvent.Release {
        if abandoned { return .cancelled("a second finger or a long press took it") }
        if pressed { return .cancelled("a long press holds the map") }
        if commits { return .committed(distance: distance, speed: speed) }
        return shown ? .rewound(distance: distance, speed: speed) : .tooShort(distance: distance, speed: speed)
    }
}
#endif
