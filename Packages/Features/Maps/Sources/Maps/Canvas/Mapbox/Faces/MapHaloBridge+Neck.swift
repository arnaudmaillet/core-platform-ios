import CoreGraphics
import Foundation

// ⚠️ THE HALO BRIDGE IS A LIQUID NECK, CURVED ALL ALONG (#2982, r28, the
// owner's device 2026-12-17 on r27's hourglass: « des fois on a des
// artefacts (la forme n'a pas une forme organique/courbée) »). r27's two
// drops were iq's uneven capsules: cones, their flanks straight lines
// between two circles, their roots on the line between the faces' centres —
// so a wide text tile aimed at a diagonal got a broad band with straight
// sides and angular corners where it left the outline slantwise.
//
// - **Its axis runs between the two outlines' NEAREST points** (`ends`): the
//   segment between two convex outlines' nearest points meets both at right
//   angles, so the neck always leaves a face square to it — on a diagonal,
//   between two wide tiles side by side, round a corner — never slantwise.
// - **Its flanks are two concave circular arcs** (`Neck`, the shader's
//   `neckSide`): each the side of a circle resting on the waist, as a
//   liquid bridge's — flat at the waist, curving out to each face, never a
//   straight run, never a kink (the two meet flat at the waist). An arc
//   reaches its face at 45° at most from the axis (`flankRadius`): steeper,
//   it landed on a curved outline as a thin lip; the melt flares it out.
// - **It ends on each outline, its back round** (the shader's `neckBack`:
//   the disc tangent to the flank there, inside the face), so where a root
//   overhangs a corner it is a round shoulder, never a point; and it melts
//   into the halo's shape and the target's (iq's smooth union). Its field
//   is exact all round — r28's first renders glowed along every seam of a
//   cheaper one.
// - **Its sizes keep r27's intent**: a root a share of the face's side
//   across the axis (`rootRadius`) — fitted to the outline there, so a root
//   on a corner stays on it (`fitted`) — and a waist that thins with the
//   gap, never under its floor.

extension MapHaloBridge {
    /// The neck now (points), on the axis from the heard face's edge (0)
    /// to the target's (the gap). The halo's pass draws it
    /// (`MapHaloHandoffUniforms`' `axis`, `near`, `far`, `melts`).
    struct Neck: Equatable {
        /// xy where the axis starts, on the heard face's edge; zw its unit
        /// way toward the target.
        var axis = SIMD4<Double>()
        /// x where it ends on the heard face's edge (or at the travelling
        /// drop's head), y how far its near flank rises from the waist to
        /// the root, z the waist's place on the axis (its near flank's
        /// run), w the waist's half-width.
        var near = SIMD4<Double>()
        /// x where it ends on the target's edge, y how far its far flank
        /// rises, z the gap, w how far it has joined the target (0: not yet
        /// — its tip, round, the waist its centre).
        var far = SIMD4<Double>()
        /// x how far it melts into the halo's shape, y into the target's
        /// (points); z, w round the target's root, from where its outline's
        /// glow joins the bridge's to where it has faded (points).
        var melts = SIMD4<Double>()
        /// How far it reaches along the axis, and across it at most
        /// (points): its quad holds it.
        var span = SIMD2<Double>()
        var width = 0.0
    }

    /// How far it has formed: `extend`, the heard face's drop reaching
    /// across (0…1, its front to past the target's edge); `join`, the
    /// join flaring into the target (0…1); `swell`, its waist's overshoot as
    /// it joins (0 none).
    struct Form: Equatable {
        var extend = 0.0
        var join = 0.0
        var swell = 0.0

        /// Its shape `formed` of the way through its forming (0…1, linear
        /// in time), eased out: the heard face's drop reaches across till
        /// `joinAt`, then joins — eased out again, its waist swelling by
        /// `joinSwell` at the join's middle and settling (`swelling` of
        /// that swell shows); to an edge thumbnail it only reaches.
        static func at(_ formed: Double, swelling: Double, toEdge: Bool, tuning: MapAimCueTuning) -> Form {
            let unit = min(max(formed, 0), 1)
            let eased = 1 - (1 - unit) * (1 - unit)
            guard !toEdge else { return Form(extend: eased) }
            let joinAt = min(max(tuning.joinAt, 0.05), 0.95)
            let joining = max(eased - joinAt, 0) / (1 - joinAt)
            let join = 1 - (1 - joining) * (1 - joining)
            let swell = tuning.joinSwell * sin(Double.pi * joining) * min(max(swelling, 0), 1)
            return Form(extend: min(eased / joinAt, 1), join: join, swell: swell)
        }
    }

    // MARK: - Its axis

