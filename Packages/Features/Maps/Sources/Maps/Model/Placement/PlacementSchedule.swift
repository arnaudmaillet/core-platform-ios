import Foundation

/// The region a pass lays out: the visible rect grown by the overscan on
/// each side, then snapped outward to a block grid.
///
/// The snap is what makes a pan cheap and exact: within one zoom the block
/// is fixed, so two cameras a short pan apart get the SAME region, hence the
/// same candidates and the same layout, translated. A pan that keeps the
/// screen inside the region needs no pass at all (`PlacementSchedule`).
enum PlacementRegion {
    /// The region for `visible` (Web Mercator), `overscan` a fraction of its
    /// width and height on each side.
    ///
    /// The block is the largest power of two in map points not above half
    /// the visible width, read from the double's exponent (no `log2`), so it
    /// is exact and the same on every device.
    static func covering(visible: MapRect, overscan: Double) -> MapRect {
        guard visible.width > 0, visible.height > 0, visible.width.isFinite, visible.height.isFinite else {
            return visible
        }
        let half = visible.width / 2
        let block = Double(sign: .plus, exponent: half.exponent, significand: 1)
        let grow = max(overscan, 0)
        let minX = ((visible.minX - visible.width * grow) / block).rounded(.down) * block
        let minY = ((visible.minY - visible.height * grow) / block).rounded(.down) * block
        let maxX = ((visible.maxX + visible.width * grow) / block).rounded(.up) * block
        let maxY = ((visible.maxY + visible.height * grow) / block).rounded(.up) * block
        return MapRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }
}

/// Why a pass runs.
enum PlacementTrigger: Sendable, Equatable {
    /// No pass has run yet.
    case firstPass
    /// The markers changed: a fetch landed, a filter changed.
    case dataChanged
    /// The top three changed (#2637): another face, or another rank.
    case topThreeChanged
    /// A glide chose the post it ends on (#3213), or let it go.
    case glideChoiceChanged
    /// A finger took hold of the heard face's neighbours, or let them go
    /// (#3249): they make room for it only with no finger down.
    case floatChanged
    /// The zoom crossed a band (`PlacementConfig.zoomBandStep`).
    case zoomBandCrossed
    /// The map switched between the globe and the flat map.
    case projectionChanged
    /// The screen left the laid-out region.
    case leftRegion
    /// The globe turns: distances change toward its rim, so the pass reruns
    /// at most every `PlacementConfig.globeInterval`.
    case globeTick
    /// A tilted camera moves (#2668): a pan is no translation any more —
    /// screen distances shrink toward the horizon — so the pass reruns as on
    /// the turning globe.
    case tiltTick
    /// The camera came to rest after a pass made while it moved: one last
    /// pass at the exact camera.
    case atRest
}

/// What to do with the camera as it is now.
enum PlacementDecision: Sendable, Equatable {
    /// Keep the last layout: the renderer re-projects the anchors, the
    /// offsets stay.
    case reuse
    case run(PlacementTrigger)
}

/// The camera, as the schedule reads it.
struct PlacementCamera: Sendable, Equatable {
    var zoom: Double
    /// The Web Mercator rect the screen shows.
    var visible: MapRect
    var isGlobe: Bool
    var isMoving: Bool
    /// When this camera was read, in seconds on any monotonic clock.
    var time: TimeInterval
    /// Whether the camera is tilted (#2668): its pans change screen
    /// distances, as the globe's turns do.
    var isTilted = false
}

/// What the last pass ran on.
struct PlacementRun: Sendable, Equatable {
    var camera: PlacementCamera
    var region: MapRect
    var dataVersion: Int
    /// The top three it boosted, by rank (#2637).
    var topIDs: [String] = []
    /// The post a glide chose, placed before its neighbours (#3213).
    var keptID: String?
    /// Whether the heard face floated over its neighbours (#3249).
    var floats = false

