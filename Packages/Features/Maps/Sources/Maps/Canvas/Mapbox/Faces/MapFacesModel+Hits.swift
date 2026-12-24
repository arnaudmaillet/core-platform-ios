import CoreGraphics
import Foundation

// What a tap lands on, and what the HUD counts, read from the faces drawn
// (#2628).

extension MapFacesModel {
    /// The smallest radius a tap reaches, in points: a 44-point target.
    static let minimumHitRadius = 22.0

    /// The face a tap at `point` lands on: the topmost face whose disc holds
    /// it; else the nearest face or dot within a 44-point target. A dot is a
    /// post with no room for its face: its tap opens the post as a face's
    /// does (#2628, 2026-11-30), but a face beside it wins. A rounded square
    /// (#2648) is hit anywhere inside it, its corners included.
    static func hitTest(_ point: CGPoint, in slots: [MapFaceSlot]) -> String? {
        let faces = slots.filter { !$0.isDot }
        for slot in faces where slot.contains(point) {
            return slot.id
        }
        var best: (id: String, distance: Double)?
        for slot in faces {
            let away = distance(slot.centre, point)
            guard away <= max(slot.radius, minimumHitRadius) else { continue }
            if best == nil || away < (best?.distance ?? .infinity) { best = (slot.id, away) }
        }
        if let best { return best.id }
        for slot in slots where slot.isDot {
            let away = distance(slot.centre, point)
            guard away <= minimumHitRadius else { continue }
            if best == nil || away < (best?.distance ?? .infinity) { best = (slot.id, away) }
        }
        return best?.id
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> Double {
        Double(hypot(lhs.x - rhs.x, lhs.y - rhs.y))
    }

    /// The faces drawn by shape (#2648), as the HUD and the logs print them:
    /// `shapes=c:…,s:…` (circle, rounded square).
    var shapeCounts: [MapFaceShape: Int] {
        var counts: [MapFaceShape: Int] = [:]
        for record in records.values where isDrawn(record) && record.tier != nil && record.current.dot < 0.5 {
            counts[record.shape, default: 0] += 1
        }
        return counts
    }

    /// What the HUD counts: faces and dots drawn, and how many move.
    var counts: (faces: Int, dots: Int, moving: Int) {
        var faces = 0
        var dots = 0
        for record in records.values where isDrawn(record) && record.tier != nil {
            if record.current.dot < 0.5 { faces += 1 } else { dots += 1 }
        }
        return (faces, dots, active.count)
    }
}
