import CoreLocation
import QuartzCore
import simd

// The step's bell (#2923, revision 2, the owner in chat 2026-12-15): a step
// farther than a pan goes out at most three zoom levels, across and back in,
// and the faces change ONCE, at its top — never re-laid on the way:
//
// - **Out**: the departure faces stay frozen — the same set, the same sizes,
//   each on its point of the map, never of the screen — and shrink with the
//   zoom out (their size and their offset from their anchor scale with the
//   map) while they fade.
// - **The top**: the arrival's faces, laid ahead for the arrival camera
//   (`MapFacesFrame.translated`), take their place at once.
// - **In**: they fade in and grow with the zoom in, to their own sizes at
//   the arrival, where the layout is held as after any app move (#2863).
//
// No pass runs while the bell is on (`schedulePlacement`): what the faces
// draw is the frozen departure, then the arrival laid ahead.

/// The bell's look (#2923, revision 2). Pure.
struct MapFacesBell: Equatable {
    /// The zoom it leaves at, the zoom of its top, the zoom it lands at.
    let startZoom: Double
    let topZoom: Double
    let endZoom: Double
    /// Past its top: the arrival's faces draw.
    var pastTop = false

    /// Every face's size and offset over its own, and its opacity over its
    /// own, at `zoom`: out, the departure shrinking with the map and fading
    /// to nothing at the top; in, the arrival growing with the map from the
    /// top and fading in to its own at the end.
    func look(zoom: Double) -> (scale: Double, alpha: Double) {
        let reference = pastTop ? endZoom : startZoom
        let scale = min(1, exp2(zoom - reference))
        let span = reference - topZoom
        guard span > 1e-6 else { return (scale, pastTop ? 1 : 0) }
        let alpha = min(1, max(0, (zoom - topZoom) / span))
        return (scale, alpha)
    }

    /// `instance` drawn through the look `scale` and `alpha`: its size and
    /// its offset from its anchor scaled — so it stays on its map point —
    /// its opacity dimmed.
    static func apply(_ instance: MapFaceInstance, scale: Double, alpha: Double) -> MapFaceInstance {
        var drawn = instance
        drawn.scale *= Float(scale)
        drawn.offset *= Float(scale)
        drawn.alpha *= Float(alpha)
        return drawn
    }
}

/// What the scene keeps while a bell is on: its look, and the arrival laid
/// ahead.
struct MapFacesBellRun {
    var look: MapFacesBell
    /// The arrival's camera, ahead: the frame the bell left from, moved to
    /// the arrival's centre, and the part of the world it shows.
    let arrival: MapFacesFrame
    let arrivalVisible: MapRect
    /// The face the step lands on, if the map holds it yet: it leads the
    /// arrival's three.
    let focus: () -> String?
    /// The arrival's layouts, once laid, and what they were laid from.
    var laid: (layouts: PlacementRoomLayouts, run: PlacementRun)?
    /// A layout of the arrival under way, from this data version.
    var laying: Int?
}

extension MapFacesScene {
    /// The bell begins (`MapboxCanvas.runBell`): the faces drawn now freeze,
    /// and the arrival — the camera at `arrival`, at `look.endZoom` — is
    /// laid ahead, led by `focus`.
    func beginBell(_ look: MapFacesBell, arrival: CLLocationCoordinate2D, focus: @escaping () -> String?) {
        guard let frame = lastFrame, let host, let ahead = frame.translated(to: arrival) else { return }
        let visible = MapFacesBellShift(from: frame, to: ahead).moved(host.facesVisibleRect)
        bell = MapFacesBellRun(look: look, arrival: ahead, arrivalVisible: visible, focus: focus)
        layArrival()
        setNeedsFrame()
    }

    /// The bell's top: the departure has faded, the arrival's faces take its
    /// place at once — or as soon as they are laid.
    func bellReachedTop() {
        guard bell != nil else { return }
        bell?.look.pastTop = true
        showArrival()
    }

    /// The bell is over (`completed`) or stopped by a touch. Over, the
    /// arrival's layout is the one drawn, held as after any app move (#2863);
    /// stopped, the hold lifts and a pass lays the faces where the map is.
    func endBell(completed: Bool) {
        guard let run = bell else { return }
        bell = nil
        defer { setNeedsFrame() }
        guard completed, run.look.pastTop, let laid = run.laid, lastLayout == laid.layouts.shown else {
            hold = PlacementHold()
            lastRun = nil
            return
        }
        lastRun = laid.run
        hold = PlacementHold()
        // New posts came meanwhile: a pass at the rest lays them.
        guard laid.run.dataVersion == indexVersion else { return }
        hold.hold(placing: false) { heldLayout() }
    }

    /// Each frame of a bell: no pass; the arrival laid again if new posts
    /// came before the top.
    func stepBell() {
        guard let run = bell, !run.look.pastTop, run.laying == nil,
              run.laid?.run.dataVersion != indexVersion else { return }
        layArrival()
    }

