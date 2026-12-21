import UIKit

/// A mark cut into an avatar (#2756): a small opaque oval resting on the
/// face's bottom, centred, the face cut around it with a gap, and the two
/// tips where the cut meets the face's outline rounded off. The map row's
/// friend oval (#2726) and the map's face badges wear it; the Profile tab's
/// dot (#2034) takes its gap. The numbers live here, and nowhere else.
///
/// ```
///        ╭────────╮
///      ╱    face    ╲
///     │              │
///      ╲  ╭╮ ╭──╮ ╭╮╱   ← the tips: round arcs, tangent to both
///       ╰─╯ │mk│ ╰─╯      the outline and the cut
///           ╰──╯          ← the mark, resting on the face's bottom
/// ```
///
/// ⚠️ NO POINT ANYWHERE (the owner, 2026-12-06): each tip is an arc tangent
/// to the outline and to the cut, on a circle and on the rounded tile
/// (#2673) alike, at every size. The rounding scales with the face but never
/// drops below `minimumTipPixels`, so the smallest faces don't come back to
/// points; on the GPU the tips are part of the signed distance (a rounded
/// intersection), not an anti-aliased corner.
///
/// Two outputs from the same numbers:
/// - **a path** for UIKit (`cutPath(side:)`), the round face less the cut;
/// - **a signed distance** for the GPU (`cutDistance`, `markDistance`), in
///   the face's radii from its centre, y down, which a shader copies line
///   for line. A test samples both and checks that they agree.
public enum AvatarMarkCut {
    // MARK: - The numbers, at the reference face

    /// The face the numbers are given at: the map row's, 44 pt.
    public static let referenceSide: CGFloat = 44
    /// The mark: a near-round oval, 16 × 14 pt at 44 pt (32 % of the face's
    /// height: with its gap, below a monogram's name, which stays whole).
    public static let markSize = CGSize(width: 16, height: 14)
    /// The ring between the mark and the face, cut out of the face: what
    /// shows there is the face's ground (the row's glass, the map's rim).
    public static let gap: CGFloat = 1.5
    /// The rounding at each tip, where the cut meets the outline.
    public static let tipRadius: CGFloat = 3
    /// The least rounding a tip may have on screen, in pixels: below it, an
    /// arc reads as a point.
    public static let minimumTipPixels: CGFloat = 2
    /// The glyph's size over the mark's height: 9 pt in the 14 pt oval.
    public static let glyphShare: CGFloat = 9 / 14
    /// The mark's ground, opaque in either appearance: the friends disc's
    /// dark grey (#2476), #48484A — the system's grey 3 in dark, pinned
    /// there for both. Its glyph is white, never the accent (#2656).
    public static let markColor = UIColor.systemGray3.resolvedColor(
        with: UITraitCollection(userInterfaceStyle: .dark)
    )

    // MARK: - In points

    /// The scale from the reference face to a `side` face.
    public static func scale(side: CGFloat) -> CGFloat { side / referenceSide }

    /// The mark in a `side` face: centred, resting on its bottom.
    public static func markRect(side: CGFloat) -> CGRect {
        let size = CGSize(width: markSize.width * scale(side: side), height: markSize.height * scale(side: side))
        return CGRect(x: (side - size.width) / 2, y: side - size.height, width: size.width, height: size.height)
    }

    /// The glyph's point size in a `side` face's mark.
    public static func glyphPointSize(side: CGFloat) -> CGFloat {
        markRect(side: side).height * glyphShare
    }

    /// The rounding where a ring round the mark (#2915) turns from a face's
    /// tip to the mark, over the mark's height: 1.2 pt at the reference
    /// face (`MarkedRingGeometry`).
    public static let ringCornerShare: CGFloat = 1.2 / 14

