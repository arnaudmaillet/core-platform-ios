import CoreGraphics
import Foundation

// The organic ring (#2863, the owner's construction rule 2, 2026-12-12, as
// his device asked it: few faces gain nothing spaced far apart on long
// branches, tighten them; a branch's length from the room and from its
// size): a petal stands the count's packed ring out (r_N, the ring N default
// petals pack into) plus a size term that grows with the count, `d = r_N +
// k(N)·R`. Few petals pack on a small ring with a small k: a flower of three
// is tight, whatever its anchor's size. Bigger, farther still (rule 3's flare
// power grows with the branch's length), but a face larger than a default
// petal is held near: its gap to the dot's edge never past 1.5 R. Petals of
// one size would stand on one ring, which looks mechanical: each petal but
// the anchor stands a little in from its distance, by a share seeded from
// its post's id, and a petal that would cover what is in the way slides in
// along its ray to the spot that clears it (the room caps the length).

extension PlacementSpread {
    /// Rule 2 by the count: a petal of size R in a flower of N petals stands
    /// `r_N + k(N) · R` points from the dot (`distances`), r_N the ring N
    /// default petals pack into (`Reach.base`), k growing with N
    /// (`slope(petals:)`); a petal larger than a default one no farther than
    /// leaves `largeGapShare · R` between its edge and the dot's.
    struct DistanceRule: Sendable, Equatable {
        /// k for two petals: a ratio.
        var slopeAtTwo: Double
        /// How much k grows for each petal past two.
        var slopeStep: Double
        /// k's most, from eight petals: about the owner's 2.2 (his rule's
        /// d/R for a 48 pt face, 6.45, at ten).
        var slopeMost: Double
        /// The most room between a petal larger than a default one (a top,
        /// the focus, the heard media) and the dot's edge, as a share of its
        /// size R.
        var largeGapShare: Double

        /// The owner's device, 2026-12-12. A 48 pt face (R 24), before its
        /// seeded inset, stands at d/R 2.8, 3.1, 3.4 in a flower of 2, 3, 4
        /// (r_N 46 pt, k 0.9 to 1.5); 3.7, 4.35, 5.0 of 5, 6, 7 (r_N 46 to
        /// 62, k 1.8 to 2.4); 5.4, 5.8, 6.1 of 8, 9, 10 (r_N 71 to 87, k
        /// 2.5). An 88 pt top 99 pt out in a flower of 3, 116 (its 1.5 R
        /// gap) from 5; the heard media 134 in a flower of 3, 198 from 6:
        /// they stood 199 and 263.
        static let owners = DistanceRule(slopeAtTwo: 0.9, slopeStep: 0.3, slopeMost: 2.5, largeGapShare: 1.5)

        /// k for a flower of `count` petals, the anchor included.
        func slope(petals count: Int) -> Double {
            min(slopeAtTwo + slopeStep * Double(max(count - 2, 0)), slopeMost)
        }
    }

    /// Rule 2 for one flower: its rule, its count's ring and a default
    /// petal's size.
    struct Reach: Sendable, Equatable {
        let rule: DistanceRule
        /// r_N, in points: the ring the flower's petals pack into with every
        /// one larger than a default petal taken at a default petal's size
        /// (`reach(_:…)`), so a large anchor does not push the small ones
        /// out.
        let base: Double
        /// A default petal's size R, in points: a petal larger is held near.
        let petalSize: Double
    }

    /// `petals`' `Reach` under `rule`: r_N the ring they pack into (`ring`,
    /// `gap`, `clearance`, `dot`), each larger than `petalSize` (a default
    /// petal's R) taken as a disc of it. Nil: they pack into none.
    static func reach(
        _ petals: [Outline], rule: DistanceRule, petalSize: Double, gap: Double, clearance: Double,
        dot: Double = dotDiameter / 2
    ) -> Reach? {
        let defaults = petals.map { size(of: $0) > petalSize + 1e-6 ? Outline.circle(petalSize) : $0 }
        guard let packed = ring(defaults, start: 0, gap: gap, clearance: clearance, dot: dot) else { return nil }
        return Reach(rule: rule, base: packed.radius, petalSize: petalSize)
    }

