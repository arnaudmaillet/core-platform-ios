import CoreGraphics
@preconcurrency import MapboxMaps
import QuartzCore

// When the faces are laid, and on what (#2628): the index rebuilt when the
// markers change, a pass when the schedule says, the layout held while the
// app moves the camera (#2863).

// MARK: - Placement

extension MapFacesScene {
    func dataChanged() {
        dataVersion += 1
        rebuildIndex()
        setNeedsFrame()
    }

    private func rebuildIndex() {
        guard !isIndexing else { return }
        isIndexing = true
        let version = dataVersion
        regroupFaces()
        let anchors = levels.anchors
        let groups = levels.grouping.level != nil
        var candidates: [PlacementCandidate] = []
        candidates.reserveCapacity(model.records.count)
        for record in model.records.values where !record.isLeaving {
            var candidate = PlacementCandidate(
                id: record.id, anchor: MapPoint(record.drawnCoordinate), priority: record.priority,
                shape: record.placementShape
            )
            candidate.place = record.place
            if groups { candidate.author = levels.author?(record.id) }
            candidates.append(candidate)
        }
        Task { [weak self] in
            let built = await PlacementOffMain.index(candidates)
            guard let self else { return }
            index = built
            indexVersion = version
            levels.indexAnchors = anchors
            isIndexing = false
            if dataVersion != version { rebuildIndex() }
            setNeedsFrame()
        }
    }

    func schedulePlacement(_ frame: MapFacesFrame, now: Double) {
        #if DEBUG
        if debugTap?.holdsPasses == true { return }
        #endif
        // Nothing is laid while a level folds, nor on anchors that moved.
        guard indexVersion >= 0, !isPlacing, !levels.isFolding, levels.indexAnchors == levels.anchors, let host
        else { return }
        let camera = PlacementCamera(
            // A tilted camera shows more ground than the flat rect: up to
            // the top's far edge (#2668).
            zoom: frame.zoom, visible: frame.isPerspective ? frame.groundRect() ?? host.facesVisibleRect
                : host.facesVisibleRect, isGlobe: frame.phase > 0,
            isMoving: host.facesCameraIsMoving, time: now, isTilted: frame.isPerspective
        )
        // The top three lead (#2645).
        let decision = PlacementSchedule.decide(
            last: lastRun, camera: camera, dataVersion: indexVersion, topIDs: placedTops, keptID: glideChoice(),
            floats: heardFloats, config: model.placement, clearsChrome: !keepOut.isEmpty
        )
        // The app moves the camera (#2863): no pass mid-animation, the
        // focus through the lens, the hold lifted at rest when its layout no
        // longer covers the view (`PlacementHold`).
        switch hold.step(camera: camera, topIDs: placedTops, wantsPass: decision != .reuse) {
        case .pass: return run(frame, camera: camera)
        case .relens: return relens(frame, camera: camera)
        case .hold: return
        case .schedule: break
        }
        guard case .run = decision else {
            // ⚠️ A TURN OF THE MAP MOVES THE ANCHORS, NOT THE OFFSETS: two
            // faces pushed apart side by side would meet once the map turns
            // a quarter. The schedule knows no bearing: a turn reruns the
            // pass here, at the globe's 10 Hz, and once at rest.
            if Self.turned(from: layoutBearing, to: frame.bearing),
               now - (lastRun?.camera.time ?? 0) >= model.placement.globeInterval {
                run(frame, camera: camera)
            }
            return
        }
        run(frame, camera: camera)
    }

    /// Whether the map turned enough since the last pass to rerun it.
    nonisolated static func turned(from before: Double, to after: Double) -> Bool {
        let delta = abs((after - before).truncatingRemainder(dividingBy: 360))
        return min(delta, 360 - delta) > 1
    }

    private func run(_ frame: MapFacesFrame, camera: PlacementCamera) {
        let region = camera.isGlobe
            ? MapRect.world : PlacementRegion.covering(visible: camera.visible, overscan: model.placement.overscan)
        lastRun = PlacementRun(
            camera: camera, region: region, dataVersion: indexVersion, topIDs: placedTops, keptID: glideChoice(),
            floats: heardFloats
        )
        layoutBearing = frame.bearing
        let snapshot = placementSnapshot(frame, camera: camera, region: region)
        isPlacing = true
        let tops = snapshot.topIDs
        let anchors = levels.anchors
        Task { [weak self] in
            let started = CACurrentMediaTime()
            let layouts = await PlacementOffMain.layouts(snapshot, picks: !camera.isMoving)
            guard let self else { return }
            renderer.stats.recordPlacement((CACurrentMediaTime() - started) * 1000)
            isPlacing = false
            // The faces stand on other points since, or their level goes.
            guard levels.anchors == anchors else {
                lastRun = nil
                return setNeedsFrame()
            }
            laidLayout = layouts.laid
            restingLayout = layouts.resting
            pickableLayout = layouts.pickable
            applyLayout(layouts.shown)
            freeNavLaidOut(tops: tops)
            // The app's move began while this pass ran: it holds this one.
            hold.passLanded { heldLayout() }
        }
    }

    /// Whether every face that could touch a circle of `radius` points round
    /// `stop`, now at `point` on the screen, is laid out (#3213); `pastEdges`:
    /// its posts are known wherever it stands.
    func areLaid(within radius: Double, of stop: MapPoint, at point: CGPoint, pastEdges: Bool) -> Bool {
        guard !isPlacing, !isIndexing, let run = lastRun, let frame = lastFrame else { return false }
        let size = CGSize(width: frame.width, height: frame.height)
        return run.knows(
            run.camera.isTilted ? point : run.screenPoint(stop, size: size),
            within: radius + model.placement.largeDiameter / 2, size: size, keepOut: keepOut,
            pastEdges: pastEdges
        )
    }

