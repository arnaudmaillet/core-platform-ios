import CoreGraphics
import Foundation

// A swipe's glide curves onto the post near its arrival, and stays free when
// there is none (#3213). This file is the pure half: which post a glide may
// curve onto (`MapGlideSnap`), the one arc that takes it there
// (`MapGlideArc`) and the ground under it (`MapGlideGround`).
// `MapGlideSteering` decides and runs it.
//
// ⚠️ NOT THE SNAPPED NAVIGATION #3037 DELETED: no step, no mode, nothing
// before the lift. It is the free glide, whose end alone may be corrected.

/// Which post a free glide may curve onto. Lengths are points on the screen.
/// Pure.
enum MapGlideSnap {
    /// The circle's radius on a brief swipe (the owner, 2026-12-28).
    static let brief: CGFloat = 50
    /// …and once the glide reaches `longTravel`.
    static let long: CGFloat = 70

    /// The free glide's travel from which a swipe is a long one.
    static let longTravel: CGFloat = 200
    /// A slow finger is aiming: the circle fades out on a glide this short,
    /// gone at its start, whole from its end.
    static let aiming: ClosedRange<CGFloat> = 16...41
    /// The least a glide still has to run for the circle to be whole.
    static var whole: CGFloat { aiming.upperBound }
    /// How far off the swipe's direction a post may stand, in degrees: on a
    /// brief swipe, on a long one.
    static let briefTurn = 40.0
    static let longTurn = 25.0

    /// How long a free glide of `travel` points is, 0 brief … 1 long.
    private static func length(_ travel: CGFloat) -> CGFloat { min(1, max(0, travel / longTravel)) }

    /// The circle round the predicted stop of a glide of `travel` points.
    static func radius(travel: CGFloat) -> CGFloat {
        let whole = brief + (long - brief) * length(travel)
        let fade = (travel - aiming.lowerBound) / (aiming.upperBound - aiming.lowerBound)
        return whole * min(1, max(0, fade))
    }

    /// The sharpest turn a glide of `travel` points may take, in degrees.
    static func maxTurn(travel: CGFloat) -> Double {
        briefTurn - (briefTurn - longTurn) * Double(length(travel))
    }

    /// A face the glide may curve onto: a post's, or one hiding a group.
    struct Face: Equatable {
        let id: String
        /// How far the map slides for its true point to stand on the focus
        /// spot: where a glide curved onto it ends.
        let travel: CGVector
        /// Where its face stands from its true point.
        var offset: CGVector = .zero
        /// Its outline at its plain size.
        var outline: MapFocusPick.Outline = .point
    }

    /// The face a glide let go toward `heading`, whose free travel is
    /// `free`, curves onto: among those whose edge touches the circle and
    /// that stand within the turn, the one whose centre is nearest the
    /// predicted stop. Nil: none, the glide stays free.
    static func pick(free: CGVector, heading: CGVector, among faces: [Face]) -> Face? {
        let travel = hypot(free.dx, free.dy)
        let radius = radius(travel: travel), turn = maxTurn(travel: travel)
        guard radius > 0 else { return nil }
        var nearest: (face: Face, distance: CGFloat)?
        for face in faces {
            // Where its face stands from the focus spot once the free glide
            // has stopped.
            let centre = CGPoint(
                x: free.dx - face.travel.dx + face.offset.dx, y: free.dy - face.travel.dy + face.offset.dy
            )
            guard face.outline.distance(from: .zero, centre: centre) <= radius,
                  let off = Self.turn(from: heading, to: face.travel), off <= turn else { continue }
            let distance = hypot(centre.x, centre.y)
            if nearest.map({ distance < $0.distance }) ?? true { nearest = (face, distance) }
        }
        return nearest?.face
    }

    /// The angle from `heading` to `travel`, in degrees; nil when it leads
    /// backwards or nowhere.
    static func turn(from heading: CGVector, to travel: CGVector) -> Double? {
        let ahead = Double(heading.dx * travel.dx + heading.dy * travel.dy)
        let aside = Double(heading.dx * travel.dy - heading.dy * travel.dx)
        guard ahead > 0 else { return nil }
        return atan2(abs(aside), ahead) * 180 / .pi
    }
}