    /// Its ends between two faces: the two outlines' nearest points
    /// (`MapHaloShape.edgeField`), found by projecting back and forth from
    /// between them. Nil when the two overlap.
    static func ends(
        from: MapHaloShape, to: MapHaloShape,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        guard let first = from.edgePoint(toward: to.centre, pixelsPerPoint: pixelsPerPoint),
              let last = to.edgePoint(toward: from.centre, pixelsPerPoint: pixelsPerPoint) else { return nil }
        let heard = from.edgeField(pixelsPerPoint: pixelsPerPoint)
        let target = to.edgeField(pixelsPerPoint: pixelsPerPoint)
        let between = CGPoint(x: (first.x + last.x) / 2, y: (first.y + last.y) / 2)
        var start = nearest(on: heard, to: between)
        var end = nearest(on: target, to: between)
        for _ in 0..<6 {
            start = nearest(on: heard, to: end)
            end = nearest(on: target, to: start)
        }
        guard target(start) > 0.5, heard(end) > 0.5, runsForward(start, end, from: from.centre, to: to.centre)
        else { return nil }
        return (start, end)
    }

    /// Its ends from the heard face's edge nearest `point` to `point`. Nil
    /// when `point` is inside it.
    static func ends(
        from: MapHaloShape, toward point: CGPoint,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint
    ) -> (start: CGPoint, end: CGPoint)? {
        let heard = from.edgeField(pixelsPerPoint: pixelsPerPoint)
        guard heard(point) > 0.5 else { return nil }
        let start = nearest(on: heard, to: point)
        guard runsForward(start, point, from: from.centre, to: point) else { return nil }
        return (start, point)
    }

    /// The point of `field`'s outline nearest `point`: stepped down its
    /// gradient (central differences, half a point apart) by its distance.
    static func nearest(on field: (CGPoint) -> Double, to point: CGPoint) -> CGPoint {
        var x = Double(point.x), y = Double(point.y)
        for _ in 0..<3 {
            let distance = field(CGPoint(x: x, y: y))
            let gradientX = field(CGPoint(x: x + 0.5, y: y)) - field(CGPoint(x: x - 0.5, y: y))
            let gradientY = field(CGPoint(x: x, y: y + 0.5)) - field(CGPoint(x: x, y: y - 0.5))
            let length = (gradientX * gradientX + gradientY * gradientY).squareRoot()
            guard length > 1e-9, abs(distance) > 1e-4 else { break }
            x -= gradientX / length * distance
            y -= gradientY / length * distance
        }
        return CGPoint(x: x, y: y)
    }

    private static func runsForward(_ start: CGPoint, _ end: CGPoint, from: CGPoint, to: CGPoint) -> Bool {
        let wayX = Double(to.x - from.x), wayY = Double(to.y - from.y)
        return Double(end.x - start.x) * wayX + Double(end.y - start.y) * wayY > 0
    }

    // MARK: - Its shape

    /// The neck from `start`, on `heard`'s edge, to `end`, on `target`'s
    /// (nil: an off-screen target's edge thumbnail, `end` its point),
    /// `form`ed so far; `head`, in flight, how far along the axis the
    /// travelling drop's head is: what lies behind it is gone, and it all
    /// thins away as the head reaches the target. Nil: nothing shows.
    static func neck(
        start: CGPoint, end: CGPoint, heard: MapHaloShape, target: MapHaloShape?, form: Form, head: Double?,
        pixelsPerPoint: Double = MapHaloHandoffUniforms.defaultPixelsPerPoint, tuning: MapAimCueTuning
    ) -> Neck? {
        let wayX = Double(end.x - start.x), wayY = Double(end.y - start.y)
        let gap = (wayX * wayX + wayY * wayY).squareRoot()
        guard gap > 1e-6 else { return nil }
        let unit = SIMD2(wayX / gap, wayY / gap)
        let across = SIMD2(-unit.y, unit.x)
        let origin = SIMD2(Double(start.x), Double(start.y))
        let heardField = heard.edgeField(pixelsPerPoint: pixelsPerPoint)
        let targetField = target?.edgeField(pixelsPerPoint: pixelsPerPoint)
        // The roots: a share of each face's side across the axis, fitted
        // to its outline there; the waist a share of the smaller.
        let heardRoot = fitted(
            rootRadius(heard, wayX: unit.x, wayY: unit.y, tuning: tuning), field: heardField, at: origin,
            across: across, tuning: tuning
        )
        var targetRoot = 0.0
        if let target, let targetField {
            let root = rootRadius(target, wayX: unit.x, wayY: unit.y, tuning: tuning)
            targetRoot = fitted(root, field: targetField, at: origin + unit * gap, across: across, tuning: tuning)
        }
        let smaller = target == nil ? heardRoot : min(heardRoot, targetRoot)
        let thinned = tuning.waistFraction * smaller * tuning.waistFalloff / max(tuning.waistFalloff + gap, 1)
        let fullWaist = min(max(thinned, tuning.waistMin), max(smaller, tuning.waistMin))
        // In flight it thins away as the drop's head reaches the target.
        let thin = head.map { smooth((gap - $0) / max(tuning.landingThin, 0.01)) } ?? 1
        // The heard face's drop reaches out, its front past the target's
        // edge by its waist (at an edge thumbnail, to its point), its round
        // tip's centre its waist; joining, the waist slides back to its
        // place — nearer the narrower root — and the far flank flares.
        let joins = target != nil && form.join > 0
        let front = (target == nil ? gap : gap + fullWaist) * min(max(form.extend, 0), 1)
        let tip = min(fullWaist, front / 2)
        guard tip * thin > 0.05 else { return nil }
        let rest = target == nil ? gap : gap * heardRoot / max(heardRoot + targetRoot, 1e-6)
        let join = joins ? min(max(form.join, 0), 1) : 0
        let middle = joins ? gap + (rest - gap) * join : front - tip
        let waist = tip * (1 + max(form.swell, 0)) * thin
        // The flanks rise from the waist to each root — the heard face's
        // widening as its drop grows as long as its root is wide.
        let rooted = min(middle / max(heardRoot, 1), 1)
        let nearRadius = flankRadius(rise: max(heardRoot * thin - waist, 0) * rooted, run: middle)
        let farRadius = joins ? flankRadius(rise: max(targetRoot * thin - waist, 0) * join, run: gap - middle) : 0
        // Its ends on each outline (each rounded behind it by the shader);
        // in flight, at the drop's head.
        let nearEnd = head.map { max($0, 0) } ?? 0
        let farEnd = joins ? gap : middle + waist
        guard nearEnd < farEnd - 0.5 else { return nil }
        let grown = min(front / max(tuning.melt, 1), 1)
        var neck = Neck(
            axis: SIMD4(origin.x, origin.y, unit.x, unit.y),
            near: SIMD4(nearEnd, nearRadius, middle, waist),
            far: SIMD4(farEnd, farRadius, gap, join),
            melts: SIMD4(
                tuning.melt * grown * thin, tuning.melt * join * thin, targetRoot, targetRoot + tuning.joinSpread
            )
        )
        // Its quad: both ends' round backs — a flank at 45° at most, so a
        // back reaches 2.5 times the end's half-width behind it, 1.5 across.
        let nearWidth = halfWidth(at: nearEnd - middle, waist: waist, radius: nearEnd > middle ? farRadius : nearRadius)
        let farWidth = joins ? halfWidth(at: farEnd - middle, waist: waist, radius: farRadius) : waist
        neck.span = SIMD2(nearEnd - 2.5 * nearWidth, joins ? farEnd + 2.5 * farWidth : farEnd)
        neck.width = 1.5 * max(nearWidth, farWidth, waist)
        return neck
    }

