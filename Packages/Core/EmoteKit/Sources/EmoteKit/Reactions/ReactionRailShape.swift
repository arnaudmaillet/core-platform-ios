import UIKit

/// The rail's shapes (#3077), Telegram's "thought bubble": the capsule, the
/// large tail circle joined to its edge (the top one since #3086) by two
/// fillets — the bulge of the recording, no seam — and the small circle on
/// its own.
enum ReactionRailShape {
    /// The capsule `rect` (its ends half circles), as a path of one
    /// structure whatever its width, so a path animation between two
    /// widths interpolates.
    static func capsule(_ rect: CGRect) -> CGPath {
        rounded(rect, radius: min(rect.width, rect.height) / 2)
    }

    /// `rect` with corners of `radius` at most (a capsule when it is the
    /// half height): a pull's taller capsule, the card it grows into (#3078).
    static func rounded(_ rect: CGRect, radius: CGFloat) -> CGPath {
        let radius = max(0, min(radius, min(rect.width, rect.height) / 2 - 0.001))
        return CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
    }

    /// The large tail circle centred on the TOP edge `edgeY` at `centreX`
    /// (#3086: the rail stands under the preview, its tail toward it), with
    /// its two concave fillets meeting the edge; its bottom reaches 1 pt
    /// inside the capsule, so the two always overlap. Telegram's web, under
    /// its rail, mirrored.
    static func tailWeb(centreX: CGFloat, edgeY: CGFloat) -> CGPath {
        let below = tailWebBelow(centreX: centreX, edgeY: edgeY)
        var flip = CGAffineTransform(translationX: 0, y: 2 * edgeY).scaledBy(x: 1, y: -1)
        return below.copy(using: &flip) ?? below
    }

    /// The web under an edge, as Telegram draws it under its rail.
    private static func tailWebBelow(centreX: CGFloat, edgeY: CGFloat) -> CGPath {
        let radius = ReactionRailLayout.largeTailDiameter / 2
        let fillet = ReactionRailLayout.filletRadius
        let reach = tailWebHalfWidth
        let path = UIBezierPath()
        path.move(to: CGPoint(x: centreX - reach, y: edgeY - 1))
        path.addLine(to: CGPoint(x: centreX - reach, y: edgeY))
        // The left fillet, from the edge down onto the circle.
        path.addArc(
            withCenter: CGPoint(x: centreX - reach, y: edgeY + fillet), radius: fillet,
            startAngle: -.pi / 2, endAngle: atan2(-fillet, reach), clockwise: true
        )
        // The circle's lower part, left to right.
        path.addArc(
            withCenter: CGPoint(x: centreX, y: edgeY), radius: radius,
            startAngle: atan2(fillet, -reach), endAngle: atan2(fillet, reach), clockwise: false
        )
        // The right fillet, back up to the edge.
        path.addArc(
            withCenter: CGPoint(x: centreX + reach, y: edgeY + fillet), radius: fillet,
            startAngle: atan2(-fillet, -reach), endAngle: -.pi / 2, clockwise: true
        )
        path.addLine(to: CGPoint(x: centreX + reach, y: edgeY - 1))
        path.close()
        return path.cgPath
    }

    /// The small circle round `centre`.
    static func dot(at centre: CGPoint) -> CGPath {
        let side = ReactionRailLayout.smallTailDiameter
        return CGPath(
            ellipseIn: CGRect(x: centre.x - side / 2, y: centre.y - side / 2, width: side, height: side),
            transform: nil
        )
    }

    /// How far the tail web reaches either side of its centre.
    static var tailWebHalfWidth: CGFloat {
        let radius = ReactionRailLayout.largeTailDiameter / 2
        let fillet = ReactionRailLayout.filletRadius
        return sqrt((radius + fillet) * (radius + fillet) - fillet * fillet)
    }
}