    /// A ring round a round `side` face (#2813, the map row's unseen
    /// ring): `width` wide, `ringGap` off the face's outline, ALWAYS CLOSED
    /// (#2899, the owner 2026-12-13: a status ring never breaks) — a friend's
    /// as much as anyone's. The mark rests inside the face, its bottom on the
    /// face's bottom, so the ring's inner edge passes `ringGap` under it: with
    /// the default, the cut's own gap. A filled even-odd path in the face's
    /// space (it reaches past the face's bounds).
    ///
    /// Round a face that wears the mark (`cut`, #2915), the ring embraces
    /// the face and the mark: its inner edge is `cutPath(side:)` with the
    /// mark, grown by `ringGap` — round each tip, then under the mark — so it
    /// fills the two wedges beside the mark, with a rounded corner where a
    /// tip meets the mark (no spike). The face itself never changes. Without
    /// the mark, the plain closed ring.
    public static func ringPath(
        side: CGFloat, width: CGFloat = 2, ringGap: CGFloat = gap, cut: Bool = false
    ) -> UIBezierPath {
        if cut {
            let path = UIBezierPath(cgPath: markedRing(side: side, width: width, ringGap: ringGap).ringPath())
            path.usesEvenOddFillRule = true
            return path
        }
        let centre = CGPoint(x: side / 2, y: side / 2)
        let outerRadius = side / 2 + ringGap + width
        let innerRadius = side / 2 + ringGap
        let outer = UIBezierPath(ovalIn: CGRect(
            x: centre.x - outerRadius, y: centre.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2
        ))
        outer.append(UIBezierPath(ovalIn: CGRect(
            x: centre.x - innerRadius, y: centre.y - innerRadius, width: innerRadius * 2, height: innerRadius * 2
        )))
        outer.usesEvenOddFillRule = true
        return outer
    }

    /// The ring-with-the-mark construction at `side`, from the shared
    /// numbers and `cutPath(side:)`'s own tip.
    static func markedRing(side: CGFloat, width: CGFloat, ringGap: CGFloat) -> MarkedRingGeometry {
        let mark = markRect(side: side)
        let tip = CutGeometry(side: side).rightTip()
        return MarkedRingGeometry(MarkedRingGeometry.Metrics(
            side: side, width: width, ringGap: ringGap, mark: mark, tipCentre: tip.center, tipRadius: tip.radius,
            corner: mark.height * ringCornerShare
        ))
    }

    /// The round `side` face less the mark grown by its gap, each tip an arc
    /// tangent to both the circle and the cut. Built analytically; the
    /// distance below agrees with it.
    public static func cutPath(side: CGFloat) -> UIBezierPath {
        let geometry = CutGeometry(side: side)
        let right = geometry.rightTip()
        let left = right.mirrored(side: side)
        let path = UIBezierPath()
        // The circle over the top, from the right tip to the left one.
        path.move(to: right.onCircle)
        path.addArc(
            withCenter: geometry.circleCenter, radius: geometry.circleRadius,
            startAngle: right.circleAngle, endAngle: .pi - right.circleAngle, clockwise: false
        )
        left.addRounding(to: path, fromCircle: true)
        // The cut's top, from the left tip to the right one.
        let steps = 48
        let start = geometry.parameter(of: left.onCut)
        let end = geometry.parameter(of: right.onCut)
        for step in 1...steps {
            path.addLine(to: geometry.cutPoint(start + (end - start) * CGFloat(step) / CGFloat(steps)))
        }
        right.addRounding(to: path, fromCircle: false)
        path.close()
        return path
    }

    // MARK: - In the face's radii (the GPU's)

    /// The mark and the cut in the face's own units: its radius is 1, its
    /// centre the origin, y down — the shader's `local`.
    public struct Unit: Equatable, Sendable {
        /// The mark's centre: on the vertical axis, low.
        public let markCentreY: Double
        /// The mark's half-width and half-height.
        public let markRadiusX: Double
        public let markRadiusY: Double
        /// The gap, and the tip's rounding at the reference share.
        public let gap: Double
        public let tip: Double
    }

    /// The numbers over the reference face's radius.
    public static let unit: Unit = {
        let radius = Double(referenceSide / 2)
        let rx = Double(markSize.width / 2) / radius
        let ry = Double(markSize.height / 2) / radius
        return Unit(markCentreY: 1 - ry, markRadiusX: rx, markRadiusY: ry,
                    gap: Double(gap) / radius, tip: Double(tipRadius) / radius)
    }()

    /// The tip's rounding, in radii, for a face drawn `radiusPixels` wide:
    /// the reference share, never under `minimumTipPixels`.
    public static func tipRounding(radiusPixels: Double) -> Double {
        max(unit.tip, Double(minimumTipPixels) / max(radiusPixels, 1e-4))
    }

