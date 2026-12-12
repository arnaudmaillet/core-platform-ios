import CoreGraphics
import Foundation

// The packing (#2863, the owner's device 2026-12-12: "the cluster should take
// about the least room possible while staying readable", the faces nested
// together, a small gap kept between two): a flower's petals packed round the
// dot as tight as the gaps allow, each in turn on the free spot nearest the
// dot. The first ones close a ring round the dot; the next nest into the
// gaps between the inner ones, so a second ring forms on its own — circle
// packing round a centre, on each petal's real outline (a circle, a rounded
// square, a 4:5 media). The branches still run from the dot to every petal:
// an outer petal's passes between the inner ones, under them.

extension PlacementSpread {
    /// What every petal keeps, in points at the map's scale.
    struct Packing: Sendable, Equatable {
        /// The least gap between two petals.
        let gap: Double
        /// The least gap between a petal's nearest edge and the dot's edge.
        let clearance: Double
        /// The dot's radius.
        let dot: Double
        /// A default petal's size (the satellite's radius): it sets how far
        /// out a petal may stand (`reach`).
        let petalSize: Double

        /// How far out past its innermost spot a petal may stand:
        /// `farthestRows` rows of default petals.
        var reach: Double { farthestRows * (2 * petalSize + gap) }
    }

    /// The directions a petal is searched along round the dot: one every
    /// two degrees, the first on the heading.
    static let packingRays = 180
    /// Two spots this near in their distance from the dot, in points, are
    /// as near: the snugger wins (`pack`).
    static let nearTie = 0.5
    /// Two spots whose gaps to the petals already placed are this close, in
    /// points, are as snug.
    static let snugTie = 0.25
    /// The step, in points, a petal refused near the dot by the room (another
    /// marker, the chrome, the border, the sea) tries out along each ray.
    static let roomStep = 4.0
    /// How far out past its innermost spot a petal may stand, in rows of
    /// default petals (a diameter and a gap each): ten petals take two, so a
    /// petal the room refuses near the dot may stand a row farther, never
    /// stranded far out.
    static let farthestRows = 3.0

    /// `petals` (the anchor 0, then the others by priority) packed round the
    /// dot in that order, whoever is selected (#2829: a change of selection
    /// lays nothing again): the first on `heading` (clockwise from straight
    /// up: the direction with the most room), as near the dot as `allowed`
    /// takes it; each next on the free spot nearest the dot that keeps
    /// `rules` with every petal before it and that `allowed` takes (the free
    /// map, the other markers, other places' posts, the land) — among spots
    /// about as near (`nearTie`), the snuggest against the petals before it,
    /// then the nearest the heading, clockwise on a tie. So a flower of three
    /// stands as one arc facing the room, and a second ring nests into the
    /// first. Pure: the rays go through `sin` and `cos`, every search has a
    /// fixed count, ties break on the ray's index.
    static func pack(
        _ petals: [Outline], heading: Double, rules: Packing, allowed: (_ index: Int, _ spot: CGVector) -> Bool
    ) -> Packed {
        guard !petals.isEmpty else { return .refused(turn: 0) }
        var spots: [CGVector] = []
        var placed: [(outline: Outline, spot: CGVector)] = []
        for index in petals.indices {
            let place = Placing(
                outline: petals[index], placed: placed, heading: heading, rules: rules,
                rays: index == 0 ? 0..<1 : 0..<packingRays
            )
            guard let spot = place.spot(allowed: { allowed(index, $0) }, anywhere: false) else {
                return .refused(turn: index)
            }
            spots.append(spot)
            placed.append((petals[index], spot))
        }
        return .spots(spots)
    }