    /// `layout` drawn: the faces spring to it.
    func applyLayout(_ layout: PlacementLayout) {
        #if DEBUG
        debugTap?.layoutWillApply(layout)
        #endif
        noteClosingFlowers(from: lastLayout, to: layout)
        lastLayout = layout
        if levels.opensFromDots {
            levels.opensFromDots = false
            model.enterFromTheirPlaces()
        }
        model.apply(layout, at: CACurrentMediaTime())
        requestPictures()
        onFacesLaid?(Set(layout.entries.lazy.filter(\.tier.isFace).map(\.id)))
        refreshSheets()
        setNeedsFrame()
        host?.facesDidLayOut()
    }

    /// What one pass reads for `camera` over `region`: the faces as they are
    /// grouped now, or `index` and `rings` for the level coming, which starts
    /// from nothing.
    func placementSnapshot(
        _ frame: MapFacesFrame, camera: PlacementCamera, region: MapRect, index next: PlacementIndex? = nil,
        rings: PlacementRings? = nil
    ) -> PlacementSnapshot {
        // On the globe the region is the world: a face is placed only where
        // the screen and its overscan see it, or the far edge of a zoomed
        // globe would take the faces the screen shows; and wholly inside
        // its disc (#2863, `PlacementProjection.Disc`). A tilted camera's
        // region is the bounding box of a trapezoid (#2668): its corners off
        // the screen must not take the faces' cap either.
        let screen = CGRect(x: 0, y: 0, width: frame.width, height: frame.height)
            .insetBy(dx: -frame.width * model.placement.overscan, dy: -frame.height * model.placement.overscan)
        let culls = camera.isGlobe || camera.isTilted
        var snapshot = PlacementSnapshot(
            index: next ?? index, region: region,
            // Each face at its size where it lands: smaller in the distance on
            // a tilted camera (#2668), as the shader draws it.
            projection: projection(frame, culling: culls ? screen : nil, disc: camera.isGlobe ? frame.globeDisc : nil),
            // The heard face is placed first at its size (the three no
            // longer a size, #2982), and the passes chain from the resting
            // layout, without it.
            topIDs: placedTops, previous: next == nil ? restingLayout ?? lastLayout : nil, config: model.placement,
            rings: next == nil ? placementRings(frame) : rings, freeArea: freeArea, keptID: glideChoice()
        )
        snapshot.floats = heardFloats
        return snapshot
    }

    /// The camera's projection for one pass: each face at its size where it
    /// lands, none past `culling` when given, none on the chrome (#2921).
    private func projection(
        _ frame: MapFacesFrame, culling: CGRect?, disc: PlacementProjection.Disc?
    ) -> PlacementProjection {
        var projection = PlacementProjection(placing: { anchor in
            guard let placed = frame.placed(MapFaceAnchor(anchor.coordinate)) else { return nil }
            return PlacementProjection.Placed(point: placed.point, scale: placed.scale)
        }, disc: disc)
        projection.keepOut = keepOut
        projection.culling = culling
        projection.metric = frame.metric
        return projection
    }
}

// MARK: - The hold

extension MapFacesScene {
    /// The app moves the camera (#2863, `PlacementFreeze`, the owner's
    /// device 2026-12-13): the faces keep the layout they have — the same
    /// faces on the same spots, sliding with the map — till the viewer moves
    /// the map (`releaseLayout`). A pass under way: its layout is held once
    /// it lands.
    func holdLayout() {
        hold.hold(placing: isPlacing) { heldLayout() }
    }

    /// The viewer moves the map, or changes what it shows (#2863): the hold
    /// lifts, and the pass it held back runs at the next frame.
    func releaseLayout() {
        guard hold.isHeld || hold.waitsForPass else { return }
        hold.release(lastTopIDs: lastRun?.topIDs)
        setNeedsFrame()
    }

    /// At rest after the app moved the camera (#2921, the MVP): a held face
    /// the move brought onto the chrome lifts the hold, and a pass lays the
    /// faces clear of it.
    func clearChromeAtRest(camera: CameraState) {
        guard !keepOut.isEmpty, hold.isHeld, let slots = slots(camera: camera) else { return }
        let onChrome = slots.contains { slot in !slot.isDot && keepOut.contains { $0.intersects(slot.frame) } }
        if onChrome { releaseLayout() }
    }

    /// The last pass's layout, to hold. Not on the globe or a tilted camera,
    /// where a move changes the screen distances.
    func heldLayout() -> PlacementFreeze? {
        guard let run = lastRun, let laid = laidLayout, let resting = restingLayout,
              !run.camera.isGlobe, !run.camera.isTilted else { return nil }
        return PlacementFreeze(
            laid: laid, resting: resting, camera: run.camera, region: run.region, shownFor: run.topIDs
        )
    }

    /// The held layout drawn for the three now: the focus grown, the faces
    /// in its way pushed aside (`PlacementFreeze.layout`), off the main
    /// thread.
    private func relens(_ frame: MapFacesFrame, camera: PlacementCamera) {
        guard let freeze = hold.freeze else { return }
        let snapshot = placementSnapshot(frame, camera: camera, region: freeze.region)
        let free = freeArea
        let anchors = levels.anchors
        isPlacing = true
        Task { [weak self] in
            let held = await PlacementOffMain.held(freeze, snapshot, freeArea: free)
            guard let self else { return }
            isPlacing = false
            // Lifted meanwhile: the pass it owes draws instead.
            guard hold.isHeld, levels.anchors == anchors else { return setNeedsFrame() }
            applyLayout(held)
        }
    }
}