    /// A root's radius on `shape`: `rootFraction` of its half-extent across
    /// the axis — its rounded box's, so a disc's is its radius whatever the
    /// way —, at most `rootCap`.
    static func rootRadius(_ shape: MapHaloShape, wayX: Double, wayY: Double, tuning: MapAimCueTuning) -> Double {
        let root = shape.aspect.squareRoot()
        let halfWidth = shape.visibleRadius * root, halfHeight = shape.visibleRadius / root
        let corner = shape.corner * min(halfWidth, halfHeight)
        let across = halfWidth * abs(wayY) + halfHeight * abs(wayX) - corner * (abs(wayX) + abs(wayY) - 1)
        return min(tuning.rootFraction * max(across, 0), tuning.rootCap)
    }

    /// `width` fitted to the outline at `point` (on it): narrowed till the
    /// points `width` either side of it, square to the axis, lie no further
    /// outside the outline than `rootFit` of it — a root on a corner, or
    /// near one, keeps mostly to it (its round back wraps the rest).
    static func fitted(
        _ width: Double, field: (CGPoint) -> Double, at point: SIMD2<Double>, across: SIMD2<Double>,
        tuning: MapAimCueTuning
    ) -> Double {
        var width = width
        for _ in 0..<10 {
            let left = point + across * width, right = point - across * width
            let outside = max(field(CGPoint(x: left.x, y: left.y)), field(CGPoint(x: right.x, y: right.y)))
            if outside <= tuning.rootFit * width { break }
            width *= 0.8
        }
        return width
    }

    /// A flank's radius: the circle resting on the waist whose side rises
    /// `rise` points over `run` — never more than `steepest` of its run, so
    /// it reaches the face at 45° at most from the axis: steeper, it lands
    /// on a curved outline as a thin lip (r28's first renders). The melt
    /// flares it out from there. 0: straight (no rise).
    static let steepest = 2.squareRoot() - 1

    static func flankRadius(rise: Double, run: Double) -> Double {
        let run = max(run, 0)
        let rise = min(rise, run * steepest)
        guard rise > 0.01 else { return 0 }
        return (run * run + rise * rise) / (2 * rise)
    }

    /// The neck's half-width `along` points from its waist, on a flank of
    /// `radius` (0: straight): past the circle's side, its top.
    static func halfWidth(at along: Double, waist: Double, radius: Double) -> Double {
        guard radius > 0 else { return waist }
        let run = min(abs(along), radius)
        return waist + radius - (radius * radius - run * run).squareRoot()
    }

    static func smooth(_ value: Double) -> Double {
        let unit = min(max(value, 0), 1)
        return unit * unit * (3 - 2 * unit)
    }
}
