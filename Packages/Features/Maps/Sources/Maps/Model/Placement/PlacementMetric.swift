import Foundation
import simd

/// How far apart two places stand, in screen points, wherever the camera
/// looks (#3161): a pan changes none of these distances, so which city keeps
/// its ring and which gives way follows the zoom alone. On the globe the
/// screen's own distances shrink toward the limb; these are measured along
/// the ground.
enum PlacementMetric: Sendable, Equatable {
    /// The flat map: screen points per map point.
    case flat(pointsPerMapPoint: Double)
    /// The globe: screen points per radian of ground, as its centre shows it.
    case globe(pointsPerRadian: Double)

    /// Where `point` stands, in points.
    func position(_ point: MapPoint) -> SIMD3<Double> {
        switch self {
        case .flat(let scale):
            return SIMD3(point.x * scale, point.y * scale, 0)
        case .globe(let radius):
            let coordinate = point.coordinate
            let latitude = coordinate.latitude * .pi / 180, longitude = coordinate.longitude * .pi / 180
            let across = cos(latitude)
            return SIMD3(across * cos(longitude), across * sin(longitude), sin(latitude)) * radius
        }
    }

    /// The distance between two positions, in points.
    func distance(_ one: SIMD3<Double>, _ other: SIMD3<Double>) -> Double {
        let straight = simd_length(one - other)
        guard case .globe(let radius) = self, radius > 0 else { return straight }
        return 2 * radius * asin(min(straight / (2 * radius), 1))
    }

    /// `position` moved straight away from `other` until it stands
    /// `distance` from it. As it is when the two are one point.
    func moved(_ position: SIMD3<Double>, awayFrom other: SIMD3<Double>, to distance: Double) -> SIMD3<Double> {
        let away = position - other
        let length = simd_length(away)
        guard length > 1e-9 else { return position }
        let moved = other + away / length * distance
        guard case .globe(let radius) = self, simd_length(moved) > 0 else { return moved }
        return simd_normalize(moved) * radius
    }

    /// The scale it is measured at, in points per radian of the equator: a
    /// zoom changes it, a pan does not.
    var scale: Double {
        switch self {
        case .flat(let scale): scale * WebMercator.worldSide / (2 * .pi)
        case .globe(let radius): radius
        }
    }
}
