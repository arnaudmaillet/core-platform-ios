import CoreGraphics
import Foundation

// The organic ring (#2863, the owner's construction rule 2, 2026-12-12): the
// bigger a petal, the farther it stands from the dot, `d = d0 + k·R`, so its
// branch stays thin over a long way and flares late (rule 3's flare power
// grows with the branch's length). Petals of one size would stand on one
// ring, which looks mechanical: each petal but the anchor stands a little in
// from its distance, by a share seeded from its post's id, and a petal that
// would cover what is in the way slides in along its ray, down to the
// packed ring, to the spot that clears it.

extension PlacementSpread {
    /// The owner's rule 2: a petal of size R stands `offset + slope · R`
    /// points from the dot.
    struct DistanceRule: Sendable, Equatable {
        /// d0, in points.
        var offset: Double
        /// k: how much farther a petal stands per point of its size. A ratio.
        var slope: Double

        /// The owner's: d0 his 85 px at `MapFlowerBranch.unit` (1.2 pt per
        /// px, the mapping rules 3 and 4 use), 102 pt; k his 2.2 as is. A
        /// 48 pt petal stands 155 pt from the dot (d/R 6.45, his 20 px
        /// leaf's), an 88 pt top 199 pt (4.5), the heard media's 4:5 263 pt
        /// (3.6, his 66 px leaf's 3.5).
        static let owners = DistanceRule(offset: 85 * MapFlowerBranch.unit, slope: 2.2)

        /// `outline`'s distance from the dot, in points: `offset + slope ·
        /// size(of: outline)`.
        func distance(of outline: Outline) -> Double {
            offset + slope * PlacementSpread.size(of: outline)
        }

        /// The rule on a map whose outlines are `scale` times their size: d0
        /// scales with them, k is a ratio.
        func scaled(_ scale: Double) -> DistanceRule {
            DistanceRule(offset: offset * scale, slope: slope)
        }
    }

    /// A petal's size for rule 2, R, in points: the square root of its half
    /// width by its half height — a circle's radius, a rounded square's half
    /// side, and for a 4:5 media the half side of the square of its area,
    /// the size the top three's media are given by (#2811,
    /// `PlacementConfig.topMediaDiameters`). Neither its long side (a tall
    /// media would stand as far as a disc as wide as it is tall) nor its
    /// short one.
    static func size(of outline: Outline) -> Double {
        (max(outline.halfWidth, 0) * max(outline.halfHeight, 0)).squareRoot()
    }

    /// How far in from its rule-2 distance an odd place round the ring (the
    /// first after the anchor, the third…) stands, as a share of it: a
    /// little.
    static let outerInset = 0.02...0.05
    /// How far in an even place stands: more, so the petals stand out and in
    /// by turns. Small, under the step between two sizes (a focused petal's
    /// top stands farther than any default petal).
    static let innerInset = 0.07...0.12

    /// How far in from its rule-2 distance the petal `id` at `index` round
    /// the ring (the anchor 0) stands, as a share of it: the anchor none, so
    /// it stands the farthest of its size; the others in by turns a little
    /// (`outerInset`) and more (`innerInset`), each where its own seed puts
    /// it. The same id at the same place stands in by the same share on
    /// every frame, zoom and lay.
    static func inset(of id: String, at index: Int) -> Double {
        guard index > 0 else { return 0 }
        let range = index % 2 == 1 ? outerInset : innerInset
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

    /// The stops a petal tries along its ray, between its distance and the
    /// packed ring's radius.
    static let rayStops = 16

    /// The distances from the dot a petal may stand at along its ray, the
    /// farthest first: `target` (never under `floor`), then down to `floor`,
    /// the packed ring's radius, in `rayStops` steps. A petal slides in, never
    /// out past its distance.
    static func rayRadii(target: Double, floor: Double) -> [Double] {
        let aim = max(target, floor)
        return (0...rayStops).map { stop in aim - (aim - floor) * Double(stop) / Double(rayStops) }
    }

    /// `ring`'s petals (`ids`, the anchor first) each on its own ray from
    /// the dot, at rule 2's distance (`rule`), the others but the anchor in
    /// from it by their seeded share (`inset`) — never nearer than the
    /// ring's radius. Where `allowed` refuses a petal
    /// there (another face, the chrome, the border, the sea), it slides in
    /// along its ray to the farthest spot `allowed` takes, still `gap` from
    /// the petals before it and `clearance` from the dot's edge. Angles never
    /// change. Nil: a petal finds no such spot (the caller turns the ring,
    /// packs it into an arc, or drops a petal). Pure.
    ///
    /// ⚠️ THE RING'S OWN RAYS, NOT RAYS SPACED AGAIN FOR THE FAR DISTANCES:
    /// a large anchor far out covers less of the turn, and its neighbours
    /// would close on it over its branch (the owner's rule: no leaf touches a
    /// neighbour's branch).
    static func organic(
        _ ring: Ring, ids: [String], petals: [Outline], rule: DistanceRule, gap: Double, clearance: Double,
        dot: Double = dotDiameter / 2, allowed: (_ index: Int, _ spot: CGVector) -> Bool
    ) -> [CGVector]? {
        guard !petals.isEmpty, ids.count == petals.count, ring.angles.count == petals.count else { return nil }
        var spots: [CGVector] = []
        for index in petals.indices {
            let target = rule.distance(of: petals[index]) * (1 - inset(of: ids[index], at: index))
            var found: CGVector?
            for radius in rayRadii(target: target, floor: ring.radius) {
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
