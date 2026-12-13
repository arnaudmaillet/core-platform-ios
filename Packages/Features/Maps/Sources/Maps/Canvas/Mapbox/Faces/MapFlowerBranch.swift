import CoreGraphics
import Foundation
import simd

/// One petal's cast shadow as the shader reads it (`FlowerBranch` in
/// `MapFlowerShaders`): four float4, 64 bytes. Points, y down.
struct MapFlowerBranchInstance: Equatable {
    /// The petal's centre, and the unit axis from the dot to it.
    var axis: SIMD4<Float>
    /// The petal's half width, half height and corner; w the shadow's
    /// darkness at its fullest (its opacity × the petal's openness).
    var leaf: SIMD4<Float>
    /// The profile: its neck, its flare (0: no branch, the leaf alone), the
    /// flare's power, its swell at the core (`MapFlowerBranch`).
    var profile: SIMD4<Float>
    /// Along the axis from the dot: where the branch starts and where it
    /// lands on the petal, the petal's nearest edge (the gradient's
    /// darkest), and the petal's centre.
    var span: SIMD4<Float>
}

/// A flower's branch (#2863, the owner's construction rules 3 and 4,
/// 2026-12-12): the cast shadow from the dot to one petal, thin over a long
/// way, flaring late and landing tangent to the petal — no straight side —
/// merged with the dot's core and its neighbours by a smooth minimum, which
/// rounds the junctions between neighbouring branches.
///
/// The half width along the axis, `u` 0 at `0.6 · r0` from the dot and 1
/// where the branch lands on its petal, at `d − R·cos φ`:
///
///     w(u) = neck + flare · u^flareCurve + swell · (1 − u)^swellCurve
///
/// At `u = 1` it is `R·sin φ` and its slope is `cot φ`: the petal's circle's
/// height and slope there (unless the flare's power is held at its floor,
/// a large petal close to the dot). Every term is convex: the width only
/// falls then rises, its sides concave all along.
///
/// The owner's figures are pixels of a 680 × 580 frame whose leaves are 17
/// to 66 px; ours are points, petals of 48 pt and anchors up to ~150 pt:
/// `unit` points per pixel. Pure: the shader's (`flowerFragment`) mirror.
struct MapFlowerBranch: Equatable {
    /// The angle the branch lands at on its petal, from the axis.
    static let arrival = 58.0 * Double.pi / 180
    /// Points per pixel of the owner's reference: its small leaves (17–22
    /// px) are our 48 pt petals (24 pt), its largest (66 px) our large
    /// anchors.
    static let unit = 1.2
    /// The core's radius, r0, in points: the 12 pt dot and a little more, so
    /// the junctions' fillets ring it; well under the smallest petal's
    /// radius (24 pt), as rule 1 asks.
    static let coreRadius = 9.0
    /// The smooth minimum's radius, k: the fillets between branches at the
    /// core (6 px).
    static let fillet = 6 * unit
    /// How fast the swell at the core fades (q).
    static let swellCurve = 7.0
    /// The floor of the flare's power (p).
    static let flareFloor = 1.6

    /// The petal's centre, its outline, and the unit axis from the dot.
    let centre: CGPoint
    let outline: PlacementSpread.Outline
    let axis: CGVector
    /// The dot→centre distance, d.
    let length: Double
    /// The radius the branch lands on, R: a round petal's own; a rounded
    /// rectangle's, the distance at which both landing points (φ either side
    /// of the axis, seen from the centre) are on or inside its outline.
    let landing: Double
    /// Where the branch starts and lands, along the axis from the dot.
    let start: Double
    let end: Double
    /// The profile's terms.
    let neck: Double
    let flare: Double
    let flareCurve: Double
    let swell: Double
    /// The dot→outline distance along the way: the gradient's darkest.
    let nearEdge: Double
    /// The shadow's darkness at its fullest.
    let alpha: Double

    /// Whether a branch is drawn: the petal stands clear of the core, and is
    /// large enough to flare. Otherwise its leaf alone joins the field.
    var hasBranch: Bool { end - start > 0.5 && flare > 0 }

    /// `petal`'s branch from `dot`; `scale` a tilted camera's at the dot.
    /// Nil: the dot is the petal's centre.
    init?(dot: CGPoint, petal: MapFaceSlot, scale: Double = 1, alpha: Double) {
        let half = petal.halves
        let outline = PlacementSpread.Outline(
            halfWidth: half.width, halfHeight: half.height, corner: min(petal.corner, half.width, half.height)
        )
        self.init(dot: dot, centre: petal.centre, outline: outline, scale: scale, alpha: alpha)
    }