    /// Whether the posts had their faces within `reach` points of `point` on
    /// the screen, `size` large, this pass ran on (#3213).
    /// ⚠️ THE SCREEN, NOT THE REGION: the posts are asked for a screen at a
    /// time, so the overscan holds only what an earlier one left; and none has
    /// a face under the chrome (`keepOut`, #2921). `pastEdges`: the posts are
    /// known there too, and the pass laid them as far as its region goes.
    func knows(
        _ point: CGPoint, within reach: CGFloat, size: CGSize, keepOut: [CGRect], pastEdges: Bool = false
    ) -> Bool {
        let area = CGRect(x: point.x - reach, y: point.y - reach, width: 2 * reach, height: 2 * reach)
        var laid = CGRect(origin: .zero, size: size)
        // A tilted camera's region is no rectangle on the screen.
        if pastEdges, !camera.isTilted {
            let low = screenPoint(MapPoint(x: region.minX, y: region.minY), size: size)
            let high = screenPoint(MapPoint(x: region.maxX, y: region.maxY), size: size)
            laid = CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
        }
        return laid.contains(area) && !keepOut.contains { $0.intersects(area) }
    }

    /// Where `point` stood on that screen; a flat map's.
    func screenPoint(_ point: MapPoint, size: CGSize) -> CGPoint {
        CGPoint(
            x: (point.x - camera.visible.minX) / camera.visible.width * Double(size.width),
            y: (point.y - camera.visible.minY) / camera.visible.height * Double(size.height)
        )
    }
}

/// When a pass runs (#2607, "When it runs"): on a data change, on a zoom-band
/// crossing, and at rest — never on a pan of the flat map, where screen
/// distances do not change and the last layout is reused, translated. On the
/// globe, at most every `globeInterval` while it turns; on a tilted camera
/// (#2668) the same while it moves. Pure.
enum PlacementSchedule {
    /// The band `zoom` falls in.
    static func zoomBand(_ zoom: Double, step: Double) -> Int {
        guard zoom.isFinite, step > 0 else { return 0 }
        return Int((zoom / step).rounded(.down))
    }

    /// `clearsChrome` (#2921, the MVP): the faces keep off
    /// the screen's chrome, which a pan moves them under — a camera at rest
    /// anywhere but where the last pass ran runs one more pass there.
    static func decide(
        last: PlacementRun?, camera: PlacementCamera, dataVersion: Int, topIDs: [String] = [], keptID: String? = nil,
        floats: Bool = false, config: PlacementConfig = .default, clearsChrome: Bool = false
    ) -> PlacementDecision {
        guard let last else { return .run(.firstPass) }
        if dataVersion != last.dataVersion { return .run(.dataChanged) }
        if let choice = choiceChanged(since: last, topIDs: topIDs, keptID: keptID) { return .run(choice) }
        if floats != last.floats, !topIDs.isEmpty { return .run(.floatChanged) }
        if camera.isGlobe != last.camera.isGlobe || camera.isTilted != last.camera.isTilted {
            return .run(.projectionChanged)
        }
        let step = config.zoomBandStep
        if zoomBand(camera.zoom, step: step) != zoomBand(last.camera.zoom, step: step) {
            return .run(.zoomBandCrossed)
        }
        if camera.isGlobe || camera.isTilted {
            if camera.isMoving {
                // A microsecond of slack: 10.1 − 10 is a hair under 0.1.
                let due = camera.time - last.camera.time >= config.globeInterval - 1e-6
                return due ? .run(camera.isGlobe ? .globeTick : .tiltTick) : .reuse
            }
            return last.camera.isMoving ? .run(.atRest) : .reuse
        }
        if !encloses(last.region, camera.visible) { return .run(.leftRegion) }
        if !camera.isMoving, last.camera.isMoving, camera.zoom != last.camera.zoom { return .run(.atRest) }
        if clearsChrome, !camera.isMoving, camera.visible != last.camera.visible { return .run(.atRest) }
        return .reuse
    }

    /// Which choice changed: the top three, or the post a glide ends on.
    private static func choiceChanged(
        since last: PlacementRun, topIDs: [String], keptID: String?
    ) -> PlacementTrigger? {
        if topIDs != last.topIDs { return .topThreeChanged }
        return keptID == last.keptID ? nil : .glideChoiceChanged
    }

    private static func encloses(_ outer: MapRect, _ inner: MapRect) -> Bool {
        inner.minX >= outer.minX && inner.maxX <= outer.maxX && inner.minY >= outer.minY && inner.maxY <= outer.maxY
    }
}
