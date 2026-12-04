import UIKit

/// The face's cut-out for a friend's oval (#2726): the round face less the
/// oval and its ring of glass, with the two tips where the cut meets the
/// circle rounded off (the owner 2026-12-05: "arrondir les bords droit et
/// gauche du bas de l'avatar (eviter les coins pointus)").
extension MapRowCell {
    /// The radius of the rounding at each tip.
    static let cutTipRadius: CGFloat = 3

    /// The face's shape at `faceSide`, worked out once: the layout reads it.
    static let faceCut = cutPath()

    /// The round face less the oval grown by its gap, each tip a
    /// `cutTipRadius` arc tangent to both the circle and the cut.
    static func cutPath(side: CGFloat = faceSide) -> UIBezierPath {
        let geometry = CutGeometry(side: side, tipRadius: cutTipRadius)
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
}

/// The circle, the cut (an ellipse) and the arcs that round off their tips.
private struct CutGeometry {
    let circleCenter: CGPoint
    let circleRadius: CGFloat
    let cutCenter: CGPoint
    let cutRadii: CGSize
    let tipRadius: CGFloat

    init(side: CGFloat, tipRadius: CGFloat) {
        let oval = MapRowCell.domeRect(side: side).insetBy(dx: -MapRowCell.domeGap, dy: -MapRowCell.domeGap)
        circleCenter = CGPoint(x: side / 2, y: side / 2)
        circleRadius = side / 2
        cutCenter = CGPoint(x: oval.midX, y: oval.midY)
        cutRadii = CGSize(width: oval.width / 2, height: oval.height / 2)
        self.tipRadius = tipRadius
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