    /// Each of `petals`' distance from the dot by rule 2: `reach`'s r_N plus
    /// its k for their count times the petal's size; a petal larger than a
    /// default one, on its ray at `angles`, no farther than leaves
    /// `largeGapShare` of its size between its edge and the dot's. Pure.
    static func distances(
        _ petals: [Outline], angles: [Double], reach: Reach, dot: Double = dotDiameter / 2
    ) -> [Double] {
        let slope = reach.rule.slope(petals: petals.count)
        return petals.indices.map { index in
            let size = Self.size(of: petals[index])
            let aim = reach.base + slope * size
            guard size > reach.petalSize + 1e-6, index < angles.count else { return aim }
            let most = reach.rule.largeGapShare * size
            func near(_ radius: Double) -> Bool {
                dotGap(petals[index], at: spot(angle: angles[index], radius: radius), dot: dot) <= most
            }
            guard !near(aim) else { return aim }
            guard near(reach.base) else { return reach.base }
            // The gap grows along the ray: the farthest that keeps it.
            var low = reach.base
            var high = aim
            for _ in 0..<32 {
                let middle = (low + high) / 2
                if near(middle) { low = middle } else { high = middle }
            }
            return low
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

    /// The farthest a petal stands from the dot, as a share of the anchor's
    /// rule-2 distance: a sanity cap, so no petal is stranded far out by a
    /// size it no longer has or a grown neighbour's push.
    static let farthestShare = 1.6

    /// The stops a petal tries along its ray, between its distance and the
    /// packed ring's radius.
    static let rayStops = 16

    /// The distances from the dot a petal may stand at along its ray, the
    /// farthest first: `target` (never under `floor`), then down to `floor`
    /// in `rayStops` steps. A petal slides in, never out past its distance.
    static func rayRadii(target: Double, floor: Double) -> [Double] {
        let aim = max(target, floor)
        return (0...rayStops).map { stop in aim - (aim - floor) * Double(stop) / Double(rayStops) }
    }

    /// The distances a petal of a flower packed on a ring of `ring` tries
    /// along its ray, in order: `target`, then in down to `base` (the
    /// count's ring, `Reach.base`); a target inside the packed ring, then
    /// out from it to the ring, where every petal keeps the rules (a small
    /// petal beside a large anchor stands nearer than the ring the anchor
    /// needs, when it can).
    static func rayRadii(target: Double, base: Double, ring: Double) -> [Double] {
        let floor = min(base, ring)
        let inward = rayRadii(target: target, floor: floor)
        guard let aim = inward.first, aim < ring - 1e-6 else { return inward }
        return inward + rayRadii(target: ring, floor: aim).reversed().dropFirst()
    }

    /// `ring`'s petals (`ids`, the anchor first) each on its own ray from
    /// the dot, at rule 2's distance (`reach`, `distances`), the others but
    /// the anchor in from it by their seeded share (`inset`). Where
    /// `allowed` refuses a petal there (another face, the chrome, the
    /// border, the sea), it slides in along its ray to the farthest spot
    /// `allowed` takes, still `gap` from the petals before it and
    /// `clearance` from the dot's edge, down to the count's ring; one that
    /// stood inside the packed ring then tries out to it
    /// (`rayRadii(target:base:ring:)`). Angles never change. No petal stands
    /// past the anchor's distance times `farthestShare`, or the packed ring.
    /// The petal at `grows` (the focus, at its top size) that `allowed`
    /// refuses all along its ray grows in place: on the nearest spot of its
    /// ray that keeps the petals' gaps and `onMap` only, rather than fail
    /// the flower and go back small to its true point. Nil: a petal finds no
    /// such spot (the caller turns the ring, packs it into an arc, or drops
    /// a petal). Pure.
    ///
    /// ⚠️ THE RING'S OWN RAYS, NOT RAYS SPACED AGAIN FOR THE FAR DISTANCES:
    /// a large anchor far out covers less of the turn, and its neighbours
    /// would close on it over its branch (the owner's rule: no leaf touches a
    /// neighbour's branch).
    static func organic(
        _ ring: Ring, ids: [String], petals: [Outline], reach: Reach, gap: Double, clearance: Double,
        dot: Double = dotDiameter / 2, allowed: (_ index: Int, _ spot: CGVector) -> Bool,
        grows: Int? = nil, onMap: (_ index: Int, _ spot: CGVector) -> Bool = { _, _ in true }
    ) -> [CGVector]? {
        guard !petals.isEmpty, ids.count == petals.count, ring.angles.count == petals.count else { return nil }
        let reaches = distances(petals, angles: ring.angles, reach: reach, dot: dot)
        let cap = max(farthestShare * reaches[0], ring.radius)
        var spots: [CGVector] = []
        for index in petals.indices {
            let target = min(reaches[index] * (1 - inset(of: ids[index], at: index)), cap)
            var found: CGVector?
            var inPlace: (spot: CGVector, radius: Double)?
            for radius in rayRadii(target: target, base: reach.base, ring: ring.radius) {
                let candidate = spot(angle: ring.angles[index], radius: radius)
                guard dotGap(petals[index], at: candidate, dot: dot) >= clearance - 1e-6 else { continue }
                let apart = spots.indices.allSatisfy { other in
                    Self.gap(petals[other], at: spots[other], petals[index], at: candidate) >= gap - 1e-6
                }
                guard apart else { continue }
                if allowed(index, candidate) {
                    found = candidate
                    break
                }
                // The nearest the dot wins.
                if index == grows, onMap(index, candidate), radius < inPlace?.radius ?? .infinity {
                    inPlace = (candidate, radius)
                }
            }
            guard let stand = found ?? inPlace?.spot else { return nil }
            spots.append(stand)
        }
        return spots
    }

    /// A held flower's rule-2 distances (`distances`) for its petals at the
    /// sizes they are drawn now (`now`), each on the ray it stands on — or
    /// the ring those sizes pack into, if farther: a fresh flower may stand a
    /// petal out to it (`rayRadii(target:base:ring:)`), and a held one
    /// keeps it there. Nil: they pack into none.
    static func distances(
        held spots: [String: CGVector], petals: [String], now: [String: Outline], rule: DistanceRule,
        petalSize: Double, gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> [String: Double]? {
        let outlines = petals.compactMap { now[$0] }
        guard outlines.count == petals.count,
              let packed = ring(outlines, start: 0, gap: gap, clearance: clearance, dot: dot),
              let reach = Self.reach(
                  outlines, rule: rule, petalSize: petalSize, gap: gap, clearance: clearance, dot: dot
              )
        else { return nil }
        let angles = petals.map { id in spots[id].map { atan2(Double($0.dx), -Double($0.dy)) } ?? 0 }
        let reaches = distances(outlines, angles: angles, reach: reach, dot: dot).map { max($0, packed.radius) }
        return Dictionary(uniqueKeysWithValues: zip(petals, reaches))
    }

    /// A held flower's spots once its petals took their sizes now (#2863,
    /// rule 2 on the size as DRAWN): a petal standing farther than its size
    /// now calls for — an anchor that left the three, a petal laid as the
    /// focus — slides in along its ray to its distance in `limits`
    /// (`distances(held:…)`; in by its seeded share, as when laid), or as
    /// near it as keeps `gap` from every other petal and `clearance` from the
    /// dot's edge. Never out; nothing else moves. Pure.
    static func shrunk(
        _ spots: [String: CGVector], petals: [String], now: [String: Outline], limits: [String: Double],
        gap: Double, clearance: Double, dot: Double = dotDiameter / 2
    ) -> [String: CGVector] {
        var result = spots
        for (index, id) in petals.enumerated() {
            guard let spot = result[id], let outline = now[id], let limit = limits[id] else { continue }
            let length = Double(spot.dx * spot.dx + spot.dy * spot.dy).squareRoot()
            guard length > limit + 1e-6 else { continue }
            let target = limit * (1 - inset(of: id, at: index))
            // From its distance out to where it stands: the nearest that keeps
            // the rules.
            for radius in rayRadii(target: length, floor: target).reversed() {
                let factor = radius / length
                let candidate = CGVector(dx: Double(spot.dx) * factor, dy: Double(spot.dy) * factor)
                guard dotGap(outline, at: candidate, dot: dot) >= clearance - 1e-6 else { continue }
                let apart = petals.allSatisfy { other in
                    guard other != id, let there = result[other], let size = now[other] else { return true }
                    return Self.gap(outline, at: candidate, size, at: there) >= gap - 1e-6
                }
                guard apart else { continue }
                result[id] = candidate
                break
            }
        }
        return result
    }

    /// Whether `point` stands inside `flower` laid round `dot`: nearer the
    /// dot than its nearest petal.
    static func encloses(_ flower: Flower, dot: CGPoint, point: CGPoint) -> Bool {
        guard let nearest = flower.spots.values.map({ Double($0.dx * $0.dx + $0.dy * $0.dy) }).min() else {
            return false
        }
        let dx = Double(point.x - dot.x), dy = Double(point.y - dot.y)
        return dx * dx + dy * dy < nearest
    }
}
