import CoreGraphics

/// How a new post's face arrives (#3108).
enum MapFaceLanding {
    /// From above, to its spot.
    case falls
    /// In place, under Reduce Motion.
    case fades
}

extension MapFacesModel {
    /// Where a landing face comes from: over its spot, larger, not there yet.
    /// The map stays where it is (#2923).
    static func above(_ goal: MapFaceMotion.Sample) -> MapFaceMotion.Sample {
        MapFaceMotion.Sample(
            dx: goal.dx, dy: goal.dy - landingHeight, scale: goal.scale * landingScale, opacity: 0, dot: 0
        ).cornered(goal.corner).aspected(goal.aspect)
    }
    /// Where a face that must not move comes from: its spot, not there yet.
    static func unseen(_ goal: MapFaceMotion.Sample) -> MapFaceMotion.Sample {
        MapFaceMotion.Sample(dx: goal.dx, dy: goal.dy, scale: goal.scale, opacity: 0, dot: 0)
            .cornered(goal.corner).aspected(goal.aspect)
    }
    static let landingHeight = 22.0
    static let landingScale = 1.5
}
