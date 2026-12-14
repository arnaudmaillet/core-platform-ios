import CoreGraphics
import Foundation

/// The ring round a face that wears the mark (#2915, the owner on device,
/// 2026-12-13): `AvatarMarkCut.ringPath(…, cut: true)`.
///
/// ⚠️ THE FACE NEVER CHANGES: a ringed friend's face is exactly an
/// un-ringed friend's, `cutPath(side:)`, its two tips included (the owner:
/// the ring "ne fait que embrasser/contourner l'avatar et le badge"). Only
/// the ring changes.
///
/// A closed ring left two white wedges beside the mark, where the face's
/// gap and the mark's cross. The ring now EMBRACES the face and the mark:
/// its inner edge is the edge of (face ∪ mark) grown by the ring's gap.
/// - Round the face, the circle `ringGap` out.
/// - Round each of the face's tips, the tip's arc `ringGap` out: the same
///   centre, the radius plus the gap.
/// - Under the mark, the mark's outline `ringGap` out.
///
/// Where a tip's arc meets the mark's, the two cross at an angle. The ring
/// would end in a point there, between the tip and the mark. That corner is
/// ROUNDED (`corner`, 1.2 pt at the row's face): the ring gives up a hair,
/// and no spike is left (rejected, 2026-12-13).
///
/// ```
///   ──────╮  ╭──╮  ╭─────  face, today's cut and tips
///          ╲ │mk│ ╱
///   ━━━━━━╮ ╲╰──╯╱ ╭━━━━━  ring: the tip's arc, a rounded corner,
///         ╰━━━━━━━━╯       then the mark's outline, all `ringGap` out
/// ```
///
/// Everything is in the face's points, y down, its top-left the origin. The
/// mark's offset is exact (its outline moved out along its normal), so every
/// gap is exact.
struct MarkedRingGeometry {
    /// What the construction is built from.
    struct Metrics: Equatable {
        /// The face's side, its ring's width and its gap off the face.
        var side: CGFloat
        var width: CGFloat
        var ringGap: CGFloat
        /// The mark in the face.
        var mark: CGRect
        /// The face's right tip: its arc's centre and radius (`cutPath`'s).
        var tipCentre: CGPoint
        var tipRadius: CGFloat
        /// The rounding where the ring's tip arc meets the mark's.
        var corner: CGFloat
    }

    /// The rounding, the right side's: the small arc's centre, its end on
    /// the tip's arc and its end on the mark's (and the mark's parameter
    /// there).
    struct Corner: Equatable {
        let centre: CGPoint
        let onCurve: CGPoint
        let onCut: CGPoint
        let cutParameter: CGFloat
    }

    let metrics: Metrics
    let mark: MarkEllipse
    let centre: CGPoint
    let innerRadius: CGFloat
    let outerRadius: CGFloat
    /// The ring round the right tip: the tip's arc `ringGap` out — its
    /// radius, its centre (the tip's) and where it leaves the circle.
    let curve: CGFloat
    let curveCentre: CGPoint
    let leaveAngle: CGFloat
    /// Where that arc crosses the mark's, before the rounding.
    let meetPoint: CGPoint
    let ringCorner: Corner

    init(_ metrics: Metrics) {
        self.metrics = metrics
        let mark = MarkEllipse(rect: metrics.mark)
        self.mark = mark
        let centre = CGPoint(x: metrics.side / 2, y: metrics.side / 2)
        self.centre = centre
        innerRadius = metrics.side / 2 + metrics.ringGap
        outerRadius = innerRadius + metrics.width
        let ringGap = metrics.ringGap
        let pivot = metrics.tipCentre
        curveCentre = pivot
        let curve = metrics.tipRadius + ringGap
        self.curve = curve
        // The tip's arc is tangent to the face's circle on the ray through
        // its centre: grown alike, they stay tangent there.
        leaveAngle = atan2(pivot.y - centre.y, pivot.x - centre.x)
        // Where it crosses the mark's: the lower crossing, the first the
        // edge comes to on its way down from the circle.
        let nearest = mark.nearest(to: pivot).parameter
        let meetParameter = Self.bisect(low: .pi / 2, high: nearest) { parameter in
            Self.distance(mark.offset(parameter, by: ringGap), pivot) > curve
        }
        meetPoint = mark.offset(meetParameter, by: ringGap)
        ringCorner = Self.corner(
            mark: mark, from: nearest, gap: ringGap, rounding: metrics.corner, pivot: pivot, radius: curve
        )
    }

