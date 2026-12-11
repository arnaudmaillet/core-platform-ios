import Foundation

/// The swipe's target, lifted (#2832, `-map-swipe-target`): which face, and
/// how far each face is lifted now, 0…1 — the target rising to 1, the one it
/// left settling back to 0, softly, frame by frame. The faces' shader draws
/// the level as a soft shadow; the model grows the face by it
/// (`MapSnappedAimTuning.liftScale`, none under Reduce Motion). Pure.
struct MapFaceLifts: Equatable {
    /// The face the swipe aims at; nil, none.
    var target: String?
    private(set) var levels: [String: Float] = [:]

    /// How much of the way it goes each 60 Hz frame: a quick, soft spring.
    static let follow: Float = 0.3

    /// How lifted `id` is now.
    func level(of id: String) -> Float { levels[id] ?? 0 }

    /// Whether a level still moves.
    var isMoving: Bool {
        if let target, level(of: target) < 1 { return true }
        return levels.contains { $0.key != target && $0.value > 0 }
    }

    /// One frame, `elapsed` seconds after the last.
    mutating func step(elapsed: Double) {
        let frames = Float(max(0, min(elapsed, 0.25)) * 60)
        let share = 1 - pow(1 - Self.follow, frames)
        if let target, levels[target] == nil { levels[target] = 0 }
        for (id, level) in levels {
            let goal: Float = id == target ? 1 : 0
            let next = level + (goal - level) * share
            levels[id] = abs(goal - next) < 0.002 ? goal : next
        }
        levels = levels.filter { $0.value > 0 || $0.key == target }
    }
}