    init?(dot: CGPoint, centre: CGPoint, outline: PlacementSpread.Outline, scale: Double = 1, alpha: Double) {
        let dx = Double(centre.x - dot.x), dy = Double(centre.y - dot.y)
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 1e-3 else { return nil }
        let axis = CGVector(dx: dx / length, dy: dy / length)
        let unit = Self.unit * scale
        let core = Self.coreRadius * scale
        let landing = Self.landing(on: outline, axis: axis)
        let neck = max(1.6 * unit, 0.05 * landing + unit)
        let flare = landing * sin(Self.arrival) - neck
        let start = 0.6 * core
        let end = length - landing * cos(Self.arrival)
        let span = end - start
        let tangent = span * (cos(Self.arrival) / sin(Self.arrival)) / max(flare, 1e-6)
        let grow = 0.16 + 0.003 * landing / unit
        self.centre = centre
        self.outline = outline
        self.axis = axis
        self.length = length
        self.landing = landing
        self.start = start
        self.end = max(end, start)
        self.neck = neck
        self.flare = flare
        self.flareCurve = max(Self.flareFloor, tangent)
        self.swell = max(0, 1.4 * grow * core - neck)
        self.nearEdge = outline.clearance(of: CGVector(dx: -dx, dy: -dy), radius: 0)
        self.alpha = alpha
    }

    /// The radius a branch lands on, for `outline` seen along `axis`: the
    /// circle's own; a rounded rectangle's, the nearer of its two landing
    /// points' distances (φ either side of the way back to the dot), so the
    /// branch flares into its edge, never past it.
    static func landing(on outline: PlacementSpread.Outline, axis: CGVector) -> Double {
        let isSquare = abs(outline.halfWidth - outline.halfHeight) < 1e-9
        guard !isSquare || abs(outline.corner - outline.halfWidth) >= 1e-9 else { return outline.halfWidth }
        let ex = Double(axis.dx), ey = Double(axis.dy)
        let back = cos(arrival), aside = sin(arrival)
        let far = (outline.halfWidth * outline.halfWidth + outline.halfHeight * outline.halfHeight).squareRoot()
        var nearest = Double.infinity
        for side in [-1.0, 1.0] {
            let towardsX = -back * ex - side * aside * ey
            let towardsY = -back * ey + side * aside * ex
            var inside = 0.0
            var outside = far
            for _ in 0..<32 {
                let middle = (inside + outside) / 2
                let probe = CGVector(dx: towardsX * middle, dy: towardsY * middle)
                if outline.clearance(of: probe, radius: 0) < 0 { inside = middle } else { outside = middle }
            }
            nearest = min(nearest, inside)
        }
        return nearest
    }

    // MARK: - The profile

    /// The half width at `progress`, u: 0 at the start, 1 where it lands.
    func halfWidth(at progress: Double) -> Double {
        let along = min(max(progress, 0), 1)
        return neck + flare * pow(along, flareCurve) + swell * pow(1 - along, Self.swellCurve)
    }

    /// The half width's slope at `progress`, along the axis (points per
    /// point).
    func slope(at progress: Double) -> Double {
        let along = min(max(progress, 0), 1)
        let span = max(end - start, 1e-6)
        let rise = flare * flareCurve * pow(max(along, 1e-9), flareCurve - 1)
        let fall = swell * Self.swellCurve * pow(1 - along, Self.swellCurve - 1)
        return (rise - fall) / span
    }

    // MARK: - The field

    /// The polynomial smooth minimum of `first` and `second` over `radius`,
    /// and its blend (1: all `first`), for what rides with the field.
    static func smoothMin(_ first: Double, _ second: Double, radius: Double) -> (value: Double, blend: Double) {
        guard radius > 0 else { return first <= second ? (first, 1) : (second, 0) }
        let blend = min(max(0.5 + (second - first) / (2 * radius), 0), 1)
        return (second * (1 - blend) + first * blend - radius * blend * (1 - blend), blend)
    }

    /// The signed distance from `point` to the branch and its leaf (the
    /// petal's outline), their plain union: negative inside. (A smooth one
    /// would bulge where the branch lands tangent, a step by each petal.)
    func distance(to point: CGPoint, from dot: CGPoint) -> Double {
        let leaf = outline.clearance(
            of: CGVector(dx: Double(point.x - centre.x), dy: Double(point.y - centre.y)), radius: 0
        )
        guard hasBranch else { return leaf }
        let local = coordinates(of: point, from: dot)
        let span = end - start
        let progress = (local.along - start) / span
        let steep = slope(at: progress)
        let side = (abs(local.across) - halfWidth(at: progress)) / (1 + steep * steep).squareRoot()
        let ends = abs(local.along - (start + end) / 2) - span / 2
        let outer = (max(ends, 0) * max(ends, 0) + max(side, 0) * max(side, 0)).squareRoot()
        let branch = outer + min(max(ends, side), 0)
        return min(branch, leaf)
    }