    /// The signed distance to an ellipse of radii `(rx, ry)` about the
    /// origin: iq's gradient-normalised estimate, exact on the curve and
    /// close beside it for an ellipse this near round. The MSL
    /// `markEllipse`'s twin, line for line.
    public static func ellipseDistance(x: Double, y: Double, rx: Double, ry: Double) -> Double {
        let k0 = ((x / rx) * (x / rx) + (y / ry) * (y / ry)).squareRoot()
        let k1 = ((x / (rx * rx)) * (x / (rx * rx)) + (y / (ry * ry)) * (y / (ry * ry))).squareRoot()
        if k1 < 1e-9 { return -min(rx, ry) }
        return k0 * (k0 - 1) / k1
    }

    /// The signed distance to the mark itself, at `(x, y)` in radii, on a
    /// face whose bottom is `halfHeight` below its centre (1 a round or
    /// square face; a taller or flatter one, #2785): the mark rests on the
    /// bottom edge, centred, at the same size.
    public static func markDistance(x: Double, y: Double, halfHeight: Double = 1) -> Double {
        markDistance(x: x, y: y, mark: ovalMark(halfHeight: halfHeight))
    }

    /// The signed distance to `mark`, at `(x, y)` in radii: the oval's or
    /// the round mark's (#3046) — a circle, exactly.
    public static func markDistance(x: Double, y: Double, mark: Mark) -> Double {
        ellipseDistance(x: x, y: y - mark.centreY, rx: mark.radiusX, ry: mark.radiusY)
    }

    /// The mark's centre on a face whose bottom is `halfHeight` below its
    /// centre, in radii: resting on that bottom.
    public static func markCentreY(halfHeight: Double = 1) -> Double {
        unit.markCentreY + halfHeight - 1
    }

    /// The signed distance to a face's outline, in its radii: the
    /// super-ellipse `|x|^n + |y|^n = 1` (2, the circle; the app's tile,
    /// #2673, 2.6), divided by its gradient so it stays one width all round.
    /// The map shader's `outline` is its twin.
    ///
    /// A face `halfWidth` × `halfHeight` (#2785, a map face at its media's
    /// shape) is the super-ellipse of its SHORT side with straight sides
    /// along its long one — `AvatarShape.path(in:cornerSide:)`'s rule, the
    /// tile made longer, never stretched. At 1 × 1 it is the plain one.
    public static func faceOutline(
        x: Double, y: Double, exponent n: Double, halfWidth: Double = 1, halfHeight: Double = 1
    ) -> Double {
        let short = max(min(halfWidth, halfHeight), 1e-4)
        guard halfWidth != 1 || halfHeight != 1 else { return tileOutline(x: x, y: y, exponent: n) }
        let qx = max(abs(x) - (halfWidth - short), 0)
        let qy = max(abs(y) - (halfHeight - short), 0)
        return short * tileOutline(x: qx / short, y: qy / short, exponent: n)
    }

    private static func tileOutline(x: Double, y: Double, exponent n: Double) -> Double {
        let ax = abs(x), ay = abs(y)
        if n < 2.0001 { return (ax * ax + ay * ay).squareRoot() - 1 }
        let g = pow(pow(ax, n) + pow(ay, n), 1 / n)
        if g < 1e-4 { return -1 }
        let gx = pow(ax / g, n - 1), gy = pow(ay / g, n - 1)
        return (g - 1) / max((gx * gx + gy * gy).squareRoot(), 1e-4)
    }

    /// One tip's rounding, the right one (the left mirrors it): the arc's
    /// centre, `tip` inside the outline and `tip` outside the cut, and the
    /// unit directions from it to where the arc touches the outline and the
    /// cut. Everything below the two tips is cut off with them: a sliver of
    /// face thinner than the rounding never survives under the mark's sides.
    public struct Tip: Equatable, Sendable {
        public let centreX: Double
        public let centreY: Double
        public let toOutlineX: Double
        public let toOutlineY: Double
        public let toCutX: Double
        public let toCutY: Double
        public let radius: Double
        /// How far inside the outline the face's picture stops (the map's
        /// rim, in radii; 0 for the row's face): the tip rounds off the
        /// picture's edge, and the rim's colour fills the gap.
        public let inset: Double
        /// The outline's angle where the arc touches it, from the face's
        /// centre (y down): what a path walks the outline from.
        public let outlineAngle: Double
        /// On a wide face (#3072), how far in along its flat bottom edge from
        /// the corner the arc touches it, in radii — the path runs that far
        /// before the corner; 0 on the corner, at `outlineAngle`.
        public let outlineRun: Double
    }

