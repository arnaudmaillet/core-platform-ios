import CoreGraphics
import Foundation

// The organic ring (#2863, the owner 2026-12-12): petals on one ring at the
// same distance from the dot look mechanical. Each petal but the anchor
// stands a little farther out on its own ray, by a reach seeded from its
// post's id, and a petal that would cover what is in the way slides along
// its ray, within the band, to the spot that clears it.

extension PlacementSpread {
    /// Where an odd place round the ring (the first after the anchor, the
    /// third…) stands in the band: its outer part.
    static let outerReach = 0.6...1.0
    /// Where an even place stands in the band: its inner part, never on the
    /// radius, so the anchor stays the closest.
    static let innerReach = 0.1...0.4

    /// How far into the band past the ring's radius the petal `id` at
    /// `index` round the ring (the anchor 0) stands, 0…1: the anchor on the
    /// radius; the others out and in by turns (`outerReach`, `innerReach`),
    /// each where its own seed puts it there. The same id at the same place
    /// stands at the same reach on every frame, zoom and lay.
    static func reach(of id: String, at index: Int) -> Double {
        guard index > 0 else { return 0 }
        let range = index % 2 == 1 ? outerReach : innerReach
        return range.lowerBound + (range.upperBound - range.lowerBound) * seed(of: id)
    }

    /// `id`'s seed, 0..<1: FNV-1a over its UTF-8, finalised, its high bits.
    ///
    /// ⚠️ NOT `hashValue`: Swift seeds `Hasher` per launch, and a petal would
    /// stand elsewhere on every launch. ⚠️ FINALISED: FNV-1a's low bits barely
    /// move between ids that differ only in their last characters.
    static func seed(of id: String) -> Double {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in id.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        hash ^= hash >> 33
        hash = hash &* 0xff51_afd7_ed55_8ccd
        hash ^= hash >> 33
        return Double(hash >> 11) / Double(UInt64(1) << 53)
    }

    /// The stops a petal tries along its ray, between the radius and the
    /// band's far edge.
    static let rayStops = 16

    /// The distances from the dot a petal may stand at along its ray, the
    /// nearest `target` first: `target` (kept in the band), then the band
    /// from `radius` to `radius × (1 + band)` in `rayStops` steps; between
    /// two as near, the first in that order.
    static func rayRadii(target: Double, radius: Double, band: Double) -> [Double] {
        let far = radius * (1 + max(band, 0))
        let aim = min(max(target, radius), far)
        var radii = [aim]
        for stop in 0...rayStops {
            radii.append(radius + (far - radius) * Double(stop) / Double(rayStops))
        }
        let ranked = radii.enumerated().sorted { lhs, rhs in
            let left = abs(lhs.element - aim)
            let right = abs(rhs.element - aim)
            if abs(left - right) > 1e-9 { return left < right }
            return lhs.offset < rhs.offset
        }
        return ranked.map(\.element)
    }

    /// `ring`'s petals (`ids`, the anchor first) each on its own ray from
    /// the dot: the anchor on the ring's radius; every other at its reach
    /// (`reach`) into `band` — or, where `allowed` refuses it (another face,
    /// the chrome, the border, the sea), at the nearest distance along its
    /// ray within the band that `allowed` takes, still `gap` from the petals
    /// before it and `clearance` from the dot's edge. Angles never change.
    /// Nil: the anchor, or a petal, finds no such spot (the caller turns the
    /// ring, packs it into an arc, or drops a petal). Pure.
    static func organic(
        _ ring: Ring, ids: [String], petals: [Outline], band: Double, gap: Double, clearance: Double,
        dot: Double = dotDiameter / 2, allowed: (_ index: Int, _ spot: CGVector) -> Bool
    ) -> [CGVector]? {
        guard !petals.isEmpty, ids.count == petals.count, ring.angles.count == petals.count else { return nil }
        let anchor = spot(angle: ring.angles[0], radius: ring.radius)
        guard allowed(0, anchor) else { return nil }
        var spots = [anchor]
        for index in petals.indices.dropFirst() {
            let target = ring.radius * (1 + band * reach(of: ids[index], at: index))
            var found: CGVector?
            for radius in rayRadii(target: target, radius: ring.radius, band: band) {
                let candidate = spot(angle: ring.angles[index], radius: radius)
                guard dotGap(petals[index], at: candidate, dot: dot) >= clearance - 1e-6 else { continue }
                let apart = spots.indices.allSatisfy { other in
                    Self.gap(petals[other], at: spots[other], petals[index], at: candidate) >= gap - 1e-6
                }
                guard apart, allowed(index, candidate) else { continue }
                found = candidate
                break
            }
            guard let found else { return nil }
            spots.append(found)
        }
        return spots
    }
}
