import Foundation
import Testing
import UIKit
@testable import DesignSystem

/// The mark cut into an avatar (#2756): one set of numbers, a UIKit path and
/// a signed distance that agree, and no point anywhere — on a circle and on
/// the rounded tile, at every size.
@MainActor
struct AvatarMarkCutTests {
    /// The row's numbers, unchanged: 16 × 14 at 44 pt, a 1.5 pt gap, 3 pt
    /// tips — the oval resting on the face's bottom, centred.
    @Test func theReferenceNumbersAreTheRowsOval() {
        let mark = AvatarMarkCut.markRect(side: 44)
        #expect(mark == CGRect(x: 14, y: 30, width: 16, height: 14))
        #expect(AvatarMarkCut.gap == 1.5 && AvatarMarkCut.tipRadius == 3)
        #expect(AvatarMarkCut.glyphPointSize(side: 44) == 9)
        let half = AvatarMarkCut.markRect(side: 22)
        #expect(half == CGRect(x: 7, y: 15, width: 8, height: 7), "the mark does not scale with the face")
    }

    /// The path and the distance draw the same shape: every sample clear of
    /// the edge by more than half a point falls on the same side of both.
    @Test func thePathAndTheDistanceAgree() {
        for side in [CGFloat(24), 44, 64] {
            let path = AvatarMarkCut.cutPath(side: side)
            let radius = Double(side / 2)
            let tip = AvatarMarkCut.tip(exponent: 2, radius: AvatarMarkCut.unit.tip)
            let steps = 60
            var disagreements: [CGPoint] = []
            for row in 0...steps {
                for column in 0...steps {
                    let point = CGPoint(x: side * CGFloat(column) / CGFloat(steps),
                                        y: side * CGFloat(row) / CGFloat(steps))
                    let x = Double(point.x) / radius - 1, y = Double(point.y) / radius - 1
                    let distance = AvatarMarkCut.cutDistance(x: x, y: y, exponent: 2, tip: tip) * radius
                    guard abs(distance) > 0.5 else { continue }
                    if path.contains(point) != (distance < 0) { disagreements.append(point) }
                }
            }
            #expect(disagreements.isEmpty, "\(side) pt: the path and the distance disagree at \(disagreements.prefix(5))")
        }
    }

    /// The unseen ring is a closed circle (#2899, the owner 2026-12-13),
    /// and its inner edge passes its gap under the mark, never closer, at
    /// every size: the mark rests inside the face. At the reference face the
    /// gap is the cut's own.
    @Test func theRingIsClosedAndClearsTheMarkByItsGap() {
        #expect(AvatarMarkCut.gap * AvatarMarkCut.scale(side: AvatarMarkCut.referenceSide) == 1.5)
        for side in [CGFloat(24), 44, 64, 88] {
            let width: CGFloat = 2
            let ringGap = AvatarMarkCut.gap
            let ring = AvatarMarkCut.ringPath(side: side, width: width, ringGap: ringGap)
            let centre = CGPoint(x: side / 2, y: side / 2)
            let inner = side / 2 + ringGap
            // Closed: the ring's middle line is inside it all round.
            let gaps = (0..<72).compactMap { step -> Int? in
                let angle = CGFloat(step) * .pi / 36
                let point = CGPoint(x: centre.x + (inner + width / 2) * cos(angle),
                                    y: centre.y + (inner + width / 2) * sin(angle))
                return ring.contains(point) ? nil : step * 5
            }
            #expect(gaps.isEmpty, "\(side) pt: the ring breaks at \(gaps)°")
            // The mark's outline: never nearer the ring's inner edge than the
            // gap; exactly the gap at its bottom.
            let mark = AvatarMarkCut.markRect(side: side)
            let clearances = (0..<360).map { step -> CGFloat in
                let angle = CGFloat(step) * .pi / 180
                let point = CGPoint(x: mark.midX + mark.width / 2 * cos(angle),
                                    y: mark.midY + mark.height / 2 * sin(angle))
                return inner - hypot(point.x - centre.x, point.y - centre.y)
            }
            let least = clearances.min() ?? 0
            #expect(abs(least - ringGap) < 0.001, "\(side) pt: the ring passes \(least) pt off the mark")
            #expect(!ring.contains(CGPoint(x: side / 2, y: mark.maxY + ringGap / 2)), "nothing fills the gap")
        }
    }