    /// The right tip of a face of `exponent` (2, a circle), rounded by
    /// `radius` (radii): walking the outline from its right end down to its
    /// bottom, the last place where a circle of `radius` still fits between
    /// the outline and the cut. The UIKit path's construction, and the map
    /// shader's `markTip`, line for line. A face `halfWidth` × `halfHeight`
    /// (#2785, `faceOutline`) walks its bottom-right corner — its short
    /// side's quarter, moved out to the corner — then, on a wide face, its
    /// flat bottom edge in to the axis (`bottomPoint`).
    ///
    /// ⚠️ A WIDE FACE'S TIP IS ON ITS FLAT BOTTOM (#3072, the owner's device
    /// 2026-12-21: a heard text bubble's bottom edge cut over 140–170 pt, a
    /// foot at each end). The walk stopped at the corner, as if the mark were
    /// wider than the straight run between the corners: on a text tile it is
    /// not, so the tip sat where the corner starts and the cut's wedge took
    /// the whole run — the badge's, or a residual one's of a fraction of a
    /// point.
    public static func tip(
        exponent n: Double, radius: Double, inset: Double = 0, halfWidth: Double = 1, halfHeight: Double = 1
    ) -> Tip {
        tip(exponent: n, radius: radius, inset: inset, halfWidth: halfWidth, halfHeight: halfHeight,
            mark: ovalMark(halfHeight: halfHeight))
    }

    /// The same round `mark` (the round mark's, #3046: its gap its own).
    public static func tip(
        exponent n: Double, radius: Double, inset: Double = 0, halfWidth: Double = 1, halfHeight: Double = 1,
        mark: Mark
    ) -> Tip {
        let run = bottomRun(halfWidth: halfWidth, halfHeight: halfHeight)
        func contact(_ walked: Double) -> (x: Double, y: Double, nx: Double, ny: Double) {
            bottomPoint(walked, exponent: n, halfWidth: halfWidth, halfHeight: halfHeight)
        }
        func centre(_ walked: Double) -> (x: Double, y: Double) {
            let b = contact(walked)
            return (b.x - (inset + radius) * b.nx, b.y - (inset + radius) * b.ny)
        }
        var clear = 0.0, inside = Double.pi / 2 + run
        for _ in 0..<32 {
            let middle = (clear + inside) / 2
            let c = centre(middle)
            if markDistance(x: c.x, y: c.y, mark: mark) - mark.gap > radius {
                clear = middle
            } else {
                inside = middle
            }
        }
        let b = contact(clear)
        let c = centre(clear)
        // Towards the cut: down the mark's gradient, from the centre.
        let mx = c.x / (mark.radiusX * mark.radiusX)
        let my = (c.y - mark.centreY) / (mark.radiusY * mark.radiusY)
        let ml = max((mx * mx + my * my).squareRoot(), 1e-9)
        return Tip(centreX: c.x, centreY: c.y, toOutlineX: b.nx, toOutlineY: b.ny,
                   toCutX: -mx / ml, toCutY: -my / ml, radius: radius, inset: inset,
                   outlineAngle: min(clear, .pi / 2), outlineRun: max(clear - .pi / 2, 0))
    }

    /// A face `halfWidth` × `halfHeight`'s flat bottom edge from its corner
    /// in to the axis, in radii (#3072): its width less its short side; 0 on
    /// a square or a tall face.
    static func bottomRun(halfWidth: Double, halfHeight: Double) -> Double {
        max(halfWidth - min(halfWidth, halfHeight), 0)
    }

