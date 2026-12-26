import UIKit

// The round mark (#3046, the map's faces): ONE perfectly round badge,
// seated on the face's bottom edge — most of it stands IN the face, a third
// hangs below, so a badged face stays round and never reads as a tall
// rectangle. The face is cut round it as round the oval: the gap, the rounded
// tips, no point anywhere. Its size is the caller's (a share of its face, in points); its
// gap, tips and offset are shares of its diameter, here and nowhere else.
//
// ```
//        ╭──────────╮
//       │   face     │
//        ╲   ╭──╮   ╱
//         ╰╮│ mk │╭╯     ← the tips: round arcs, tangent to both the
//           ╰────╯         outline and the cut; the mark's centre a fifth
//                          of its diameter above the face's bottom
// ```

extension AvatarMarkCut {
    /// A mark in a face's radii (its radius 1, its centre the origin, y
    /// down): its centre on the vertical axis, its half-width and
    /// half-height, and the gap the face keeps round it.
    public struct Mark: Equatable, Sendable {
        public let centreY: Double
        public let radiusX: Double
        public let radiusY: Double
        public let gap: Double

        /// Its diameter, in radii: a round mark's.
        public var diameter: Double { 2 * radiusX }
    }

    /// How far the round mark's centre sits below its face's bottom edge,
    /// over the mark's diameter: a fifth ABOVE it (#3071, the owner
    /// 2026-12-24: « 30 % dehors »). Hanging lower, at a quarter (#3046) then
    /// a tenth below, it made a badged face read as a tall rectangle. About
    /// 30 % of the mark lies outside the face, 70 % in its cut. The same on a circle, a rounded tile
    /// (#2673) and a face at its media's shape (#2785); `roundOverhang`, and
    /// the placement's footprint with it, follow.
    public static let roundOutward: CGFloat = -0.20

    /// The round mark's gap and tip rounding, over its diameter: the oval's
    /// at its width (16 pt: a 1.5 pt gap, 3 pt tips), so a round mark of
    /// the reference face's oval's width keeps the reference numbers.
    public static let roundGapShare: CGFloat = gap / markSize.width
    public static let roundTipShare: CGFloat = tipRadius / markSize.width

    /// The oval (#2756) on a face whose bottom is `halfHeight` below its
    /// centre: resting on that bottom, the reference gap.
    public static func ovalMark(halfHeight: Double = 1) -> Mark {
        Mark(centreY: markCentreY(halfHeight: halfHeight), radiusX: unit.markRadiusX, radiusY: unit.markRadiusY,
             gap: unit.gap)
    }

    /// The round mark `diameter` radii wide on a face whose bottom is
    /// `halfHeight` below its centre: centred, `roundOutward` of its diameter
    /// from that bottom, its gap its share.
    public static func roundMark(diameter: Double, halfHeight: Double = 1) -> Mark {
        Mark(centreY: halfHeight + Double(roundOutward) * diameter, radiusX: diameter / 2, radiusY: diameter / 2,
             gap: Double(roundGapShare) * diameter)
    }

    /// The round mark's tip rounding, in radii, on a face drawn
    /// `radiusPixels` wide: its share of the mark, never under
    /// `minimumTipPixels` — nor that floor past the mark's radius, so a cut
    /// closing to nothing closes, with no notch left (#3072).
    public static func roundTipRounding(diameter: Double, radiusPixels: Double) -> Double {
        max(Double(roundTipShare) * diameter, min(Double(minimumTipPixels) / max(radiusPixels, 1e-4), diameter / 2))
    }

    /// How far a round mark `diameter` points wide reaches below its face's
    /// bottom edge, in points: its centre's offset and its radius — the room
    /// it takes under its face.
    public static func roundOverhang(diameter: CGFloat) -> CGFloat {
        diameter * (roundOutward + 0.5)
    }

