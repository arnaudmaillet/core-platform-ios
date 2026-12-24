import UIKit

/// A round face's cut for a round badge on its circle: the face less a disc
/// around the badge, with the two tips where the cut meets the circle rounded
/// off. Drawn first for the share sheet's selection check (#2719; the owner
/// 2026-12-05: "une découpe et lissage de l'avatar pour le badge", as the
/// map's row cuts its faces for a friend's mark, #2726), then for the media
/// page's Follow badge (#3151). `BadgedFaceView` wears it.
///
/// `progress` grows the cut from nothing (0, the whole face) to its size (1).
/// Every progress gives a path of the SAME points, so Core Animation morphs
/// one into the other: the cut opens as the badge comes and closes as it
/// goes, with no jump at either end.
public enum FaceBadgeCut {
    /// Points per part of the outline: the face's arc, each tip's rounding,
    /// the cut's arc. Fixed, so every progress has the same count.
    private static let faceSteps = 120
    private static let tipSteps = 10
    private static let cutSteps = 40

    /// The face of `diameter` less a disc of `cutRadius` around `center` — a
    /// point on the face's circle — each tip rounded by `tipRadius`, both
    /// scaled by `progress`.
    public static func path(
        diameter: CGFloat, center: CGPoint, cutRadius: CGFloat, tipRadius: CGFloat, progress: CGFloat
    ) -> CGPath {
        let scale = min(max(progress, 0.001), 1)
        let face = Circle(center: CGPoint(x: diameter / 2, y: diameter / 2), radius: diameter / 2)
        let cut = Circle(center: center, radius: cutRadius * scale)
        let tip = tipRadius * scale
        // Each rounding's centre: inside the face by `tip`, outside the cut by `tip`.
        guard let (first, second) = Circle(center: face.center, radius: face.radius - tip)
            .intersections(with: Circle(center: cut.center, radius: cut.radius + tip))
        else { return CGPath(ellipseIn: CGRect(x: 0, y: 0, width: diameter, height: diameter), transform: nil) }
        let tips = [first, second].map { centre in
            Tip(
                centre: centre,
                onFace: face.center + (centre - face.center) * (face.radius / (face.radius - tip)),
                onCut: cut.center + (centre - cut.center) * (cut.radius / (cut.radius + tip))
            )
        }
        let path = CGMutablePath()
        path.move(to: tips[0].onFace)
        // The face's arc the long way round, never through the cut.
        face.addArc(
            to: path, from: tips[0].onFace, to: tips[1].onFace, avoiding: face.angle(of: cut.center),
            steps: faceSteps
        )
        Circle(center: tips[1].centre, radius: tip)
            .addShortArc(to: path, from: tips[1].onFace, to: tips[1].onCut, steps: tipSteps)
        // The cut's arc on the face's side: through the point nearest its centre.
        cut.addArc(
            to: path, from: tips[1].onCut, to: tips[0].onCut, through: cut.angle(of: face.center), steps: cutSteps
        )
        Circle(center: tips[0].centre, radius: tip)
            .addShortArc(to: path, from: tips[0].onCut, to: tips[0].onFace, steps: tipSteps)
        path.closeSubpath()
        return path
    }

    private struct Tip {
        let centre: CGPoint
        let onFace: CGPoint
        let onCut: CGPoint
    }

    private struct Circle {
        let center: CGPoint
        let radius: CGFloat

        func angle(of point: CGPoint) -> CGFloat { atan2(point.y - center.y, point.x - center.x) }

        func point(at angle: CGFloat) -> CGPoint {
            CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
        }

        /// Where this circle meets `other`, or nil when they don't.
        func intersections(with other: Circle) -> (CGPoint, CGPoint)? {
            let delta = other.center - center
            let distance = hypot(delta.x, delta.y)
            guard distance > 0 else { return nil }
            let along = (radius * radius - other.radius * other.radius + distance * distance) / (2 * distance)
            let across = sqrt(max(radius * radius - along * along, 0))
            let base = center + delta * (along / distance)
            let normal = CGPoint(x: -delta.y / distance, y: delta.x / distance)
            return (base + normal * across, base - normal * across)
        }

        /// From `start` to `end`, the way that does not pass `avoided`.
        func addArc(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, avoiding avoided: CGFloat,
                    steps: Int) {
            let from = angle(of: start)
            let counterclockwise = Self.positive(angle(of: end) - from)
            let passes = Self.positive(avoided - from) < counterclockwise
            add(to: path, from: from, sweep: passes ? counterclockwise - 2 * .pi : counterclockwise, steps: steps)
        }

        /// From `start` to `end`, the way that passes `wanted`.
        func addArc(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, through wanted: CGFloat,
                    steps: Int) {
            let from = angle(of: start)
            let counterclockwise = Self.positive(angle(of: end) - from)
            let passes = Self.positive(wanted - from) < counterclockwise
            add(to: path, from: from, sweep: passes ? counterclockwise : counterclockwise - 2 * .pi, steps: steps)
        }

        /// From `start` to `end`, the short way.
        func addShortArc(to path: CGMutablePath, from start: CGPoint, to end: CGPoint, steps: Int) {
            let from = angle(of: start)
            var sweep = Self.positive(angle(of: end) - from)
            if sweep > .pi { sweep -= 2 * .pi }
            add(to: path, from: from, sweep: sweep, steps: steps)
        }

        private func add(to path: CGMutablePath, from: CGFloat, sweep: CGFloat, steps: Int) {
            for step in 1...steps {
                path.addLine(to: point(at: from + sweep * CGFloat(step) / CGFloat(steps)))
            }
        }

        /// `angle` in [0, 2π).
        private static func positive(_ angle: CGFloat) -> CGFloat {
            let turned = angle.truncatingRemainder(dividingBy: 2 * .pi)
            return turned < 0 ? turned + 2 * .pi : turned
        }
    }
}

private extension CGPoint {
    static func + (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    static func - (lhs: CGPoint, rhs: CGPoint) -> CGPoint { CGPoint(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    static func * (lhs: CGPoint, rhs: CGFloat) -> CGPoint { CGPoint(x: lhs.x * rhs, y: lhs.y * rhs) }
}
