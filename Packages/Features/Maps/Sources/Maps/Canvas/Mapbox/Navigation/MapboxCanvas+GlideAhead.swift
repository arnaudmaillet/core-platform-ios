import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore

// The faces as they will stand where a glide stops (#3213): laid out ahead,
// off the main thread, on the map as it will rest — before their covers are
// there, for a marker joins the faces with its cover only, and the glide would
// be over. The faces drawn are left alone.

/// The posts past the screen, as the canvas asks for them: the map screen's.
@MainActor
protocol MapGlidePosts: AnyObject {
    /// The map will stop on `arrival`: whether every post that will stand in
    /// `near` there is on the map, drawn yet or not, asked for if need be.
    func glideArrives(at arrival: MapRegion, near: MapRect) async -> Bool
    /// Whether they are already.
    func glideKnows(at arrival: MapRegion, near: MapRect) -> Bool
}

extension MapboxCanvas {
    func glideLooksAhead(
        within radius: CGFloat, of stop: MapPoint, found: @escaping ([MapGlideScene.Face]) -> Void
    ) {
        guard let posts = glidePosts, let frame = faces.lastFrame, frame.phase == 0 else { return }
        let way = glideWay(to: stop), visible = facesVisibleRect
        let rest = arrival(after: way), near = glideCircle(within: radius, of: stop)
        Task { [weak self] in
            guard await posts.glideArrives(at: rest, near: near), let self else { return }
            let camera = PlacementAhead(frame: frame, way: way, visible: visible, keepOut: faces.keepOut)
            guard let laid = await faces.laidAhead(store.glideCandidates(), camera) else { return }
            found(laid)
        }
    }

    /// Whether none of the posts to stand round `stop` still waits for its
    /// picture.
    func glidePostsAreDrawn(within radius: CGFloat, of stop: MapPoint) -> Bool {
        !store.awaitsPicture(in: glideCircle(within: radius, of: stop))
    }

    /// Whether the posts to stand round `stop` are on the map.
    func glideKnowsPosts(within radius: CGFloat, of stop: MapPoint) -> Bool {
        glidePosts?.glideKnows(at: arrival(after: glideWay(to: stop)), near: glideCircle(within: radius, of: stop))
            ?? false
    }

    /// The camera's way for the reticle to stand on `stop`.
    private func glideWay(to stop: MapPoint) -> SIMD2<Double> {
        MapGlideGround.way(from: MapPoint(map.coordinate(for: focusSpot)), to: stop)
    }

    /// The map shown once the camera has gone `way`.
    private func arrival(after way: SIMD2<Double>) -> MapRegion {
        var region = self.region
        let centre = MapPoint(region.center)
        region.center = MapPoint(x: centre.x + way.x, y: centre.y + way.y).coordinate
        return region
    }

    /// The ground where a face touching the circle of `radius` round `stop`
    /// has its true point.
    private func glideCircle(within radius: CGFloat, of stop: MapPoint) -> MapRect {
        let spot = focusSpot, reach = radius + CGFloat(faces.model.placement.largeDiameter / 2)
        let up = MapGlideGround.way(
            from: MapPoint(map.coordinate(for: CGPoint(x: spot.x, y: spot.y - reach))),
            to: MapPoint(map.coordinate(for: spot))
        )
        // The farther side of a tilted camera's: the ground is wider there.
        let half = hypot(up.x, up.y)
        return MapRect(x: stop.x - half, y: stop.y - half, width: 2 * half, height: 2 * half)
    }
}

extension MapboxMarkerStore.Entry {
    /// Whether its face may still come: its card is to be built, or its
    /// picture is waited for.
    func isOnItsWay(at now: CFTimeInterval) -> Bool {
        !inSource && (builtView == nil || watchUntil > now)
    }
}

extension MapboxMarkerStore {
    /// Whether a marker standing in `ground` still waits for its picture.
    func awaitsPicture(in ground: MapRect) -> Bool {
        let now = CACurrentMediaTime()
        return entries.values.contains { entry in
            entry.isOnItsWay(at: now) && ground.contains(MapPoint(entry.marker.coordinate))
        }
    }