    /// The face of `exponent` (2 a circle; `side` its square's side, at
    /// `halfWidth` × `halfHeight` radii, #2785) less a round mark
    /// `markDiameter` points wide, with tips of `tipRadius` points (nil: its
    /// share): the UIKit twin of `cutDistance(…mark:)`, in the face's box
    /// (its top-left the origin). Built from the outline, the two tips' arcs
    /// and the cut's circle; the distance agrees with it.
    public static func roundCutPath(
        side: CGFloat, markDiameter: CGFloat, exponent: Double = 2, halfWidth: Double = 1, halfHeight: Double = 1,
        tipRadius: CGFloat? = nil
    ) -> UIBezierPath {
        let radius = Double(side / 2)
        let diameter = Double(markDiameter) / radius
        let mark = roundMark(diameter: diameter, halfHeight: halfHeight)
        let rounding = tipRadius.map { Double($0) / radius } ?? Double(roundTipShare) * diameter
        let tip = tip(exponent: exponent, radius: rounding, halfWidth: halfWidth, halfHeight: halfHeight, mark: mark)
        func point(_ x: Double, _ y: Double) -> CGPoint {
            CGPoint(x: (x + halfWidth) * radius, y: (y + halfHeight) * radius)
        }
        let cut = mark.radiusX + mark.gap
        let path = UIBezierPath()
        // On a wide face whose tip sits on its flat bottom (#3072): from the
        // right tip along the edge to the corner first, and back from the
        // left corner to the left tip after the outline.
        let flat = bottomRun(halfWidth: halfWidth, halfHeight: halfHeight) - tip.outlineRun
        if tip.outlineRun > 0 { path.move(to: point(flat, halfHeight)) }
        // The outline over the top, from the right tip round to the left one.
        let steps = 240
        let from = tip.outlineAngle, to = -Double.pi - tip.outlineAngle
        for step in 0...steps {
            let angle = from + (to - from) * Double(step) / Double(steps)
            let b = outlinePoint(angle: angle, exponent: exponent, halfWidth: halfWidth, halfHeight: halfHeight)
            if step == 0, tip.outlineRun == 0 {
                path.move(to: point(b.x, b.y))
            } else {
                path.addLine(to: point(b.x, b.y))
            }
        }
        if tip.outlineRun > 0 { path.addLine(to: point(-flat, halfHeight)) }
        // The left tip: from the outline to the cut, round its centre.
        let left = (x: -tip.centreX, y: tip.centreY)
        let leftOutline = atan2(tip.toOutlineY, -tip.toOutlineX)
        let leftCut = atan2(tip.toCutY, -tip.toCutX)
        addArc(to: path, centre: point(left.x, left.y), radius: rounding * radius, from: leftOutline, to: leftCut)
        // The cut's top, from the left tip to the right one.
        // ⚠️ OVER THE TOP, WHATEVER THE TIPS' HEIGHT (#3071): with the mark's
        // centre above the face's bottom, its tips touch the cut BELOW that
        // centre, where `atan2` turns to +π on the left and the sweep would
        // run round the mark's bottom.
        var cutLeft = atan2(left.y + rounding * tip.toCutY - mark.centreY, left.x - rounding * tip.toCutX)
        if cutLeft > 0 { cutLeft -= 2 * .pi }
        let cutRight = atan2(tip.centreY + rounding * tip.toCutY - mark.centreY, tip.centreX + rounding * tip.toCutX)
        for step in 1...steps {
            let angle = cutLeft + (cutRight - cutLeft) * Double(step) / Double(steps)
            path.addLine(to: point(cut * cos(angle), mark.centreY + cut * sin(angle)))
        }
        // The right tip: from the cut back to the outline.
        addArc(
            to: path, centre: point(tip.centreX, tip.centreY), radius: rounding * radius,
            from: atan2(tip.toCutY, tip.toCutX), to: atan2(tip.toOutlineY, tip.toOutlineX)
        )
        path.close()
        return path
    }

    /// The short arc round `centre` from angle `from` to `to`.
    private static func addArc(to path: UIBezierPath, centre: CGPoint, radius: Double, from: Double, to: Double) {
        let delta = remainder(to - from, 2 * .pi)
        path.addArc(
            withCenter: centre, radius: CGFloat(radius), startAngle: CGFloat(from), endAngle: CGFloat(from + delta),
            clockwise: delta > 0
        )
    }
}
