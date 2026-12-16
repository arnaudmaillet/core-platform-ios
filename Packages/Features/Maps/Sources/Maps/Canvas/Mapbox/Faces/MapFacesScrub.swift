import Foundation

/// The faces' half of the scrubbed step (#2931, the MVP): which
/// faces follow the finger or rewind, and how far along each is — the size
/// it draws at (a visual scale over its springs) and the weight of its shape
/// and place morph (`MapFacesScene+Scrub`). A committed step leaves the
/// scrub at once: each face's springs take over from what it draws
/// (`MapFacesModel.bakeVisual`). Sizes are diameters in points; `base` is
/// what the face's own springs draw now. Pure, stepped each frame by
/// `MapFacesScene`.
struct MapFacesScrub: Equatable {
    enum Phase: Equatable {
        /// With the finger: from its own size toward `final` by `progress`,
        /// which springs toward the finger's (`goal`) at `velocity` — the
        /// pan's raw values never reach a face.
        case following(final: Double, progress: Double, velocity: Double)
        /// Back to its own size from `from`, over the fixed rewind; its shape
        /// back from `weight` of the way to its final one.
        case rewinding(from: Double, start: Double, weight: Double)
    }

    private(set) var phases: [String: Phase] = [:]
    /// The face growing with the finger: drawn over the others.
    private(set) var liftedID: String?
    /// Where the finger is along the step: what the following faces spring
    /// toward.
    private(set) var goal: Double = 0
    /// The last frame's time: the follow's clock.
    private var lastStep: Double?
    /// The faces that joined far behind the finger and catch up with it on
    /// the faces' own spring (`MapStepScrub.catchUpResponse`), not the
    /// finger's: a face the aim turns to mid-slide grows into it (#2948).
    private(set) var catchingUp: Set<String> = []

    /// Whether anything scrubs or rewinds.
    var isActive: Bool { !phases.isEmpty }

    /// Whether a face moves on its own clock (a rewind, the follow catching
    /// up with the finger): the map draws frames for it.
    var isMoving: Bool {
        phases.values.contains {
            guard case .following(_, let progress, let velocity) = $0 else { return true }
            return abs(progress - goal) > 0.001 || abs(velocity) > 0.01
        }
    }

    /// The finger now: the faces in `finals` follow it toward their size at
    /// `progress`; a face that followed and is no longer named rewinds from
    /// where it is. `lifted` grows over the others.
    ///
    /// ⚠️ THE CLOCK RUNS TO NOW FIRST, ON THE FINGER AS IT WAS (#2948): no
    /// frame is drawn while the finger rests (at a turn, say), and the next
    /// frame's step took that whole rest — up to the follow's 0.1 s cap — at
    /// once toward the new goal: a jump. A face joining far behind the
    /// finger catches up (`MapStepScrub.catchUpGap`).
    mutating func follow(
        _ finals: [String: Double], progress: Double, lifted: String?, at now: Double, base: (String) -> Double?
    ) {
        step(at: now)
        for (id, phase) in phases where finals[id] == nil {
            guard case .following = phase, let from = base(id).flatMap({ diameter(of: id, base: $0, at: now) }) else {
                continue
            }
            phases[id] = .rewinding(from: from, start: now, weight: shapeWeight(of: id, at: now) ?? 0)
            catchingUp.remove(id)
        }
        for (id, final) in finals {
            if case .following(let was, let shown, let velocity) = phases[id], abs(was - final) < Self.sameFinal {
                phases[id] = .following(final: final, progress: shown, velocity: velocity)
                continue
            }
            // A face joining (or caught mid-rewind) starts from where it is
            // drawn, and springs from there. ⚠️ So does one that followed
            // toward another size (#2948, measured on the simulator): a
            // neighbour making room that becomes the target kept its progress
            // toward its new, heard size — 48 → 72 pt in one frame.
            let start = base(id).flatMap { own in
                diameter(of: id, base: own, at: now).map { Self.fraction(of: $0, from: own, toward: final) }
            } ?? 0
            phases[id] = .following(final: final, progress: start, velocity: 0)
            if abs(progress - start) > MapStepScrub.catchUpGap {
                catchingUp.insert(id)
            } else {
                catchingUp.remove(id)
            }
        }
        goal = progress
        if lastStep == nil { lastStep = now }
        liftedID = lifted
    }

    /// The finger lifts short of the step: every following face rewinds
    /// from where it is drawn. (Past it the scene bakes what each face draws
    /// into its springs and drops the scrub.)
    mutating func release(at now: Double, base: (String) -> Double?) {
        for (id, phase) in phases {
            guard case .following = phase,
                  let from = base(id).flatMap({ diameter(of: id, base: $0, at: now) }) else { continue }
            phases[id] = .rewinding(from: from, start: now, weight: shapeWeight(of: id, at: now) ?? 0)
        }
        catchingUp = []
        liftedID = nil
    }

    /// The diameter `id` draws at now, its own springs at `base`; nil: its
    /// own.
    func diameter(of id: String, base: Double, at now: Double) -> Double? {
        switch phases[id] {
        case .following(let final, let progress, _):
            // Under 0: drawn past its own size, away from its final one —
            // a face re-based from where it was drawn (a neighbour that
            // shrank to make room, now the target) — on the line through it.
            guard progress >= 0 else { return base + (final - base) * progress }
            return final >= base
                ? MapStepScrub.grown(own: base, heard: final, progress: progress)
                : MapStepScrub.shrunk(heard: base, rank: final, progress: progress)
        case .rewinding(let from, let start, _):
            return MapStepScrub.rewound(from: from, to: base, elapsed: now - start)
        case nil:
            return nil
        }
    }

    /// How far `id`'s shape is from its own toward the one it takes after
    /// the step, 0…1 — the size's own progress, so the two morph as one;
    /// nil: its own.
    func shapeWeight(of id: String, at now: Double) -> Double? {
        switch phases[id] {
        case .following(_, let progress, _):
            return min(max(progress, 0), 1)
        case .rewinding(_, let start, let weight):
            return MapStepScrub.rewound(from: weight, to: 0, elapsed: now - start)
        case nil:
            return nil
        }
    }

    /// One frame: the following faces spring toward the finger; a rewind
    /// over lets the face go.
    mutating func step(at now: Double) {
        let dt = lastStep.map { now - $0 } ?? 0
        lastStep = phases.isEmpty ? nil : now
        for (id, phase) in phases {
            switch phase {
            case .following(let final, let progress, let velocity):
                let catching = catchingUp.contains(id)
                let (shown, speed) = MapStepScrub.follow(
                    value: progress, velocity: velocity, goal: goal, dt: dt,
                    response: catching ? MapStepScrub.catchUpResponse : MapStepScrub.followResponse
                )
                phases[id] = .following(final: final, progress: shown, velocity: speed)
                if catching, abs(shown - goal) < MapStepScrub.caughtUp { catchingUp.remove(id) }
            case .rewinding(_, let start, _):
                if now - start >= MapStepScrub.rewindDuration {
                    phases[id] = nil
                    catchingUp.remove(id)
                }
            }
        }
        if let lifted = liftedID, phases[lifted] == nil { liftedID = nil }
    }

    /// A face's final size changed by less than this (points) keeps its
    /// progress: the layout ahead settling, not another size.
    static let sameFinal = 0.5

    /// How far from `own` toward `final` a face drawn at `drawn` is.
    private static func fraction(of drawn: Double, from own: Double, toward final: Double) -> Double {
        let span = final - own
        guard abs(span) > 0.01 else { return 0 }
        return min(max((drawn - own) / span, -1), 1 + MapStepScrub.overshoot)
    }
}