    /// The mark sits inside the face's outline: its distance and the face's
    /// agree at its bottom, and the cut keeps the gap above it.
    @Test func theMarkRestsOnTheFaceAndTheCutKeepsTheGap() {
        let unit = AvatarMarkCut.unit
        #expect(abs(AvatarMarkCut.markDistance(x: 0, y: 1)) < 1e-9, "the mark doesn't rest on the face's bottom")
        let markTop = unit.markCentreY - unit.markRadiusY
        let tip = AvatarMarkCut.tip(exponent: 2, radius: unit.tip)
        #expect(AvatarMarkCut.cutDistance(x: 0, y: markTop - unit.gap / 2, exponent: 2, tip: tip) > 0,
                "the gap above the mark is not cut")
        #expect(AvatarMarkCut.cutDistance(x: 0, y: markTop - unit.gap * 2, exponent: 2, tip: tip) < 0)
        // Nothing of the face is left below a tip, beside the mark.
        let below = (x: tip.centreX - tip.radius * 0.7, y: tip.centreY + tip.radius * 0.85)
        #expect(AvatarMarkCut.faceOutline(x: below.x, y: below.y, exponent: 2) < 0, "not a point of the face")
        #expect(AvatarMarkCut.cutDistance(x: below.x, y: below.y, exponent: 2, tip: tip) > 0,
                "a sliver of face survives under the mark's side")
    }

    /// The tip's rounding never goes under the minimum in pixels.
    @Test func theTipNeverDropsUnderItsPixels() {
        let small = AvatarMarkCut.tipRounding(radiusPixels: 24 * 1.5)
        #expect(small * 24 * 1.5 >= Double(AvatarMarkCut.minimumTipPixels) - 1e-9)
        let large = AvatarMarkCut.tipRounding(radiusPixels: 400)
        #expect(large == AvatarMarkCut.unit.tip, "a big face lost the reference share")
    }

    // MARK: - No point anywhere

    /// Walks the whole edge of the face less the cut — along its tangent,
    /// projected back onto it — and returns the largest turn between two
    /// steps, in degrees: a point turns tens of degrees in one step.
    private static func largestTurn(
        exponent: Double, radiusPixels: Double, halfWidth: Double = 1, halfHeight: Double = 1
    ) -> Double {
        let tip = AvatarMarkCut.tip(
            exponent: exponent, radius: AvatarMarkCut.tipRounding(radiusPixels: radiusPixels),
            halfWidth: halfWidth, halfHeight: halfHeight
        )
        func distance(_ x: Double, _ y: Double) -> Double {
            AvatarMarkCut.cutDistance(
                x: x, y: y, exponent: exponent, tip: tip, halfWidth: halfWidth, halfHeight: halfHeight
            )
        }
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
        let step = 0.004
        let start = project((0, -0.99 * halfHeight))
        var point = start
        var previous: (Double, Double)?
        var largest = 0.0
        for count in 0..<6000 {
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
            if count > 50, hypot(point.0 - start.0, point.1 - start.1) < step * 1.5 { break }
        }
        return largest
    }

    /// No corner anywhere on the edge — the cut, its tips, the outline —
    /// on a circle and on the tile, at 24 and 48 pt (3 px a point).
    @Test func theCutHasNoPointOnACircleOrATile() {
        for exponent in [2.0, 2.6] {
            for side in [24.0, 48.0] {
                let turn = Self.largestTurn(exponent: exponent, radiusPixels: side / 2 * 3)
                #expect(turn < 6, "a point at \(side) pt, exponent \(exponent): \(turn)° in one step")
            }
        }
    }

    /// A face at its media's shape (#2785, a map face 4:5 or 5:4 at its
    /// square's area): the tile of its short side run straight, its mark on
    /// its bottom edge — still no point, at 24 and 98 pt.
    @Test func aTallOrWideFaceHasNoPointEither() {
        let root = 0.8.squareRoot()
        for (width, height) in [(root, 1 / root), (1 / root, root)] {
            for side in [24.0, 98.0] {
                let turn = Self.largestTurn(
                    exponent: 2.6, radiusPixels: side / 2 * 3, halfWidth: width, halfHeight: height
                )
                #expect(turn < 6, "a point at \(side) pt, \(width)×\(height): \(turn)° in one step")
            }
            #expect(AvatarMarkCut.markDistance(x: 0, y: height, halfHeight: height).magnitude < 1e-9)
        }
        // A square face is the plain one, to the bit.
        #expect(AvatarMarkCut.faceOutline(x: 0.4, y: 0.7, exponent: 2.6, halfWidth: 1, halfHeight: 1)
            == AvatarMarkCut.faceOutline(x: 0.4, y: 0.7, exponent: 2.6))
    }
}
