import CoreGraphics
import Foundation

// A history of steps, like a browser's Back and Forward (#2924's device
// revision, the owner in chat 2026-12-15: "oui, les trois mouvements + la
// pile"). It replaces the one-step "a flick back returns":
//
// - a flick against the last step's way (within ±45°) goes back to the post
//   it left, with the same camera move backwards (#2923's revision 2: the
//   same pan, bell or cut); flicks back walk the trail post by post — only
//   when that post is the first face the finger points at (#2982, the
//   navigator decides): the way back never jumps over a face;
// - after going back, a flick the way the next step went goes forward
//   again; any other step drops what lay ahead, as a browser does;
// - the trail is the session's: a new visit starts a new one. The viewer's
//   own pan or zoom keeps it: the way back still returns, with a pan or a cut
//   from where the map now is.
//
// Pure: the navigator records the steps and asks it which way a flick goes.

struct MapStepTrail: Equatable {
    /// One end of a step: the face it was on, and its post.
    struct Spot: Equatable {
        let face: String?
        let post: MapSnappedReach.Post?
    }

    /// A step taken: from where, to where, its way on the screen, and the
    /// camera's move.
    struct Step: Equatable {
        let from: Spot
        let to: Spot
        let direction: CGVector
        let move: MapStepMove
    }

    /// A flick that retraces the trail: the step it walks, and which way.
    struct Retrace: Equatable {
        let step: Step
        let backwards: Bool

        /// Where it lands: the step's start going back, its end going
        /// forward.
        var target: Spot { backwards ? step.from : step.to }
    }

    /// The steps behind, the last at the end.
    private(set) var behind: [Step] = []
    /// The steps gone back over, the next at the end.
    private(set) var ahead: [Step] = []
    /// The viewer moved the map since the last step taken or retraced: the
    /// way back is chosen again from where the map is (a pan or a cut).
    private(set) var viewerMoved = false
    /// How far off the step's way (or its opposite) a flick still retraces
    /// it, in degrees.
    var cone: Double = 45

    /// A new step: on the trail, and what lay ahead dropped.
    mutating func record(_ step: Step) {
        behind.append(step)
        ahead.removeAll()
        viewerMoved = false
    }

    /// A step the trail cannot hold (the rotor's): what lay ahead dropped.
    mutating func dropAhead() {
        ahead.removeAll()
    }

    /// The viewer panned or zoomed the map.
    mutating func viewerMovedMap() {
        viewerMoved = true
    }

    /// A new visit: a new trail.
    mutating func reset() {
        behind.removeAll()
        ahead.removeAll()
        viewerMoved = false
    }

    /// What a flick `direction` retraces: back over the last step when it
    /// runs against that step's way, else forward over the next one when it
    /// runs that step's way; nil, a new step.
    func retrace(_ direction: CGVector) -> Retrace? {
        if let last = behind.last,
           Self.angle(direction, CGVector(dx: -last.direction.dx, dy: -last.direction.dy)) <= cone {
            return Retrace(step: last, backwards: true)
        }
        if let next = ahead.last, Self.angle(direction, next.direction) <= cone {
            return Retrace(step: next, backwards: false)
        }
        return nil
    }

    /// The move a retrace takes: the step's own move, backwards going back —
    /// when the camera is still where the trail left it; nil after the
    /// viewer's own move: chosen again from where the map is, with no bell.
    func move(for retrace: Retrace) -> MapStepMove? {
        guard !viewerMoved else { return nil }
        return retrace.backwards ? retrace.step.move.reversed : retrace.step.move
    }

    /// The retrace taken: the step moves to the other side.
    mutating func retraced(_ retrace: Retrace) {
        if retrace.backwards {
            guard let last = behind.popLast() else { return }
            ahead.append(last)
        } else {
            guard let next = ahead.popLast() else { return }
            behind.append(next)
        }
        viewerMoved = false
    }

    /// The angle between two ways on the screen, in degrees; 180 when
    /// either is none.
    static func angle(_ first: CGVector, _ second: CGVector) -> Double {
        let lengths = Double(hypot(first.dx, first.dy) * hypot(second.dx, second.dy))
        guard lengths > 0 else { return 180 }
        let cosine = Double(first.dx * second.dx + first.dy * second.dy) / lengths
        return acos(max(-1, min(1, cosine))) * 180 / .pi
    }
}