    /// The faces' instances through the bell's look at `zoom`; as they are
    /// with no bell.
    func bellLooks(
        _ layered: (instances: [MapFaceInstance], aboveHalo: Int), zoom: Double
    ) -> (instances: [MapFaceInstance], aboveHalo: Int) {
        guard let look = bell?.look else { return layered }
        let (scale, alpha) = look.look(zoom: zoom)
        return (layered.instances.map { MapFacesBell.apply($0, scale: scale, alpha: alpha) }, layered.aboveHalo)
    }

    /// The arrival's pass, off the main thread: the frame the bell left
    /// from, moved to the arrival; the step's post first among the three.
    private func layArrival() {
        guard let run = bell, indexVersion >= 0 else { return }
        let frame = run.arrival
        let camera = PlacementCamera(
            zoom: frame.zoom, visible: frame.isPerspective ? frame.groundRect() ?? run.arrivalVisible
                : run.arrivalVisible, isGlobe: false, isMoving: false, time: CACurrentMediaTime(),
            isTilted: frame.isPerspective
        )
        let region = PlacementRegion.covering(visible: camera.visible, overscan: model.placement.overscan)
        let three = run.focus().map { [$0] } ?? []
        let snapshot = placementSnapshot(frame, camera: camera, region: region).with(topIDs: three, previous: nil)
        let version = indexVersion
        bell?.laying = version
        Task { [weak self] in
            let layouts = await PlacementOffMain.layouts(snapshot)
            guard let self, bell != nil else { return }
            bell?.laying = nil
            bell?.laid = (layouts, PlacementRun(camera: camera, region: region, dataVersion: version, topIDs: three))
            if bell?.look.pastTop == true { showArrival() }
            setNeedsFrame()
        }
    }

    /// The arrival's faces in place at once — no spring: they grow with the
    /// zoom in instead.
    private func showArrival() {
        guard let laid = bell?.laid else { return }
        let now = CACurrentMediaTime()
        laidLayout = laid.layouts.laid
        restingLayout = laid.layouts.resting
        pickableLayout = laid.layouts.pickable
        #if DEBUG
        // The debug overlay (#2981): the bell's swap is a pass too.
        debugTap?.layoutWillApply(laid.layouts.shown)
        #endif
        lastLayout = laid.layouts.shown
        closingFlowers = [:]
        model.apply(laid.layouts.shown, at: now)
        model.settleAll(at: now)
        _ = setTopThree(laid.run.topIDs)
        requestPictures()
        host?.facesDidLayOut()
        setNeedsFrame()
    }
}

/// How far the bell's arrival lies from the frame it left, in the map's
/// points (`MapRect`'s units), the short way round.
struct MapFacesBellShift {
    let dx: Double
    let dy: Double

    init(from start: MapFacesFrame, to end: MapFacesFrame) {
        let from = MapPoint(CLLocationCoordinate2D(latitude: start.latitude, longitude: start.longitude))
        let to = MapPoint(CLLocationCoordinate2D(latitude: end.latitude, longitude: end.longitude))
        var dx = to.x - from.x
        let side = WebMercator.worldSide
        if dx > side / 2 { dx -= side }
        if dx < -side / 2 { dx += side }
        self.dx = dx
        dy = to.y - from.y
    }

    func moved(_ rect: MapRect) -> MapRect {
        MapRect(x: rect.x + dx, y: rect.y + dy, width: rect.width, height: rect.height)
    }
}

extension MapFacesFrame {
    /// The same camera moved on the flat map to `coordinate`, its zoom,
    /// bearing and tilt kept (#2923's bell): where the faces will land at
    /// the arrival, seen before the camera gets there. A move of the flat map
    /// is a translation of its world: the projection is this frame's, the
    /// world shifted back by the move. Nil on the globe.
    func translated(to coordinate: CLLocationCoordinate2D) -> MapFacesFrame? {
        guard phase == 0 else { return nil }
        let target = MapFacesGeo.mercator(coordinate)
        var delta = target - centre
        delta.x = MapFacesGeo.wrapped(delta.x)
        var shift = matrix_identity_double4x4
        shift.columns.3 = SIMD4(-delta.x * worldSize, -delta.y * worldSize, 0, 1)
        return MapFacesFrame(moving: self, to: coordinate, centre: centre + delta, mercatorMatrix: mercatorMatrix * shift)
    }

    private init(
        moving frame: MapFacesFrame, to coordinate: CLLocationCoordinate2D, centre: SIMD2<Double>,
        mercatorMatrix: simd_double4x4
    ) {
        width = frame.width
        height = frame.height
        zoom = frame.zoom
        latitude = coordinate.latitude
        longitude = coordinate.longitude
        bearing = frame.bearing
        pitch = frame.pitch
        phase = frame.phase
        worldSize = frame.worldSize
        self.centre = centre
        ecCentre = MapFacesGeo.ecef(coordinate)
        eyeDirection = frame.eyeDirection
        horizonCos = frame.horizonCos
        self.mercatorMatrix = mercatorMatrix
        globeMatrix = frame.globeMatrix
        centreDepth = frame.centreDepth
    }
}
