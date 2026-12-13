import CoreGraphics
import Foundation
import Testing
import UIKit
@testable import DesignSystem

/// The ring round a face that wears the mark (#2915, the owner on device,
/// 2026-12-13): it embraces the face — today's, tips included, untouched —
/// and the mark at its gap, fills the two wedges beside the mark, rounds
/// the corner where a tip meets the mark (no spike), and comes from the
/// shared numbers.
@MainActor
struct AvatarMarkRingTests {
    /// The map row's ring at the reference face: 2 pt wide, 1.5 pt off.
    private static func reference(side: CGFloat = AvatarMarkCut.referenceSide) -> MarkedRingGeometry {
        let scale = AvatarMarkCut.scale(side: side)
        return AvatarMarkCut.markedRing(side: side, width: 2 * scale, ringGap: AvatarMarkCut.gap * scale)
    }

    /// A closed edge as a polyline, fine enough that a step turns a few
    /// degrees on the smallest rounding.
    private static func points(of path: CGPath) -> [CGPoint] {
        var points: [CGPoint] = []
        path.flattened(threshold: 0.0005).applyWithBlock { element in
            switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: points.append(element.pointee.points[0])
            default: break
            }
        }
        return points
    }

    /// How far `point` is from a closed polyline.
    private static func distance(from point: CGPoint, to polyline: [CGPoint]) -> CGFloat {
        var least = CGFloat.greatestFiniteMagnitude
        for index in polyline.indices {
            let head = polyline[index]
            let tail = polyline[(index + 1) % polyline.count]
            let along = CGVector(dx: tail.x - head.x, dy: tail.y - head.y)
            let squared = along.dx * along.dx + along.dy * along.dy
            var share: CGFloat = 0
            if squared > 0 {
                share = ((point.x - head.x) * along.dx + (point.y - head.y) * along.dy) / squared
                share = min(max(share, 0), 1)
            }
            let foot = CGPoint(x: head.x + along.dx * share, y: head.y + along.dy * share)
            least = min(least, hypot(point.x - foot.x, point.y - foot.y))
        }
        return least
    }

    private static func mirrored(_ point: CGPoint, side: CGFloat) -> CGPoint {
        CGPoint(x: side - point.x, y: point.y)
    }

    // MARK: - The wedges

    /// Beside the mark, where today's closed ring left white, the ring
    /// fills; never over the mark's top.
    @Test func theRingFillsBothWedgesBesideTheMarkAndNeverItsTop() {
        let side = AvatarMarkCut.referenceSide
        let geometry = Self.reference()
        let marked = AvatarMarkCut.ringPath(side: side, width: 2, ringGap: 1.5, cut: true)
        let closed = AvatarMarkCut.ringPath(side: side, width: 2, ringGap: 1.5)
        let face = AvatarMarkCut.cutPath(side: side)
        for wedge in [geometry.ringCorner.centre, Self.mirrored(geometry.ringCorner.centre, side: side)] {
            #expect(marked.contains(wedge), "the wedge at \(wedge) is still white")
            #expect(!closed.contains(wedge) && !face.contains(wedge), "\(wedge) was not a wedge")
        }
        // The fill rises beside the mark, never above its middle: the mark's
        // top keeps its own cut.
        let mark = AvatarMarkCut.markRect(side: side)
        let edge = Self.points(of: geometry.innerEdge())
        let beside = edge.filter { $0.y > side / 2 && abs($0.x - mark.midX) < mark.width / 2 + 3 }
        #expect(!beside.isEmpty)
        #expect(beside.allSatisfy { $0.y > mark.midY }, "the ring passes over the mark")
        // Under the mark, its gap and nothing more.
        #expect(!marked.contains(CGPoint(x: mark.midX, y: mark.maxY + 0.75)))
        #expect(marked.contains(CGPoint(x: mark.midX, y: mark.maxY + 1.5 + 1)))
        #expect(!marked.contains(CGPoint(x: side / 2, y: side / 2)), "a ring, not a disc")
    }

    /// Ring ↔ face and ring ↔ mark: 1.5 pt all along the ring's inner edge
    /// — the face's round its circle and its tips, the mark's under it — and
    /// never less: round the two corners the gap only opens.
    @Test func everyGapStaysTheGapAllAlong() {
        let side = AvatarMarkCut.referenceSide
        let geometry = Self.reference()
        let face = Self.points(of: AvatarMarkCut.cutPath(side: side).cgPath)
        let corners = [geometry.ringCorner.centre, Self.mirrored(geometry.ringCorner.centre, side: side)]
        var tooNear: [CGPoint] = []
        var tooFar: [CGPoint] = []
        for point in Self.points(of: geometry.innerEdge()) {
            let toFace = Self.distance(from: point, to: face)
            let toMark = geometry.mark.nearest(to: point).distance
            let gap = min(toFace, toMark)
            if gap < 1.5 - 0.01 { tooNear.append(point) }
            // Round a corner the gap only opens.
            let onCorner = corners.contains { hypot($0.x - point.x, $0.y - point.y) < geometry.metrics.corner + 0.01 }
            if !onCorner, gap > 1.5 + 0.01 { tooFar.append(point) }
        }
        #expect(tooNear.isEmpty, "the ring comes nearer than 1.5 pt at \(tooNear.prefix(5))")
        #expect(tooFar.isEmpty, "the gap widens at \(tooFar.prefix(5))")
        // From the face's side too: no point of its edge, tips included,
        // nearer the ring than the gap.
        let ring = Self.points(of: geometry.innerEdge())
        let faceTooNear = face.filter { Self.distance(from: $0, to: ring) < 1.5 - 0.01 }
        #expect(faceTooNear.isEmpty, "the face comes too near the ring at \(faceTooNear.prefix(5))")
    }

    // MARK: - No point anywhere

    /// The largest turn between two steps along a closed polyline, in
    /// degrees: a cusp turns near 180°, a corner tens of degrees.
    private static func largestTurn(_ points: [CGPoint]) -> CGFloat {
        var largest: CGFloat = 0
        for index in points.indices {
            let previous = points[(index + points.count - 1) % points.count]
            let point = points[index]
            let next = points[(index + 1) % points.count]
            let inward = CGVector(dx: point.x - previous.x, dy: point.y - previous.y)
            let outward = CGVector(dx: next.x - point.x, dy: next.y - point.y)
            guard hypot(inward.dx, inward.dy) > 1e-6, hypot(outward.dx, outward.dy) > 1e-6 else { continue }
            let cross = inward.dx * outward.dy - inward.dy * outward.dx
            let dot = inward.dx * outward.dx + inward.dy * outward.dy
            largest = max(largest, abs(atan2(cross, dot)) * 180 / .pi)
        }
        return largest
    }

    /// The ring's inner edge turns smoothly all round: the tips' arcs leave
    /// the circle tangent, the mark's outline is smooth, and where a tip's
    /// arc meets the mark's a rounding tangent to both takes the angle — no
    /// spike of ring between the tip and the mark.
    @Test func theRingHasNoCuspAndNoSpike() {
        let geometry = Self.reference()
        let ringTurn = Self.largestTurn(Self.points(of: geometry.innerEdge()))
        #expect(ringTurn < 8, "the ring's edge turns \(ringTurn)° in one step")
        // The meeting is a rounding of the corner's radius, tangent to the
        // tip's arc (on the line between the centres) and to the mark's (on
        // its normal).
        for corner in [geometry.ringCorner] {
            #expect(abs(hypot(corner.onCurve.x - corner.centre.x, corner.onCurve.y - corner.centre.y)
                - geometry.metrics.corner) < 1e-6)
            #expect(abs(hypot(corner.onCut.x - corner.centre.x, corner.onCut.y - corner.centre.y)
                - geometry.metrics.corner) < 1e-6)
        }
        // The two cross at an angle: the corner the rounding takes off is a
        // real corner, not a sliver tapering off along the mark.
        let pivot = geometry.curveCentre
        let meet = geometry.meetPoint
        let radial = CGVector(dx: meet.x - pivot.x, dy: meet.y - pivot.y)
        let normal = geometry.mark.normal(geometry.mark.nearest(to: meet).parameter)
        let cosine = (radial.dx * normal.dx + radial.dy * normal.dy) / hypot(radial.dx, radial.dy)
        let crossing = 180 - acos(cosine) * 180 / .pi
        #expect(crossing > 30, "the tip's arc meets the mark's at \(crossing)°: nearly tangent, a spike")
    }

    // MARK: - From the numbers

    /// At the reference face the ring round a tip is the tip's 3 pt arc
    /// 1.5 pt out, about the tip's own centre, and the corner 1.2 pt. Built
    /// at twice the face (the ring's width and gap twice too), every piece
    /// is twice as far.
    @Test func theShapeComesFromTheNumbersAndScalesWithTheFace() {
        let small = Self.reference()
        #expect(abs(small.curve - (AvatarMarkCut.tipRadius + 1.5)) < 1e-9)
        #expect(abs(small.metrics.corner - 1.2) < 1e-9)
        let tipReach = hypot(small.curveCentre.x - 22, small.curveCentre.y - 22)
        #expect(abs(tipReach - (22 - AvatarMarkCut.tipRadius)) < 1e-6, "not the face's tip")
        let large = Self.reference(side: AvatarMarkCut.referenceSide * 2)
        #expect(abs(large.leaveAngle - small.leaveAngle) < 1e-6, "the curve leaves the ring elsewhere")
        let pairs: [(CGPoint, CGPoint)] = [
            (small.curveCentre, large.curveCentre), (small.meetPoint, large.meetPoint),
            (small.ringCorner.centre, large.ringCorner.centre), (small.ringCorner.onCut, large.ringCorner.onCut),
            (small.ringCorner.onCurve, large.ringCorner.onCurve),
        ]
        for (one, two) in pairs {
            #expect(hypot(two.x - one.x * 2, two.y - one.y * 2) < 1e-3, "\(one) does not scale to \(two)")
        }
        let smallBox = small.ringPath().boundingBoxOfPath
        let largeBox = large.ringPath().boundingBoxOfPath
        #expect(abs(largeBox.width - smallBox.width * 2) < 1e-3 && abs(largeBox.minX - smallBox.minX * 2) < 1e-3)
    }

    /// The ring never covers the face: no point is both.
    @Test func theRingNeverCoversTheFace() {
        let side = AvatarMarkCut.referenceSide
        let ring = AvatarMarkCut.ringPath(side: side, width: 2, ringGap: 1.5, cut: true)
        let face = AvatarMarkCut.cutPath(side: side)
        let steps = 176
        var both: [CGPoint] = []
        for row in 0...steps {
            for column in 0...steps {
                let point = CGPoint(x: side * CGFloat(column) / CGFloat(steps), y: side * CGFloat(row) / CGFloat(steps))
                if ring.contains(point), face.contains(point) { both.append(point) }
            }
        }
        #expect(both.isEmpty, "the ring covers the face at \(both.prefix(5))")
    }
}