    /// The spot a focused post that is no petal of a held flower takes in it
    /// (#2863): `outline` (its petal size) on the free spot nearest the dot
    /// that keeps `rules` with every petal of `placed` (where they were
    /// laid) and that `allowed` takes; if `allowed` takes none, the nearest
    /// that keeps `rules` alone — it shows, and nothing else moves for it.
    /// `heading`: the flower's first petal's. Nil only when every ray is
    /// full.
    static func added(
        _ outline: Outline, to placed: [(outline: Outline, spot: CGVector)], heading: Double, rules: Packing,
        allowed: (CGVector) -> Bool
    ) -> CGVector? {
        Placing(outline: outline, placed: placed, heading: heading, rules: rules, rays: 0..<packingRays)
            .spot(allowed: allowed, anywhere: true)
    }

    /// The heading of `spot` from the dot, clockwise from straight up
    /// (`spot(angle:radius:)` inverted); 0 on the dot.
    static func heading(of spot: CGVector?) -> Double {
        guard let spot, spot.dx * spot.dx + spot.dy * spot.dy > 1e-12 else { return 0 }
        return atan2(Double(spot.dx), Double(-spot.dy))
    }

    /// What `pack` made of a flower.
    enum Packed: Equatable {
        /// Each petal's centre from the dot, in the petals' order.
        case spots([CGVector])
        /// The petal packed at `turn` (0 the first) found no spot within its
        /// reach (`Packing.reach`): at 0, another heading may hold it; past
        /// 0, the others searched every ray already, and the caller tries one
        /// petal fewer.
        case refused(turn: Int)
    }

    /// One petal's search round the dot, among the petals already placed.
    private struct Placing {
        let outline: Outline
        let placed: [(outline: Outline, spot: CGVector)]
        let heading: Double
        let rules: Packing
        let rays: Range<Int>

        /// A spot to try: on ray `ray`, `radius` from the dot.
        struct Candidate {
            let ray: Int
            let radius: Double
        }

        /// The ray's unit direction from the dot.
        func unit(_ ray: Int) -> CGVector {
            PlacementSpread.spot(angle: heading + 2 * Double.pi * Double(ray) / Double(packingRays), radius: 1)
        }

        /// How far ray `ray` turns from the heading, either way, in rays.
        func lean(_ ray: Int) -> Int { min(ray, packingRays - ray) }

        /// The spot `allowed` takes nearest the dot (`pack`'s ties): first
        /// where each free stretch of each ray starts, then, if the room
        /// refuses them all, out along the stretches by `roomStep`. When
        /// `anywhere` (a focused post added to a held flower, `added`), the
        /// nearest spot of all when `allowed` takes none.
        func spot(allowed: (CGVector) -> Bool, anywhere: Bool) -> CGVector? {
            let stretches = rays.map { ray in (ray: ray, free: free(along: unit(ray))) }
            let starts = stretches.flatMap { ray in ray.free.map { Candidate(ray: ray.ray, radius: $0.lowerBound) } }
            if let best = best(among: starts, allowed: allowed) { return at(best) }
            let stepped = stretches.flatMap { ray in
                ray.free.flatMap { stretch in
                    stride(from: stretch.lowerBound + roomStep, through: stretch.upperBound, by: roomStep)
                        .map { Candidate(ray: ray.ray, radius: $0) }
                }
            }
            if let best = best(among: stepped, allowed: allowed) { return at(best) }
            guard anywhere else { return nil }
            return sorted(starts + stepped).first.map { at($0) }
        }

        func at(_ candidate: Candidate) -> CGVector {
            let unit = unit(candidate.ray)
            return CGVector(dx: Double(unit.dx) * candidate.radius, dy: Double(unit.dy) * candidate.radius)
        }

        /// Nearest the dot first, then by ray.
        func sorted(_ candidates: [Candidate]) -> [Candidate] {
            candidates.sorted { lhs, rhs in
                lhs.radius != rhs.radius ? lhs.radius < rhs.radius : lhs.ray < rhs.ray
            }
        }

