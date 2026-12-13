import CoreGraphics
import CoreLocation
import Foundation
import Testing
@testable import Maps

/// **NO FACE HANGS IN SPACE** (#2863, the owner's device 2026-12-13: on the
/// globe, faces stood past its limb, at its left and top edges, large media
/// included — "we had already fixed this").
///
/// #2822 laid the honeycomb on the ground: a cell past the horizon went.
/// The flower packs its petals flat round the dot, and the lens grows the
/// focus and pushes its neighbours straight out, so neither knew the globe.
/// Every drawn marker now stands wholly inside the globe's disc on the
/// screen (`PlacementProjection.Disc`): the pass's faces, the petals as
/// packed and as held, the focus the lens grows, the faces it pushes.
///
/// The globe at zoom 1 over (0°, 0°): its disc 163 pt wide either side of
/// the screen's centre. A place with eight hidden posts 18 pt inside its
/// left limb opens into a flower; a media post focused just inside it
/// grows to the heard size and pushes a face standing between it and the
/// limb. The globe then turns west in steps, carrying the flower towards
/// the limb as the app does, each pass from the last one's memory.
@MainActor
struct PlacementGlobeDiscTests {
    private static let screenCentre = CGPoint(x: 196, y: 426)
    private static let zoom = 1.0
    private static let pointsPerMapPoint = 512 * exp2(zoom) / WebMercator.worldSide
    private static let freeArea = CGRect(x: 0, y: 110, width: 393, height: 720)
    private static let config: PlacementConfig = {
        var config = PlacementConfig.default
        config.topMediaDiameters = PlacementTopThree.mediaDiameters(screenWidth: 393)
        return config
    }()

    private static let media = PlacementShape(corner: 2 * MapFaceShape.cornerRatio, aspect: 0.8)

    private static func post(
        _ id: String, latitude: Double, longitude: Double, score: Double, shape: PlacementShape = .circle
    ) -> PlacementCandidate {
        PlacementCandidate(
            id: id, anchor: MapPoint(CLLocationCoordinate2D(latitude: latitude, longitude: longitude)),
            priority: PlacementPriority(rank: .rest, score: score), shape: shape
        )
    }

    private static let candidates: [PlacementCandidate] = {
        // The place near the left limb, and its posts a few hundred metres
        // round it.
        var all: [PlacementCandidate] = []
        for index in 0...8 {
            let id = index == 0 ? "limb-top" : "limb-\(index)"
            let latitude: Double = 10 + Double(index % 3) * 0.01
            let longitude: Double = -62 + Double(index / 3) * 0.01
            let score: Double = 1_000 - Double(index)
            let shape: PlacementShape = index % 3 == 1 ? media : .circle
            all.append(post(id, latitude: latitude, longitude: longitude, score: score, shape: shape))
        }
        // The focus, a media post inside the limb, and a face between it
        // and the limb.
        all.append(post("focus", latitude: -25, longitude: -35, score: 2_000, shape: media))
        all.append(post("edge", latitude: -30, longitude: -55, score: 900))
        all.append(post("below", latitude: -45, longitude: -30, score: 880))
        all.append(post("inner", latitude: 0, longitude: -20, score: 860))
        return all
    }()

    private static let index = PlacementIndex(candidates)

    /// The globe over `longitude`: its projection, and its disc on the
    /// screen, the orthographic view's (`MapGlobeProjection`).
    private static func globe(longitude: Double) -> (projection: PlacementProjection, centre: CGPoint, radius: Double) {
        let globe = MapGlobeProjection(center: CLLocationCoordinate2D(latitude: 0, longitude: longitude))
        let projection = PlacementProjection.globe(
            globe, screenCentre: screenCentre, pointsPerMapPoint: pointsPerMapPoint
        )
        return (projection, screenCentre, WebMercator.worldSide / (2 * Double.pi) * pointsPerMapPoint)
    }

    /// The markers of `layout` that stand out of the disc, by how far.
    private static func outside(
        _ layout: PlacementLayout, projection: PlacementProjection, centre: CGPoint, radius: Double
    ) -> [String] {
        layout.entries.compactMap { entry in
            guard let slot = index.slot(of: entry.id),
                  let point = projection.screenPoint(index.candidates[slot].anchor) else { return nil }
            let outline = PlacementLens.outline(
                tier: entry.tier, diameter: entry.diameter, shape: index.candidates[slot].shape, config: config,
                scale: 1
            )
            // The outline's farthest point from the disc's centre: its
            // inner box's farthest corner, then its corner's radius.
            let x: Double = Double(point.x) + Double(entry.offset.dx) - Double(centre.x)
            let y: Double = Double(point.y) + Double(entry.offset.dy) - Double(centre.y)
            let dx: Double = abs(x) + outline.halfWidth - outline.corner
            let dy: Double = abs(y) + outline.halfHeight - outline.corner
            let reach: Double = (dx * dx + dy * dy).squareRoot() + outline.corner
            let past = reach - radius
            return past > 1e-6 ? "\(entry.id) (\(entry.tier)) \(String(format: "%.1f", past)) pt out" : nil
        }
    }

    @Test func everyDrawnMarkerStandsInsideTheGlobesDisc() throws {
        var memory = PlacementSpread.Memory.empty
        var resting: PlacementLayout?
        var flowered = false
        // The globe turns west by 3° a pass: the place nears the limb.
        for step in 0..<6 {
            let longitude = Double(step) * 3
            let globe = Self.globe(longitude: longitude)
            let layouts = PlacementEngine.layouts(PlacementSnapshot(
                index: Self.index, region: .world, projection: globe.projection, topIDs: ["focus"],
                previous: resting, config: Self.config,
                spread: PlacementSpread(allowance: 1, memory: memory, freeArea: Self.freeArea)
            ))
            let shown = layouts.shown
            memory = shown.spreadMemory
            resting = layouts.resting
            flowered = flowered || !shown.flowers.isEmpty
            let label = "globe over \(longitude)°"
            let focus = try #require(shown.entries.first { $0.id == "focus" }, "\(label): the focus drawn")
            #expect(focus.tier == .topFirst && focus.diameter == nil, "\(label): the focus at its full size")
            let out = Self.outside(shown, projection: globe.projection, centre: globe.centre, radius: globe.radius)
            #expect(out.isEmpty, "\(label): \(out.count) past the limb: \(out)")
            guard step == 0 else { continue }
            // The face between the focus and the limb: in the grown focus's
            // way, the lens moves or shrinks it — inside — and never drops it.
            let laid = try #require(layouts.laid.entries.first { $0.id == "edge" }, "\(label): the edge laid")
            let drawn = try #require(shown.entries.first { $0.id == "edge" }, "\(label): the edge drawn")
            #expect(drawn.offset != laid.offset || drawn.diameter != laid.diameter, "\(label): the lens reached it")
        }
        #expect(flowered, "the place near the limb opens into a flower")
    }
}