    /// The point of a face's bottom-right edge `walked` along it from its
    /// right end, and its outward normal (#3072): the corner's quarter by
    /// angle (0…π/2, `outlinePoint`), then a wide face's flat bottom edge in
    /// toward the axis, by length (π/2 + 0…`bottomRun`). The map shader's
    /// `bottomPoint`.
    static func bottomPoint(
        _ walked: Double, exponent n: Double, halfWidth: Double, halfHeight: Double
    ) -> (x: Double, y: Double, nx: Double, ny: Double) {
        guard walked > .pi / 2 else {
            return outlinePoint(angle: walked, exponent: n, halfWidth: halfWidth, halfHeight: halfHeight)
        }
        return (bottomRun(halfWidth: halfWidth, halfHeight: halfHeight) - (walked - .pi / 2), halfHeight, 0, 1)
    }

    /// The point of a face's outline at `angle` (from its centre, y down)
    /// and its outward normal: the super-ellipse of its short side, moved
    /// out to its corners on a face `halfWidth` × `halfHeight` (#2785). Any
    /// quadrant. The map shader's `outlinePoint`, for the bottom-right one.
    static func outlinePoint(
        angle: Double, exponent n: Double, halfWidth: Double, halfHeight: Double
    ) -> (x: Double, y: Double, nx: Double, ny: Double) {
        let short = min(halfWidth, halfHeight)
        let cx = cos(angle), cy = sin(angle)
        let g = pow(pow(abs(cx), n) + pow(abs(cy), n), 1 / n)
        let bx = cx / g, by = cy / g
        var gx = pow(abs(bx), n - 1), gy = pow(abs(by), n - 1)
        if bx < 0 { gx = -gx }
        if by < 0 { gy = -gy }
        let length = max((gx * gx + gy * gy).squareRoot(), 1e-9)
        let sx: Double = bx < 0 ? -1 : 1, sy: Double = by < 0 ? -1 : 1
        return (short * bx + sx * (halfWidth - short), short * by + sy * (halfHeight - short),
                gx / length, gy / length)
    }

    /// The signed distance to the face less the cut, at `(x, y)` in radii:
    /// the face of `exponent` outside the mark grown by its gap, and in each
    /// tip's corner — the sector between the arc's two contacts — the arc
    /// itself, tangent to both. No point anywhere, and nothing of the face
    /// left below the tips. The map shader's `markCut`, line for line. A
    /// face `halfWidth` × `halfHeight` (#2785) takes the tip found for it.
    public static func cutDistance(
        x: Double, y: Double, exponent: Double, tip: Tip, halfWidth: Double = 1, halfHeight: Double = 1
    ) -> Double {
        cutDistance(x: x, y: y, exponent: exponent, tip: tip, halfWidth: halfWidth, halfHeight: halfHeight,
                    mark: ovalMark(halfHeight: halfHeight))
    }

    /// The same round `mark` (#3046), its tip found for it.
    public static func cutDistance(
        x: Double, y: Double, exponent: Double, tip: Tip, halfWidth: Double = 1, halfHeight: Double = 1,
        mark: Mark
    ) -> Double {
        let face = faceOutline(x: x, y: y, exponent: exponent, halfWidth: halfWidth, halfHeight: halfHeight)
            + tip.inset
        let plain = max(face, -(markDistance(x: x, y: y, mark: mark) - mark.gap))
        let wx = abs(x) - tip.centreX, wy = y - tip.centreY
        let ux = tip.toOutlineX, uy = tip.toOutlineY, vx = tip.toCutX, vy = tip.toCutY
        let turn = ux * vy - uy * vx
        let fromOutline = (ux * wy - uy * wx) * turn
        let toCut = (wx * vy - wy * vx) * turn
        guard fromOutline >= 0, toCut >= 0 else { return plain }
        return (wx * wx + wy * wy).squareRoot() - tip.radius
    }
}

// MARK: - The analytic path's geometry

/// The circle, the cut (an ellipse) and the arcs that round off their tips.
private struct CutGeometry {
    let circleCenter: CGPoint
    let circleRadius: CGFloat
    let cutCenter: CGPoint
    let cutRadii: CGSize
    let tipRadius: CGFloat

    init(side: CGFloat) {
        let scale = AvatarMarkCut.scale(side: side)
        let gap = AvatarMarkCut.gap * scale
        let oval = AvatarMarkCut.markRect(side: side).insetBy(dx: -gap, dy: -gap)
        circleCenter = CGPoint(x: side / 2, y: side / 2)
        circleRadius = side / 2
        cutCenter = CGPoint(x: oval.midX, y: oval.midY)
        cutRadii = CGSize(width: oval.width / 2, height: oval.height / 2)
        tipRadius = AvatarMarkCut.tipRadius * scale
    }