        /// Among `candidates`, those `allowed` takes within `nearTie` of the
        /// nearest it takes: the snuggest against the petals placed, then
        /// the nearer, then the nearest the heading, then clockwise.
        func best(among candidates: [Candidate], allowed: (CGVector) -> Bool) -> Candidate? {
            var best: (candidate: Candidate, snug: Double)?
            var nearest: Double?
            for candidate in sorted(candidates) {
                if let nearest, candidate.radius > nearest + nearTie { break }
                let spot = at(candidate)
                guard allowed(spot) else { continue }
                if nearest == nil { nearest = candidate.radius }
                let snug = placed.map { PlacementSpread.gap(outline, at: spot, $0.outline, at: $0.spot) }.min() ?? 0
                if let current = best, !isBetter(candidate, snug: snug, than: current) { continue }
                best = (candidate, snug)
            }
            return best?.candidate
        }

        func isBetter(
            _ candidate: Candidate, snug: Double, than current: (candidate: Candidate, snug: Double)
        ) -> Bool {
            if abs(snug - current.snug) > snugTie { return snug < current.snug }
            if abs(candidate.radius - current.candidate.radius) > 1e-3 {
                return candidate.radius < current.candidate.radius
            }
            let turn = lean(candidate.ray), currentTurn = lean(current.candidate.ray)
            if turn != currentTurn { return turn < currentTurn }
            return candidate.ray < current.candidate.ray
        }

        /// The stretches of the ray along `unit`, from the petal's innermost
        /// spot out `rules.reach` past it, where it keeps the gap to
        /// every petal placed.
        func free(along unit: CGVector) -> [ClosedRange<Double>] {
            let inner = PlacementSpread.innermost(outline, along: unit, rules: rules)
            let outer = inner + rules.reach
            let blocks = placed.compactMap {
                PlacementSpread.blocked(outline, along: unit, by: $0.outline, at: $0.spot, gap: rules.gap)
            }.sorted { $0.lowerBound < $1.lowerBound }
            var stretches: [ClosedRange<Double>] = []
            var from = inner
            for block in blocks where block.upperBound > from {
                if from > outer { break }
                if block.lowerBound > from { stretches.append(from...min(block.lowerBound, outer)) }
                from = max(from, block.upperBound)
            }
            if from <= outer { stretches.append(from...outer) }
            return stretches
        }
    }

    /// How near the dot `outline` may stand along `unit`: the least distance
    /// at which its nearest edge keeps `rules.clearance` from the dot's
    /// edge — where the ray leaves the outline grown by both, round the dot
    /// (the outline is symmetric). Exact.
    static func innermost(_ outline: Outline, along unit: CGVector, rules: Packing) -> Double {
        let grow = rules.dot + rules.clearance
        let grown = Outline(
            halfWidth: outline.halfWidth + grow, halfHeight: outline.halfHeight + grow, corner: outline.corner + grow
        )
        return span(along: unit, of: grown, at: CGVector(dx: 0, dy: 0))?.upperBound ?? 0
    }

    /// The distances along `unit` from the dot at which `outline` stands
    /// nearer than `gap` to `other` at `there`: where the ray runs inside
    /// their Minkowski sum grown by `gap` (halves and corners added, as
    /// `gap(_:at:_:at:)` reads it), round `there`. Nil when it misses. Exact.
    static func blocked(
        _ outline: Outline, along unit: CGVector, by other: Outline, at there: CGVector, gap: Double
    ) -> ClosedRange<Double>? {
        let sum = Outline(
            halfWidth: outline.halfWidth + other.halfWidth + gap,
            halfHeight: outline.halfHeight + other.halfHeight + gap, corner: outline.corner + other.corner + gap
        )
        return span(along: unit, of: sum, at: there)
    }