    /// The shadow's darkness at `point`, before its edge: the gradient
    /// (`MapFlowerShadows.ramp`), clear at the dot and darkest at the
    /// petal's nearest edge, fading out past where the branch lands, so the
    /// leaf's soft edge never rings the far side of its face.
    func shade(at point: CGPoint, from dot: CGPoint) -> Double {
        let along = coordinates(of: point, from: dot).along
        let ramp = MapFlowerShadows.ramp(along / max(nearEdge, 1e-3))
        let past = min(max((along - end) / max(length - end, 1e-3), 0), 1)
        return alpha * ramp * (1 - past * past * (3 - 2 * past))
    }

    /// A cheap lower bound of `distance` wherever it is positive: the
    /// profile held under `neck + swell·(1 − u) + flare·u²` (`u` alone when
    /// the flare's power is under 2), over the steepest the profile's slope
    /// gets. The shader
    /// skips a branch by it, and draws nothing out of every branch's reach.
    func lowerBound(to point: CGPoint, from dot: CGPoint) -> Double {
        let leaf = outline.clearance(
            of: CGVector(dx: Double(point.x - centre.x), dy: Double(point.y - centre.y)), radius: 0
        )
        guard hasBranch else { return leaf }
        let local = coordinates(of: point, from: dot)
        let span = end - start
        let progress = min(max((local.along - start) / span, 0), 1)
        let isSquare = flareCurve >= 2
        let upper = neck + swell * (1 - progress) + flare * (isSquare ? progress * progress : progress)
        // ⚠️ THE PROFILE'S OWN STEEPEST SLOPE, not the cap's: `distance`
        // divides by its slope, flare·p/span at the landing.
        let rise = (flare * max(flareCurve, 2) + swell * Self.swellCurve) / span
        let side = (abs(local.across) - upper) / (1 + rise * rise).squareRoot()
        let ends = abs(local.along - (start + end) / 2) - span / 2
        return min(max(side, ends), leaf)
    }

    /// A flower's field at `point`: the core's disc (`coreRadius`) and every
    /// branch merged by the smooth minimum (`fillet`), and the shade that
    /// rides with it (0 on the core). Negative inside. The shader's order:
    /// the branch nearest by its bound first, then the others in order; with
    /// `culls`, a branch whose bound says it cannot change the field is
    /// skipped, as the shader does.
    static func field(
        at point: CGPoint, dot: CGPoint, branches: [MapFlowerBranch], scale: Double = 1, culls: Bool = true
    ) -> (distance: Double, shade: Double) {
        var distance = Double(hypot(point.x - dot.x, point.y - dot.y)) - coreRadius * scale
        var shade = 0.0
        let bounds = branches.map { $0.lowerBound(to: point, from: dot) }
        let best = bounds.indices.min { bounds[$0] < bounds[$1] }
        let order = best.map { first in [first] + branches.indices.filter { $0 != first } } ?? []
        let radius = fillet * scale
        for index in order {
            if culls, index != best, bounds[index] > 0, bounds[index] > distance + radius { continue }
            let branch = branches[index]
            let merged = smoothMin(distance, branch.distance(to: point, from: dot), radius: radius)
            shade = shade * merged.blend + branch.shade(at: point, from: dot) * (1 - merged.blend)
            distance = merged.value
        }
        return (distance, shade)
    }

    /// `point` along the axis from `dot` and across it.
    private func coordinates(of point: CGPoint, from dot: CGPoint) -> (along: Double, across: Double) {
        let dx = Double(point.x - dot.x), dy = Double(point.y - dot.y)
        return (dx * Double(axis.dx) + dy * Double(axis.dy), -dx * Double(axis.dy) + dy * Double(axis.dx))
    }

    // MARK: - The GPU's record

    /// The record the shader reads.
    var instance: MapFlowerBranchInstance {
        MapFlowerBranchInstance(
            axis: SIMD4(Float(centre.x), Float(centre.y), Float(axis.dx), Float(axis.dy)),
            leaf: SIMD4(Float(outline.halfWidth), Float(outline.halfHeight), Float(outline.corner), Float(alpha)),
            profile: SIMD4(Float(neck), Float(hasBranch ? flare : 0), Float(flareCurve), Float(swell)),
            span: SIMD4(Float(start), Float(end), Float(nearEdge), Float(length))
        )
    }
}
