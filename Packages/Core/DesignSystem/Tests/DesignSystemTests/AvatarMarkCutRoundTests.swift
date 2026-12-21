import Foundation
import Testing
import UIKit
@testable import DesignSystem

/// The round mark (#3046, the map's faces): one perfectly round badge,
/// centred at the face's bottom and shifted outward by a tenth of its
/// diameter (#3071), the face cut round it with its gap and rounded tips — a UIKit
/// path and a signed distance that agree, on a circle, a rounded tile and a
/// face at its media's shape, at several sizes.
@MainActor
struct AvatarMarkCutRoundTests {
    /// The faces and marks the map draws: a 24 pt face's 12 pt mark, the
    /// reference face's, the large face's 18 pt one, the heard face's 29 pt
    /// speaker on a 134 pt face.
    static let sizes: [(side: CGFloat, mark: CGFloat)] = [(24, 12), (44, 16.72), (48, 18), (134, 29)]
    /// A circle, the app's tile, a 4:5 and a 5:4 face at its square's area,
    /// and the wide text bubbles' shapes (#3072, `halfWidth` past 1: a flat
    /// bottom edge longer than the cut).
    static let shapes: [(name: String, exponent: Double, halfWidth: Double, halfHeight: Double)] = {
        let root = 0.8.squareRoot()
        return [("circle", 2, 1, 1), ("tile", 2.6, 1, 1), ("4:5", 2.6, root, 1 / root), ("5:4", 2.6, 1 / root, root)]
            + wide
    }()
    /// The heard text bubbles (#3072): one line of text to four, 4:1 to
    /// 1.6:1, at their square's area.
    static let wide: [(name: String, exponent: Double, halfWidth: Double, halfHeight: Double)] = [4, 2.8, 2, 1.6]
        .map { ratio in ("\(ratio):1", 2.6, ratio.squareRoot(), 1 / ratio.squareRoot()) }

    /// The offset is one number (#3071): the centre a tenth of the diameter
    /// below the face's bottom, on any face's bottom; the gap and the tips
    /// are the oval's at its width; the room under the face follows.
    @Test func theRoundMarkHangsATenthOfItsDiameterBelowTheFace() {
        #expect(AvatarMarkCut.roundOutward == 0.10)
        let mark = AvatarMarkCut.roundMark(diameter: 0.8, halfHeight: 1.1)
        #expect(abs(mark.centreY - (1.1 + 0.08)) < 1e-12 && mark.radiusX == 0.4 && mark.radiusY == 0.4)
        #expect(abs(AvatarMarkCut.roundGapShare * 16 - 1.5) < 1e-9 && abs(AvatarMarkCut.roundTipShare * 16 - 3) < 1e-9)
        #expect(abs(AvatarMarkCut.roundOverhang(diameter: 16) - 9.6) < 1e-9)
        // A circle's distance, exactly.
        #expect(abs(AvatarMarkCut.markDistance(x: 0.3, y: 1.18 + 0.4, mark: mark) - (0.5 - 0.4)) < 1e-12)
    }