    /// Every marker as the faces take it, the ones whose picture is on its
    /// way included — not those that waited their time for one, which may
    /// never come.
    func glideCandidates() -> [PlacementAhead.Face] {
        let now = CACurrentMediaTime()
        return order.compactMap { id in
            guard let entry = entry(id), entry.inSource || entry.isOnItsWay(at: now) else { return nil }
            let pin = (entry.marker as? MapAnnotation)?.pin
            return PlacementAhead.Face(
                candidate: PlacementCandidate(
                    id: id, anchor: MapPoint(entry.marker.coordinate),
                    priority: PlacementPriority(rank: .rest, score: sortKey(of: entry)),
                    shape: MapFaceShape.of(isText: pin?.isText).outline
                ),
                opens: pin != nil && !isLocked(entry)
            )
        }
    }
}

/// The map as it will rest at a glide's end, from the frame its lift was drawn
/// with.
struct PlacementAhead {
    /// A marker, and whether a glide may end on it.
    struct Face {
        var candidate: PlacementCandidate
        let opens: Bool
    }

    let frame: MapFacesFrame
    /// The camera's way from that frame to its rest.
    let way: SIMD2<Double>
    /// What the map showed then.
    let visible: MapRect
    /// The chrome, which stays where it is on the screen.
    let keepOut: [CGRect]

    /// What the map will show.
    var arrival: MapRect {
        MapRect(x: visible.x + way.x, y: visible.y + way.y, width: visible.width, height: visible.height)
    }

    /// Where an anchor will stand on the screen: where the ground `way` before
    /// it stood on the frame's.
    /// ⚠️ THE SAME ZOOM AND TILT ALL ALONG: a glide changes neither.
    func placed(_ anchor: MapPoint) -> MapFacePlaced? {
        frame.placed(MapFaceAnchor(MapPoint(x: anchor.x - way.x, y: anchor.y - way.y).coordinate))
    }

    /// The pass's projection there.
    func projection(_ config: PlacementConfig) -> PlacementProjection {
        var projection = PlacementProjection(placing: { [self] anchor in
            placed(anchor).map { PlacementProjection.Placed(point: $0.point, scale: $0.scale) }
        })
        projection.keepOut = keepOut
        projection.metric = frame.metric
        if frame.isPerspective {
            projection.culling = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
                .insetBy(dx: -frame.width * config.overscan, dy: -frame.height * config.overscan)
        }
        return projection
    }
}

extension MapFacesScene {
    /// `markers` laid out as they will stand once the map rests at `camera`'s
    /// end, chained from the layout drawn now; nil where the posts are grouped
    /// by place.
    func laidAhead(_ markers: [PlacementAhead.Face], _ camera: PlacementAhead) async -> [MapGlideScene.Face]? {
        guard levels.grouping.level == nil else { return nil }
        let config = model.placement
        let markers = markers.map { marker in
            // As drawn: its picture's own shape.
            var marker = marker
            if let record = model.records[marker.candidate.id] { marker.candidate.shape = record.placementShape }
            return marker
        }
        let index = await PlacementOffMain.index(markers.map(\.candidate))
        let layout = await PlacementOffMain.layout(PlacementSnapshot(
            index: index, region: PlacementRegion.covering(visible: camera.arrival, overscan: config.overscan),
            projection: camera.projection(config), previous: restingLayout ?? lastLayout, config: config
        ))
        let known = Dictionary(markers.map { ($0.candidate.id, $0) }, uniquingKeysWith: { first, _ in first })
        return layout.entries.compactMap { entry in
            guard entry.tier.isFace, let marker = known[entry.id], marker.opens else { return nil }
            return MapGlideScene.Face(
                id: entry.id, point: marker.candidate.anchor, offset: entry.offset,
                outline: .plain(
                    shape: marker.candidate.shape, tier: entry.tier, diameter: entry.diameter, config: config
                )
            )
        }
    }
}
