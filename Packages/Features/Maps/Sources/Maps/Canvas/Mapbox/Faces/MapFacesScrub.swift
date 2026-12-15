import Foundation

/// The faces' half of the scrubbed step (#2931, the MVP's `-map-mvp`): which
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
    mutating func follow(
        _ finals: [String: Double], progress: Double, lifted: String?, at now: Double, base: (String) -> Double?
    ) {
        for (id, phase) in phases where finals[id] == nil {
            guard case .following = phase, let from = base(id).flatMap({ diameter(of: id, base: $0, at: now) }) else {
                continue
            }
            phases[id] = .rewinding(from: from, start: now, weight: shapeWeight(of: id, at: now) ?? 0)
        }
        for (id, final) in finals {
            switch phases[id] {
            case .following(_, let shown, let velocity):
                phases[id] = .following(final: final, progress: shown, velocity: velocity)
            default:
                // A face joining (or caught mid-rewind) starts from where it
                // is drawn, and springs from there.
                let start = base(id).flatMap { own in
                    diameter(of: id, base: own, at: now).map { Self.fraction(of: $0, from: own, toward: final) }
                } ?? 0
                phases[id] = .following(final: final, progress: start, velocity: 0)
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
        liftedID = nil
    }

    /// The diameter `id` draws at now, its own springs at `base`; nil: its
    /// own.
    func diameter(of id: String, base: Double, at now: Double) -> Double? {
        switch phases[id] {
        case .following(let final, let progress, _):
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
                let (shown, speed) = MapStepScrub.follow(value: progress, velocity: velocity, goal: goal, dt: dt)
                phases[id] = .following(final: final, progress: shown, velocity: speed)
            case .rewinding(_, let start, _):
                if now - start >= MapStepScrub.rewindDuration { phases[id] = nil }
            }
        }
        if let lifted = liftedID, phases[lifted] == nil { liftedID = nil }
    }

    /// How far from `own` toward `final` a face drawn at `drawn` is.
    private static func fraction(of drawn: Double, from own: Double, toward final: Double) -> Double {
        let span = final - own
        guard abs(span) > 0.01 else { return 0 }
        return min(max((drawn - own) / span, 0), 1 + MapStepScrub.overshoot)
    }
}
