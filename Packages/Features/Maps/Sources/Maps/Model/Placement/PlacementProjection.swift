import CoreGraphics
import Foundation

/// Where an anchor lands on the screen: the camera's projection, handed to
/// the engine as a function so the engine never knows which map draws.
///
/// Step 9 hands it the renderer's CPU projection (the same matrices the
/// vertex shader uses); the tests hand it the flat Mercator one below.
///
/// A tilted camera (#2668) also hands each anchor's **scale**: a marker is
/// that much smaller there (`MapFacesFrame.perspectiveScale`), and the pass
/// places it at that size. 1 everywhere on a flat camera.
struct PlacementProjection: Sendable {
    /// Where an anchor lands and how big a marker is there.
    struct Placed: Sendable, Equatable {
        let point: CGPoint
        /// The marker's size there over its size flat, in (0, 1].
        let scale: Double
    }

    /// The globe's outline on the screen (#2863, the owner's device
    /// 2026-12-13: faces stood past the limb, in space): a circle every
    /// marker must stand wholly inside — #2822's rule, a honeycomb cell past
    /// the horizon goes, for the whole of what is drawn.
    struct Disc: Sendable, Equatable {
        let centre: CGPoint
        let radius: Double

        /// Whether `outline` at `point` stands wholly inside: its inner
        /// box's farthest corner from the centre, plus its corner's radius,
        /// within the radius (exact for a rounded rectangle).
        func contains(_ outline: PlacementFlower.Outline, at point: CGPoint) -> Bool {
            let corner = min(max(outline.corner, 0), min(outline.halfWidth, outline.halfHeight))
            let dx = abs(Double(point.x) - Double(centre.x)) + outline.halfWidth - corner
            let dy = abs(Double(point.y) - Double(centre.y)) + outline.halfHeight - corner
            return (dx * dx + dy * dy).squareRoot() + corner <= radius + 1e-9
        }
    }

    /// Where `anchor` lands; nil when it is not visible (past the globe's
    /// horizon, behind a tilted camera).
    let placed: @Sendable (MapPoint) -> Placed?
    /// The globe's disc on the screen; nil on the flat map.
    let disc: Disc?
    /// The screen's chrome, each frame grown by its margin (#2921): no FACE
    /// stands on one — it collides with it as with another face, and takes
    /// its next slot, a smaller tier, or the dot. Empty: none (the engine's
    /// own tests).
    var keepOut: [CGRect] = []
    /// The distances between places, whatever the camera looks at (#3161).
    var metric = PlacementMetric.flat(pointsPerMapPoint: 1)
    /// The screen and its overscan, where a region says less (the globe, a
    /// tilted camera): a marker past it is not placed. Nil: no limit.
    var culling: CGRect?

    /// Whether a marker at `point` is past the screen's overscan.
    func culls(_ point: CGPoint) -> Bool {
        culling.map { !$0.contains(point) } ?? false
    }

    /// Whether `outline` at `point` overlaps none of `frames`: its bounding
    /// box against each (a face's corner near a frame's corner counts, as
    /// the chrome's own margins are rounded too). Pure.
    static func clears(
        _ frames: [CGRect], _ outline: PlacementFlower.Outline, at point: CGPoint,
        skirt: PlacementCollisionGrid.Skirt? = nil
    ) -> Bool {
        guard !frames.isEmpty else { return true }
        // Its badge hangs below it (#3046): the chrome keeps clear of it too.
        let below = max(outline.halfHeight, skirt.map { $0.dy + $0.radius } ?? 0)
        let box = CGRect(
            x: Double(point.x) - outline.halfWidth, y: Double(point.y) - outline.halfHeight,
            width: 2 * outline.halfWidth, height: outline.halfHeight + below
        )
        return !frames.contains { $0.intersects(box) }
    }

    init(_ screenPoint: @escaping @Sendable (MapPoint) -> CGPoint?, disc: Disc? = nil) {
        placed = { anchor in screenPoint(anchor).map { Placed(point: $0, scale: 1) } }
        self.disc = disc
    }

    /// A projection that sizes the markers by where they land (#2668).
    init(placing: @escaping @Sendable (MapPoint) -> Placed?, disc: Disc? = nil) {
        placed = placing
        self.disc = disc
    }

    /// The screen point `anchor` projects to, in points; nil when it is not
    /// visible.
    func screenPoint(_ anchor: MapPoint) -> CGPoint? {
        placed(anchor)?.point
    }

    /// The flat map: `origin` (the map point at the screen's top-left) maps to
    /// (0, 0), and every map point is `pointsPerMapPoint` screen points wide.
    /// A pan changes `origin` only, so it translates every anchor alike.
    static func mercator(origin: MapPoint, pointsPerMapPoint: Double) -> PlacementProjection {
        var projection = PlacementProjection { anchor in
            CGPoint(
                x: (anchor.x - origin.x) * pointsPerMapPoint,
                y: (anchor.y - origin.y) * pointsPerMapPoint
            )
        }
        projection.metric = .flat(pointsPerMapPoint: pointsPerMapPoint)
        return projection
    }

    /// The globe seen from above `globe.center`, which lands on `screenCentre`
    /// at the flat map's scale there (`MapGlobeProjection`); the far side is
    /// not visible, and its disc is the orthographic view's.
    static func globe(
        _ globe: MapGlobeProjection, screenCentre: CGPoint, pointsPerMapPoint: Double
    ) -> PlacementProjection {
        let origin = MapPoint(globe.center)
        let radius = WebMercator.worldSide / (2 * .pi) / max(cos(globe.center.latitude * .pi / 180), 0.01)
        var projection = PlacementProjection({ anchor in
            guard let point = globe.visiblePoint(for: anchor.coordinate) else { return nil }
            return CGPoint(
                x: screenCentre.x + (point.x - origin.x) * pointsPerMapPoint,
                y: screenCentre.y + (point.y - origin.y) * pointsPerMapPoint
            )
        }, disc: Disc(centre: screenCentre, radius: radius * pointsPerMapPoint))
        projection.metric = .globe(pointsPerRadian: radius * pointsPerMapPoint)
        return projection
    }
}