    /// Where the line through the dot along `unit` runs inside `outline` at
    /// `centre`, as distances along `unit`: the rounded rectangle is two
    /// crossed rectangles and four corner discs, and, convex, the line's
    /// stretch inside it runs from the first entry into one to the last exit
    /// from one. Nil when it misses.
    static func span(along unit: CGVector, of outline: Outline, at centre: CGVector) -> ClosedRange<Double>? {
        let ux = Double(unit.dx), uy = Double(unit.dy)
        let cx = Double(centre.dx), cy = Double(centre.dy)
        let innerX = max(outline.halfWidth - outline.corner, 0), innerY = max(outline.halfHeight - outline.corner, 0)
        var enter = Double.infinity, leave = -Double.infinity
        func merge(_ stretch: ClosedRange<Double>?) {
            guard let stretch else { return }
            enter = min(enter, stretch.lowerBound)
            leave = max(leave, stretch.upperBound)
        }
        merge(slabs(ux, uy, cx, cy, halfWidth: outline.halfWidth, halfHeight: innerY))
        merge(slabs(ux, uy, cx, cy, halfWidth: innerX, halfHeight: outline.halfHeight))
        for sx in [-1.0, 1.0] {
            for sy in [-1.0, 1.0] {
                let kx = cx + sx * innerX, ky = cy + sy * innerY
                let along = kx * ux + ky * uy
                let across = kx * uy - ky * ux
                let left = outline.corner * outline.corner - across * across
                if left >= 0 { merge((along - left.squareRoot())...(along + left.squareRoot())) }
            }
        }
        return enter <= leave ? enter...leave : nil
    }

    /// Where the line t·(`ux`, `uy`) runs inside the rectangle at (`cx`,
    /// `cy`): the two axes' slabs crossed. Nil when it misses.
    private static func slabs(
        _ ux: Double, _ uy: Double, _ cx: Double, _ cy: Double, halfWidth: Double, halfHeight: Double
    ) -> ClosedRange<Double>? {
        var low = -Double.infinity, high = Double.infinity
        for (direction, middle, half) in [(ux, cx, halfWidth), (uy, cy, halfHeight)] {
            if abs(direction) < 1e-12 {
                guard abs(middle) <= half else { return nil }
                continue
            }
            let one = (middle - half) / direction, other = (middle + half) / direction
            low = max(low, min(one, other))
            high = min(high, max(one, other))
        }
        return low <= high ? low...high : nil
    }

    // MARK: - Holding

    /// A held flower's spots once its petals took their sizes now (#2829,
    /// #2863): a petal drawn smaller than it was laid (an anchor that left
    /// the three, a petal laid as the focus) slides in along its ray to the
    /// nearest spot that keeps `rules` with every other petal, as the
    /// packing would have put it at that size. Never out; nothing else
    /// moves. Pure.
    static func shrunk(
        _ spots: [String: CGVector], petals: [String], now: [String: Outline], laid: [String: Outline],
        rules: Packing
    ) -> [String: CGVector] {
        var result = spots
        for id in petals {
            guard let spot = result[id], let outline = now[id], let was = laid[id], was.exceeds(outline) else {
                continue
            }
            let length = Double(spot.dx * spot.dx + spot.dy * spot.dy).squareRoot()
            guard length > 1e-9 else { continue }
            let unit = CGVector(dx: Double(spot.dx) / length, dy: Double(spot.dy) / length)
            let others = petals.compactMap { other -> (outline: Outline, spot: CGVector)? in
                guard other != id, let there = result[other], let size = now[other] else { return nil }
                return (size, there)
            }
            let placing = Placing(outline: outline, placed: others, heading: 0, rules: rules, rays: 0..<0)
            guard let nearest = placing.free(along: unit).first?.lowerBound, nearest < length else { continue }
            result[id] = CGVector(dx: Double(unit.dx) * nearest, dy: Double(unit.dy) * nearest)
        }
        return result
    }

    /// Whether `point` stands inside `flower` laid round `dot`: nearer the
    /// dot than its nearest petal. It only finds the held flower a focused
    /// post that is none of its petals joins (`added`); it never has a
    /// flower laid again (#2829).
    static func encloses(_ flower: Flower, dot: CGPoint, point: CGPoint) -> Bool {
        guard let nearest = flower.spots.values.map({ Double($0.dx * $0.dx + $0.dy * $0.dy) }).min() else {
            return false
        }
        let dx = Double(point.x - dot.x), dy = Double(point.y - dot.y)
        return dx * dx + dy * dy < nearest
    }
}