/// The glide's one arc onto a post: it leaves at the finger's speed and
/// direction, never goes back, and ends on the post. A glide's (#3213) only
/// ever slows down; a short swipe's (#3235) is brisk whatever the way, and may
/// gain speed to reach a far post.
///
/// ⚠️ NEVER AN OFFSET ADDED TO THE FREE GLIDE: a strong correction then slides
/// the map backwards. It brakes harder or softer instead — its own decay
/// rate, `(speed − stop) / along`, in place of today's — and drifts aside by
/// the square of the way done, so it starts straight. Pure.
struct MapGlideArc: Equatable {
    /// The release speed, in points a second.
    let speed: Double
    /// How far the post stands along the swipe, and to its side, in points.
    let along: Double
    let side: Double
    /// The speed's decay a second; nil on a brisk arc.
    let rate: Double?
    /// When it arrives, still at the stop speed: in seconds from the lift.
    let duration: TimeInterval

    /// Nil when there is nothing to brake: a post not ahead, or a release
    /// already under the speed a glide stops at (`mapboxStopSpeed`, 35 pt/s).
    init?(speed: Double, along: Double, side: Double, stop: Double = MapFreeNavGlide.mapboxStopSpeed) {
        guard speed > stop, along > 0 else { return nil }
        self.speed = speed
        self.along = along
        self.side = side
        let rate = (speed - stop) / along
        self.rate = rate
        duration = log(speed / stop) / rate
    }

    /// The brisk one: 0.36 s, up to 0.52 s for a post far on the screen, less
    /// when the finger already goes faster than that — so it never overshoots
    /// and comes back. Nil for a post not ahead.
    init?(brisk speed: Double, along: Double, side: Double) {
        guard speed > 0, along > 0 else { return nil }
        self.speed = speed
        self.along = along
        self.side = side
        rate = nil
        duration = min(0.36 + 0.16 * min(1, along / 350), 2.5 * along / speed)
    }

    /// How far the map has slid `time` seconds after the lift: along the
    /// swipe, and to its side.
    func travelled(at time: TimeInterval) -> (along: Double, side: Double) {
        guard time < duration else { return (along, side) }
        let done = rate.map { speed * (1 - exp(-$0 * max(time, 0))) / $0 } ?? brisk(at: max(time, 0) / duration)
        let share = done / along
        return (done, side * share * share)
    }

    /// How far along at `share` of the time: the cubic from the finger's speed
    /// to the one a glide stops at.
    private func brisk(at share: Double) -> Double {
        let left = 1 - share, stop = min(MapFreeNavGlide.mapboxStopSpeed, along / duration)
        return speed * duration * share * left * left + along * share * share * (3 - 2 * share)
            - stop * duration * share * share * left
    }
}

/// How the camera's centre moves over the ground, in map points, for the map
/// to slide by a point on the screen, at one spot of it.
///
/// ⚠️ THE GLIDE RUNS ON THE GROUND, not on the screen: from Neighbourhood
/// down the camera tilts (`MapZoomTilt`), and a point up the screen covers
/// more ground than one under the thumb. On a flat map every spot has the
/// same ground. Pure.
struct MapGlideGround: Equatable {
    /// For the map to slide a point to the right, and a point down.
    let right: SIMD2<Double>
    let down: SIMD2<Double>

    /// The ground at `spot`, `under` telling what stands under a point.
    init(at spot: CGPoint, under: (CGPoint) -> MapPoint) {
        let reach: CGFloat = 4
        let across = Self.way(
            from: under(CGPoint(x: spot.x + reach, y: spot.y)), to: under(CGPoint(x: spot.x - reach, y: spot.y))
        )
        let along = Self.way(
            from: under(CGPoint(x: spot.x, y: spot.y + reach)), to: under(CGPoint(x: spot.x, y: spot.y - reach))
        )
        right = across / Double(2 * reach)
        down = along / Double(2 * reach)
    }

    /// The camera's way for the map to slide by `slide`.
    func camera(for slide: CGVector) -> SIMD2<Double> {
        right * Double(slide.dx) + down * Double(slide.dy)
    }

    /// The map's slide as the camera goes `way`; nil on no ground at all.
    func slide(for way: SIMD2<Double>) -> CGVector? {
        let area = right.x * down.y - right.y * down.x
        guard area.isFinite, abs(area) > 1e-12 else { return nil }
        return CGVector(
            dx: (way.x * down.y - way.y * down.x) / area, dy: (right.x * way.y - right.y * way.x) / area
        )
    }

    /// The way from `start` to `end`, the short one round the world.
    static func way(from start: MapPoint, to end: MapPoint) -> SIMD2<Double> {
        let side = WebMercator.worldSide
        return SIMD2(MapFacesGeo.wrapped((end.x - start.x) / side) * side, end.y - start.y)
    }
}