    /// The ring: its outer circle and its inner edge, to fill even-odd.
    func ringPath() -> CGPath {
        let path = CGMutablePath()
        path.addEllipse(in: CGRect(
            x: centre.x - outerRadius, y: centre.y - outerRadius, width: outerRadius * 2, height: outerRadius * 2
        ))
        path.addPath(innerEdge())
        return path
    }

    /// The ring's inner edge, closed, from the circle's left end over the
    /// top: the right tip's arc and corner, the mark's outline under it, the
    /// left corner and arc.
    func innerEdge() -> CGPath {
        let path = CGMutablePath()
        let left = mirrored(ringCorner)
        let leftCentre = mirrored(curveCentre)
        let start = CGFloat.pi - leaveAngle
        path.move(to: point(on: centre, radius: innerRadius, angle: start))
        Self.addSweep(to: path, centre: centre, radius: innerRadius, from: start, to: leaveAngle)
        let rightEnd = angle(ringCorner.onCurve, curveCentre)
        Self.addSweep(to: path, centre: curveCentre, radius: curve, from: leaveAngle, to: rightEnd)
        Self.addCorner(to: path, centre: ringCorner.centre, from: ringCorner.onCurve, to: ringCorner.onCut)
        addCut(to: path, gap: metrics.ringGap, from: ringCorner.cutParameter, to: .pi - ringCorner.cutParameter)
        Self.addCorner(to: path, centre: left.centre, from: left.onCut, to: left.onCurve)
        Self.addSweep(to: path, centre: leftCentre, radius: curve, from: angle(left.onCurve, leftCentre), to: start)
        path.closeSubpath()
        return path
    }

    // MARK: - Pieces

    /// The rounding where an arc of `radius` about `pivot` crosses the mark
    /// `gap` out, the lower way: a circle of `rounding` outside both,
    /// tangent to both — in the ring, which gives that hair up.
    private static func corner(
        mark: MarkEllipse, from nearest: CGFloat, gap: CGFloat, rounding: CGFloat, pivot: CGPoint, radius: CGFloat
    ) -> Corner {
        let reach = radius + rounding
        let parameter = bisect(low: .pi / 2, high: nearest) { parameter in
            distance(mark.offset(parameter, by: gap + rounding), pivot) > reach
        }
        let centre = mark.offset(parameter, by: gap + rounding)
        let dx = centre.x - pivot.x
        let dy = centre.y - pivot.y
        let length = max((dx * dx + dy * dy).squareRoot(), 1e-9)
        let onCurve = CGPoint(x: pivot.x + dx / length * radius, y: pivot.y + dy / length * radius)
        return Corner(centre: centre, onCurve: onCurve, onCut: mark.offset(parameter, by: gap), cutParameter: parameter)
    }

    /// The mark's outline `gap` out, from one parameter to another: cubic
    /// pieces through its points along its tangents, smooth throughout.
    private func addCut(to path: CGMutablePath, gap: CGFloat, from start: CGFloat, to end: CGFloat) {
        let pieces = 24
        let step = (end - start) / CGFloat(pieces)
        for index in 0..<pieces {
            let from = start + step * CGFloat(index)
            let to = from + step
            let head = mark.offset(from, by: gap)
            let tail = mark.offset(to, by: gap)
            let headTangent = mark.offsetDerivative(from, by: gap)
            let tailTangent = mark.offsetDerivative(to, by: gap)
            let third = step / 3
            path.addCurve(
                to: tail,
                control1: CGPoint(x: head.x + headTangent.dx * third, y: head.y + headTangent.dy * third),
                control2: CGPoint(x: tail.x - tailTangent.dx * third, y: tail.y - tailTangent.dy * third)
            )
        }
    }

    /// An arc from one angle to another, the way their difference says (y
    /// down: CoreGraphics' `clockwise` is false for a growing angle).
    private static func addArc(to path: CGMutablePath, centre: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat) {
        path.addArc(center: centre, radius: radius, startAngle: from, endAngle: to, clockwise: to < from)
    }

    /// An arc the way the edge goes round, the angle growing (clockwise on
    /// screen), however far.
    private static func addSweep(
        to path: CGMutablePath, centre: CGPoint, radius: CGFloat, from: CGFloat, to: CGFloat
    ) {
        var sweep = (to - from).truncatingRemainder(dividingBy: 2 * .pi)
        if sweep < 0 { sweep += 2 * .pi }
        addArc(to: path, centre: centre, radius: radius, from: from, to: from + sweep)
    }