    func cutPoint(_ parameter: CGFloat) -> CGPoint {
        CGPoint(
            x: cutCenter.x + cutRadii.width * cos(parameter), y: cutCenter.y + cutRadii.height * sin(parameter)
        )
    }

    func parameter(of point: CGPoint) -> CGFloat {
        atan2((point.y - cutCenter.y) / cutRadii.height, (point.x - cutCenter.x) / cutRadii.width)
    }

    /// The point of the cut nearest `point`, and how far it is; nil inside.
    func nearestOnCut(_ point: CGPoint) -> (point: CGPoint, distance: CGFloat)? {
        let dx = (point.x - cutCenter.x) / cutRadii.width
        let dy = (point.y - cutCenter.y) / cutRadii.height
        guard dx * dx + dy * dy > 1 else { return nil }
        func distance(_ parameter: CGFloat) -> CGFloat {
            let onCut = cutPoint(parameter)
            return hypot(onCut.x - point.x, onCut.y - point.y)
        }
        // A coarse sweep, then a golden-section search around its best.
        let samples = 360
        var best: CGFloat = 0
        for index in 0..<samples {
            let parameter = 2 * .pi * CGFloat(index) / CGFloat(samples)
            if distance(parameter) < distance(best) { best = parameter }
        }
        var low = best - 2 * .pi / CGFloat(samples)
        var high = best + 2 * .pi / CGFloat(samples)
        let ratio = (sqrt(5) - 1) / 2
        for _ in 0..<40 {
            let first = high - ratio * (high - low)
            let second = low + ratio * (high - low)
            if distance(first) < distance(second) { high = second } else { low = first }
        }
        let parameter = (low + high) / 2
        return (cutPoint(parameter), distance(parameter))
    }

    /// The right tip's rounding: its centre lies `tipRadius` inside the
    /// circle and `tipRadius` outside the cut.
    func rightTip() -> CutTip {
        func centre(_ angle: CGFloat) -> CGPoint {
            CGPoint(
                x: circleCenter.x + (circleRadius - tipRadius) * cos(angle),
                y: circleCenter.y + (circleRadius - tipRadius) * sin(angle)
            )
        }
        // From the right (clear of the cut) to the bottom (inside it).
        var clear: CGFloat = 0
        var inside: CGFloat = .pi / 2
        for _ in 0..<50 {
            let middle = (clear + inside) / 2
            if let nearest = nearestOnCut(centre(middle)), nearest.distance > tipRadius {
                clear = middle
            } else {
                inside = middle
            }
        }
        let angle = clear
        let center = centre(angle)
        let onCircle = CGPoint(
            x: circleCenter.x + circleRadius * cos(angle), y: circleCenter.y + circleRadius * sin(angle)
        )
        let onCut = nearestOnCut(center)?.point ?? onCircle
        return CutTip(center: center, radius: tipRadius, circleAngle: angle, onCircle: onCircle, onCut: onCut)
    }
}

/// One tip's rounding: an arc of `radius` about `center`, tangent to the
/// circle at `onCircle` and to the cut at `onCut`.
private struct CutTip {
    let center: CGPoint
    let radius: CGFloat
    let circleAngle: CGFloat
    let onCircle: CGPoint
    let onCut: CGPoint

    func mirrored(side: CGFloat) -> CutTip {
        func flip(_ point: CGPoint) -> CGPoint { CGPoint(x: side - point.x, y: point.y) }
        return CutTip(
            center: flip(center), radius: radius, circleAngle: .pi - circleAngle,
            onCircle: flip(onCircle), onCut: flip(onCut)
        )
    }

    /// The short arc between the two tangent points, in the path's order.
    func addRounding(to path: UIBezierPath, fromCircle: Bool) {
        let circle = atan2(onCircle.y - center.y, onCircle.x - center.x)
        let cut = atan2(onCut.y - center.y, onCut.x - center.x)
        let (start, end) = fromCircle ? (circle, cut) : (cut, circle)
        let delta = remainder(end - start, 2 * .pi)
        path.addArc(
            withCenter: center, radius: radius, startAngle: start, endAngle: start + delta, clockwise: delta > 0
        )
    }
}
