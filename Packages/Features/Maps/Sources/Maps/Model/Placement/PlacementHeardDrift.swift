import CoreGraphics
import Foundation

/// The heard face drifts toward the free map's centre as it grows (DEBUG
/// `-map-free-nav` only, the owner 2026-12-17): near an edge or the chrome,
/// it no longer spills off the screen or under the top bar or the row. Only
/// the face moves, never the camera.
///
/// - From its true point, straight toward the free map's centre, by
///   `pull` of the way there, `cap` of its heard size (its larger side) at
///   most: a face already near the centre barely moves, and none ever
///   passes it.
/// - Then it keeps `margin` inside the free map, as far as the cap allows.
/// - The lens holds it there as a pinned focus (`PlacementLens.apply`): the
///   other faces lay out round it, and the faces' springs carry it there and
///   back, as they carry its growth. Past `PlacementConfig
///   .satelliteTetherShift` its true point shows, a dot and a discreet
///   tether — the satellites' (`PlacementLayout.tethers`).
///
/// Pure: the snapped map (the flag off) has none (`PlacementConfig
/// .heardDrift` nil).
struct PlacementHeardDrift: Sendable, Equatable {
    /// The farthest the heard face drifts, a share of its heard size (its
    /// larger side): about half (the owner 2026-12-17).
    var cap = Self.heardCentreDrift
    /// The share of the way to the free map's centre it drifts.
    var pull = Self.heardCentrePull

    static let standard = PlacementHeardDrift()

    // MARK: The tunables

    /// At most half the heard face's size.
    static let heardCentreDrift = 0.5
    /// Half the way to the centre: never past it.
    static let heardCentrePull = 0.5

    /// Where a heard face of half size `halves`, its true point at `point`,
    /// stands in `free`, `margin` inside it as far as the cap allows.
    func centre(of point: CGPoint, halves: CGSize, free: CGRect, margin: Double) -> CGPoint {
        let limit = cap * 2 * Double(max(halves.width, halves.height))
        let towardX = Double(free.midX - point.x), towardY = Double(free.midY - point.y)
        let distance = (towardX * towardX + towardY * towardY).squareRoot()
        guard limit > 0, distance > 1e-9 else { return point }
        let shift = min(limit, distance * pull) / distance
        let drifted = (x: Double(point.x) + towardX * shift, y: Double(point.y) + towardY * shift)
        let inside = Self.inside(free, halves: halves, at: drifted, margin: margin)
        // Inside the free map, as far as the cap allows.
        let moveX = inside.x - Double(point.x), moveY = inside.y - Double(point.y)
        let move = (moveX * moveX + moveY * moveY).squareRoot()
        let share = move > limit ? limit / move : 1
        return CGPoint(x: Double(point.x) + moveX * share, y: Double(point.y) + moveY * share)
    }

    /// `centre` moved the least for a face of half size `halves` to stand
    /// `margin` inside `area`, axis by axis; centred on an axis it cannot
    /// fit.
    private static func inside(
        _ area: CGRect, halves: CGSize, at centre: (x: Double, y: Double), margin: Double
    ) -> (x: Double, y: Double) {
        func axis(_ value: Double, _ low: Double, _ high: Double) -> Double {
            guard low <= high else { return (low + high) / 2 }
            return min(max(value, low), high)
        }
        let width = Double(halves.width) + margin, height = Double(halves.height) + margin
        return (
            x: axis(centre.x, Double(area.minX) + width, Double(area.maxX) - width),
            y: axis(centre.y, Double(area.minY) + height, Double(area.maxY) - height)
        )
    }
}

extension PlacementConfig {
    /// This config with the heard face's drift toward the free map's centre
    /// when `drifts` (`-map-free-nav`), none otherwise.
    func drifting(_ drifts: Bool) -> PlacementConfig {
        var config = self
        config.heardDrift = drifts ? .standard : nil
        return config
    }
}