    /// More of the mark lies outside the face than in it — about 60 %, no
    /// longer 75 % (#3071): the cut takes a slightly deeper arc of it.
    @Test func moreOfTheMarkLiesOutsideTheFaceThanInIt() {
        for shape in Self.shapes {
            for size in Self.sizes {
                let diameter = Double(size.mark / size.side * 2)
                let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: shape.halfHeight)
                var inside = 0, total = 0
                let steps = 80
                for row in 0...steps {
                    for column in 0...steps {
                        let x = mark.radiusX * (2 * Double(column) / Double(steps) - 1)
                        let y = mark.centreY + mark.radiusY * (2 * Double(row) / Double(steps) - 1)
                        guard AvatarMarkCut.markDistance(x: x, y: y, mark: mark) < 0 else { continue }
                        total += 1
                        if AvatarMarkCut.faceOutline(x: x, y: y, exponent: shape.exponent, halfWidth: shape.halfWidth,
                                                     halfHeight: shape.halfHeight) < 0 { inside += 1 }
                    }
                }
                let outside = 1 - Double(inside) / Double(total)
                #expect(outside > 0.55 && outside < 0.7,
                        "\(shape.name) \(size): \(outside) of the mark outside the face")
            }
        }
    }

    /// The path and the distance draw the same shape: every sample clear of
    /// the edge by more than half a point falls on the same side of both —
    /// on every shape, at every size.
    @Test func theRoundPathAndTheDistanceAgree() {
        for shape in Self.shapes {
            for size in Self.sizes {
                let radius = Double(size.side / 2)
                let diameter = Double(size.mark) / radius
                let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: shape.halfHeight)
                let tip = AvatarMarkCut.tip(
                    exponent: shape.exponent, radius: Double(AvatarMarkCut.roundTipShare) * diameter,
                    halfWidth: shape.halfWidth, halfHeight: shape.halfHeight, mark: mark
                )
                let path = AvatarMarkCut.roundCutPath(
                    side: size.side, markDiameter: size.mark, exponent: shape.exponent, halfWidth: shape.halfWidth,
                    halfHeight: shape.halfHeight
                )
                let width = CGFloat(shape.halfWidth * radius * 2)
                let height = CGFloat((shape.halfHeight + diameter * 1.2) * radius + shape.halfHeight * radius)
                let steps = 70
                var disagreements: [CGPoint] = [], cut = 0
                for row in 0...steps {
                    for column in 0...steps {
                        let point = CGPoint(x: width * CGFloat(column) / CGFloat(steps),
                                            y: height * CGFloat(row) / CGFloat(steps))
                        let x = Double(point.x) / radius - shape.halfWidth
                        let y = Double(point.y) / radius - shape.halfHeight
                        let distance = AvatarMarkCut.cutDistance(
                            x: x, y: y, exponent: shape.exponent, tip: tip, halfWidth: shape.halfWidth,
                            halfHeight: shape.halfHeight, mark: mark
                        ) * radius
                        if AvatarMarkCut.faceOutline(x: x, y: y, exponent: shape.exponent, halfWidth: shape.halfWidth,
                                                     halfHeight: shape.halfHeight) < 0, distance > 0.5 { cut += 1 }
                        guard abs(distance) > 0.5 else { continue }
                        if path.contains(point) != (distance < 0) { disagreements.append(point) }
                    }
                }
                #expect(disagreements.isEmpty,
                        "\(shape.name) \(size): the path and the distance disagree at \(disagreements.prefix(4))")
                #expect(cut > 0, "\(shape.name) \(size): nothing of the face is cut")
            }
        }
    }

    /// ⚠️ A WIDE FACE IS CUT BY ITS BADGE ONLY (#3072, the owner's device:
    /// a heard text bubble's bottom edge cut over 140–170 pt, a foot at each
    /// end). Along its bottom edge the cut spans the badge, its gap and its
    /// two tips, centred — never the flat run between its corners — and its
    /// tips touch the flat edge beside the badge.
    @Test func aWideFaceIsCutByItsBadgeOnly() {
        for shape in Self.wide {
            // The heard tile: its square 140 pt (`MapTextTile.side`), the 29 pt seat.
            let radius = 70.0, diameter = 29 / radius
            let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: shape.halfHeight)
            let rounding = AvatarMarkCut.roundTipRounding(diameter: diameter, radiusPixels: radius * 3)
            let tip = AvatarMarkCut.tip(
                exponent: shape.exponent, radius: rounding, halfWidth: shape.halfWidth,
                halfHeight: shape.halfHeight, mark: mark
            )
            #expect(tip.outlineRun > 0, "\(shape.name): the tip is not on the flat bottom")
            let span = Self.cutSpan(shape, tip: tip, mark: mark) * radius
            let most = (diameter / 2 + mark.gap + 2 * rounding) * 2 * radius
            #expect(span > 0 && span < most, "\(shape.name): the cut spans \(span) pt, the badge's at most \(most) pt")
            let path = AvatarMarkCut.roundCutPath(
                side: 140, markDiameter: 29, exponent: shape.exponent, halfWidth: shape.halfWidth,
                halfHeight: shape.halfHeight
            )
            // The path's bottom edge runs whole beside the cut: on the flat
            // run, between the tip's contact and the corner.
            let run = AvatarMarkCut.bottomRun(halfWidth: shape.halfWidth, halfHeight: shape.halfHeight)
            let beside = CGPoint(
                x: (shape.halfWidth + run - tip.outlineRun / 2) * radius, y: (2 * shape.halfHeight - 0.02) * radius
            )
            #expect(path.contains(beside), "\(shape.name): the bottom edge is cut beside the badge")
        }
    }

    /// A cut closing to nothing closes (#3072): a residual badge of a
    /// hundredth of a radius leaves no notch the size of its tips' floor.
    @Test func aClosingCutLeavesNoNotch() {
        for shape in Self.shapes {
            let radius = 70.0, diameter = 0.01
            let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: shape.halfHeight)
            let tip = AvatarMarkCut.tip(
                exponent: shape.exponent,
                radius: AvatarMarkCut.roundTipRounding(diameter: diameter, radiusPixels: radius * 3),
                halfWidth: shape.halfWidth, halfHeight: shape.halfHeight, mark: mark
            )
            let span = Self.cutSpan(shape, tip: tip, mark: mark) * radius
            #expect(span < 1.5, "\(shape.name): a closing cut still spans \(span) pt")
        }
    }

    /// How wide the cut is along the face's bottom edge, a hair inside it,
    /// in radii: where the face is, but the face less the cut is not.
    private static func cutSpan(
        _ shape: (name: String, exponent: Double, halfWidth: Double, halfHeight: Double),
        tip: AvatarMarkCut.Tip, mark: AvatarMarkCut.Mark
    ) -> Double {
        let samples = 4000, y = shape.halfHeight - 0.004
        var cut = 0
        for index in 0...samples {
            let x = shape.halfWidth * (2 * Double(index) / Double(samples) - 1)
            guard AvatarMarkCut.faceOutline(x: x, y: y, exponent: shape.exponent, halfWidth: shape.halfWidth,
                                            halfHeight: shape.halfHeight) < 0 else { continue }
            let distance = AvatarMarkCut.cutDistance(
                x: x, y: y, exponent: shape.exponent, tip: tip, halfWidth: shape.halfWidth,
                halfHeight: shape.halfHeight, mark: mark
            )
            if distance > 0 { cut += 1 }
        }
        return Double(cut) * 2 * shape.halfWidth / Double(samples)
    }

    /// No corner anywhere on the edge of the face less the round cut: its
    /// tips are arcs tangent to the outline and the cut.
    @Test func theRoundCutHasNoPoint() {
        for shape in Self.shapes {
            for size in Self.sizes {
                let radius = Double(size.side / 2)
                let diameter = Double(size.mark) / radius
                let mark = AvatarMarkCut.roundMark(diameter: diameter, halfHeight: shape.halfHeight)
                let tip = AvatarMarkCut.tip(
                    exponent: shape.exponent,
                    radius: AvatarMarkCut.roundTipRounding(diameter: diameter, radiusPixels: radius * 3),
                    halfWidth: shape.halfWidth, halfHeight: shape.halfHeight, mark: mark
                )
                let turn = Self.largestTurn { x, y in
                    AvatarMarkCut.cutDistance(
                        x: x, y: y, exponent: shape.exponent, tip: tip, halfWidth: shape.halfWidth,
                        halfHeight: shape.halfHeight, mark: mark
                    )
                } start: { (0, -0.99 * shape.halfHeight) }
                #expect(turn < 6, "a point on the \(shape.name) at \(size): \(turn)° in one step")
            }
        }
    }

    /// Walks the zero line of `distance` from `start`, along its tangent,
    /// and returns the largest turn between two steps, in degrees.
    private static func largestTurn(
        _ distance: (Double, Double) -> Double, start: () -> (Double, Double)
    ) -> Double {
        func gradient(_ x: Double, _ y: Double) -> (Double, Double) {
            let e = 1e-6
            return ((distance(x + e, y) - distance(x - e, y)) / (2 * e),
                    (distance(x, y + e) - distance(x, y - e)) / (2 * e))
        }
        func project(_ point: (Double, Double)) -> (Double, Double) {
            var (x, y) = point
            for _ in 0..<4 {
                let (gx, gy) = gradient(x, y)
                let squared = gx * gx + gy * gy
                guard squared > 1e-12 else { break }
                let d = distance(x, y)
                x -= d * gx / squared
                y -= d * gy / squared
            }
            return (x, y)
        }
        let step = 0.003
        let first = project(start())
        var point = first
        var previous: (Double, Double)?
        var largest = 0.0
        for count in 0..<8000 {
            let (gx, gy) = gradient(point.0, point.1)
            let length = (gx * gx + gy * gy).squareRoot()
            let tangent = (-gy / length, gx / length)
            if let previous {
                let cross = previous.0 * tangent.1 - previous.1 * tangent.0
                let dot = previous.0 * tangent.0 + previous.1 * tangent.1
                largest = max(largest, abs(atan2(cross, dot)) * 180 / .pi)
            }
            previous = tangent
            point = project((point.0 + step * tangent.0, point.1 + step * tangent.1))
            if count > 50, hypot(point.0 - first.0, point.1 - first.1) < step * 1.5 { break }
        }
        return largest
    }
}