    /// A rounding, the short way from one end to the other.
    private static func addCorner(to path: CGMutablePath, centre: CGPoint, from: CGPoint, to: CGPoint) {
        let start = atan2(from.y - centre.y, from.x - centre.x)
        let turn = remainder(atan2(to.y - centre.y, to.x - centre.x) - start, 2 * .pi)
        let radius = distance(from, centre)
        addArc(to: path, centre: centre, radius: radius, from: start, to: start + turn)
    }

    private func point(on centre: CGPoint, radius: CGFloat, angle: CGFloat) -> CGPoint {
        CGPoint(x: centre.x + radius * cos(angle), y: centre.y + radius * sin(angle))
    }

    private func angle(_ point: CGPoint, _ centre: CGPoint) -> CGFloat {
        atan2(point.y - centre.y, point.x - centre.x)
    }

    private func mirrored(_ point: CGPoint) -> CGPoint {
        CGPoint(x: metrics.side - point.x, y: point.y)
    }

    private func mirrored(_ corner: Corner) -> Corner {
        Corner(
            centre: mirrored(corner.centre), onCurve: mirrored(corner.onCurve), onCut: mirrored(corner.onCut),
            cutParameter: .pi - corner.cutParameter
        )
    }

    static func distance(_ first: CGPoint, _ second: CGPoint) -> CGFloat {
        hypot(first.x - second.x, first.y - second.y)
    }

    /// The boundary between where `holds` and where it doesn't, from `low`
    /// (holds) to `high` (doesn't).
    static func bisect(low: CGFloat, high: CGFloat, while holds: (CGFloat) -> Bool) -> CGFloat {
        var low = low
        var high = high
        for _ in 0..<60 {
            let middle = (low + high) / 2
            if holds(middle) { low = middle } else { high = middle }
        }
        return (low + high) / 2
    }
}

/// The mark's outline, an ellipse, and its exact offsets: a point moved out
/// along the normal by a gap.
struct MarkEllipse: Equatable {
    let centre: CGPoint
    let radiusX: CGFloat
    let radiusY: CGFloat

    init(rect: CGRect) {
        centre = CGPoint(x: rect.midX, y: rect.midY)
        radiusX = rect.width / 2
        radiusY = rect.height / 2
    }

    /// The outline at `parameter` (0 the right end, π/2 the bottom, y down).
    func point(_ parameter: CGFloat) -> CGPoint {
        CGPoint(x: centre.x + radiusX * cos(parameter), y: centre.y + radiusY * sin(parameter))
    }

    /// The outward normal there.
    func normal(_ parameter: CGFloat) -> CGVector {
        let dx = radiusY * cos(parameter)
        let dy = radiusX * sin(parameter)
        let length = max((dx * dx + dy * dy).squareRoot(), 1e-12)
        return CGVector(dx: dx / length, dy: dy / length)
    }

    /// The outline moved out by `gap` along the normal.
    func offset(_ parameter: CGFloat, by gap: CGFloat) -> CGPoint {
        let base = point(parameter)
        let out = normal(parameter)
        return CGPoint(x: base.x + out.dx * gap, y: base.y + out.dy * gap)
    }

    /// The offset's derivative over the parameter.
    func offsetDerivative(_ parameter: CGFloat, by gap: CGFloat) -> CGVector {
        let step: CGFloat = 1e-5
        let ahead = offset(parameter + step, by: gap)
        let behind = offset(parameter - step, by: gap)
        return CGVector(dx: (ahead.x - behind.x) / (2 * step), dy: (ahead.y - behind.y) / (2 * step))
    }

    /// The outline's point nearest `point`, and how far: negative inside.
    func nearest(to point: CGPoint) -> (parameter: CGFloat, distance: CGFloat) {
        func distance(_ parameter: CGFloat) -> CGFloat {
            MarkedRingGeometry.distance(self.point(parameter), point)
        }
        // A coarse sweep, then a golden-section search round its best.
        let samples = 360
        var best: CGFloat = 0
        for index in 0..<samples {
            let parameter = 2 * .pi * CGFloat(index) / CGFloat(samples) - .pi
            if distance(parameter) < distance(best) { best = parameter }
        }
        var low = best - 2 * .pi / CGFloat(samples)
        var high = best + 2 * .pi / CGFloat(samples)
        let ratio = (CGFloat(5).squareRoot() - 1) / 2
        for _ in 0..<60 {
            let first = high - ratio * (high - low)
            let second = low + ratio * (high - low)
            if distance(first) < distance(second) { high = second } else { low = first }
        }
        let parameter = (low + high) / 2
        let dx = (point.x - centre.x) / radiusX
        let dy = (point.y - centre.y) / radiusY
        let inside = dx * dx + dy * dy < 1
        return (parameter, inside ? -distance(parameter) : distance(parameter))
    }
}
