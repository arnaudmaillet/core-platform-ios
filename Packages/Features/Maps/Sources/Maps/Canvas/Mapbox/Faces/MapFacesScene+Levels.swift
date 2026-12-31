import CoreGraphics
import CoreLocation
import QuartzCore

// The places the faces are drawn with (#3161): the cities in a city view, the
// countries in a country view, none in a street view — and the one movement
// between the last two. A city and a country never show together: the faces
// fold into the place they leave, and only once nothing is drawn does the
// other level come out of it — laid meanwhile, so that it comes at once. The
// heard face stays through it.

/// What the screen groups the faces by now.
struct MapFaceGrouping: Equatable {
    /// Nil in a street view: each post on its own point.
    var level: MapPlaceScale.Naming?
    /// The places the server counts at this level.
    var places: [PlacementRings.Place] = []
    /// The server names no city: the posts are grouped by how close they
    /// stand.
    var byCloseness = false
}

/// The place a face is drawn with: its id and its true point.
struct MapFaceHome: Equatable {
    let id: String
    let centre: CLLocationCoordinate2D

    static func == (lhs: MapFaceHome, rhs: MapFaceHome) -> Bool {
        lhs.id == rhs.id && lhs.centre.latitude == rhs.centre.latitude && lhs.centre.longitude == rhs.centre.longitude
    }
}

/// What the scene keeps for the places.
struct MapFacesLevels {
    /// How the faces are grouped now, and how they will be once the level
    /// under way has folded.
    var grouping = MapFaceGrouping()
    var next: MapFaceGrouping?
    var foldedAt: CFTimeInterval = 0
    /// The place of the face `id` at a level; nil: on its own.
    var home: ((_ id: String, _ level: MapPlaceScale.Naming) -> MapFaceHome?)?
    /// Who published the post of face `id`, once known.
    var author: ((_ id: String) -> String?)?
    /// The names are to be laid again: a level folds, a badge came under a
    /// face whose layout is held.
    var onNamesStale: (() -> Void)?
    /// The level coming, laid while the other folds.
    var prepared: MapPreparedLevel?

    /// The anchors the records stand on, counted: a pass or an index read on
    /// older ones is thrown away.
    var anchors = 0
    var indexAnchors = 0

    /// The next layout brings each face out of its place's dot: the
    /// countries just folded.
    var opensFromDots = false

    /// A level is folding into its places.
    var isFolding: Bool { next != nil }

    /// The fold's springs, and the longest it may take, in seconds.
    static let response = 0.2
    static let longest = 0.35
    /// The branches and the dots of a level that goes fade over this.
    static let fade = 0.15
}

/// The faces grouped by the next level and laid, before it shows.
struct MapPreparedLevel {
    let grouping: MapFaceGrouping
    let layouts: PlacementRoomLayouts
}

/// A ring the last layout dropped, drawn while it fades (#2863, #3161): its
/// faces, and its dot where it stood, whatever its faces now stand for.
struct MapClosingFlower: Equatable {
    let petals: [String]
    let anchor: MapFaceAnchor
    let since: CFTimeInterval

    /// How much of it shows at `time`.
    func share(at time: CFTimeInterval) -> Double {
        min(max(1 - (time - since) / MapFacesLevels.fade, 0), 1)
    }
}

extension MapFacesScene {
    /// The faces are grouped by `grouping` from now on. From the cities to
    /// the countries or back, the level on the screen folds first.
    func setGrouping(_ grouping: MapFaceGrouping) {
        if levels.isFolding {
            guard levels.next != grouping else { return }
            levels.next = grouping
            return prepareNext()
        }
        guard levels.grouping != grouping else { return }
        let before = levels.grouping.level
        guard let before, let after = grouping.level, before != after, let frame = lastFrame,
              !model.drawOrder.isEmpty else {
            if levels.grouping.level != grouping.level { forgetRings() }
            levels.grouping = grouping
            // What was read for the last grouping is thrown away.
            levels.anchors += 1
            return dataChanged()
        }
        fold(to: grouping, zoomingIn: after == .cities, frame: frame)
    }

    /// The level on the screen goes: every face into its place's dot, or,
    /// from a country, toward its own city; nothing is laid till it has.
    private func fold(to grouping: MapFaceGrouping, zoomingIn: Bool, frame: MapFacesFrame) {
        let now = CACurrentMediaTime()
        levels.next = grouping
        levels.foldedAt = now
        levels.anchors += 1
        hold.release(lastTopIDs: lastRun?.topIDs)
        for (key, ring) in openRings() { closingFlowers[key] = ring }
        lastLayout = nil
        laidLayout = nil
        restingLayout = nil
        pickableLayout = nil
        model.quickSprings = MapFaceQuickSprings(response: MapFacesLevels.response, until: now + MapFacesLevels.longest)
        // Read first: `home` may look at the faces itself.
        var spots: [String: CGVector] = [:]
        for id in model.drawOrder {
            guard let record = model.records[id] else { continue }
            guard zoomingIn else {
                if record.place != nil { spots[id] = .zero }
                continue
            }
            let city = levels.home?(id, .cities)?.centre ?? record.coordinate
            if let here = frame.screenPoint(record.anchor), let there = frame.screenPoint(MapFaceAnchor(city)) {
                spots[id] = CGVector(dx: there.x - here.x, dy: there.y - here.y)
            }
        }
        model.fold(at: now, to: spots, staying: placedTops.first)
        levels.onNamesStale?()
        setNeedsFrame()
        prepareNext()
    }

    /// The level coming laid now, off the main thread, for the frame the
    /// other is gone. The markers that come with it are in: they follow the
    /// scale in the same turn of the main thread.
    private func prepareNext() {
        levels.prepared = nil
        guard let next = levels.next, let level = next.level else { return }
        Task { [weak self] in
            guard let self, levels.next == next, let frame = lastFrame, let host else { return }
            var candidates: [PlacementCandidate] = []
            candidates.reserveCapacity(model.records.count)
            for record in model.records.values where !record.isLeaving {
                let home = levels.home?(record.id, level)
                var candidate = PlacementCandidate(
                    id: record.id, anchor: MapPoint(home?.centre ?? record.coordinate), priority: record.priority,
                    shape: record.placementShape
                )
                candidate.place = home?.id
                candidate.author = levels.author?(record.id)
                candidates.append(candidate)
            }
            let camera = PlacementCamera(
                zoom: frame.zoom, visible: host.facesVisibleRect, isGlobe: frame.phase > 0, isMoving: false,
                time: CACurrentMediaTime(), isTilted: frame.isPerspective
            )
            let index = await PlacementOffMain.index(candidates)
            guard levels.next == next else { return }
            let layouts = await PlacementOffMain.layouts(placementSnapshot(
                frame, camera: camera, region: .world, index: index, rings: rings(next, frame, memory: .empty)
            ))
            guard levels.next == next else { return }
            levels.prepared = MapPreparedLevel(grouping: next, layouts: layouts)
        }
    }

    /// One frame of the fold: once nothing shows, the other level comes out.
    func stepFold(at now: CFTimeInterval) {
        guard let next = levels.next else { return }
        guard model.isFoldedAway || now - levels.foldedAt >= MapFacesLevels.longest else { return }
        // Out of their place's dot; toward the countries, out of the city.
        levels.opensFromDots = !(levels.grouping.level == .cities && next.level == .countries)
        let prepared = levels.prepared
        levels.prepared = nil
        levels.next = nil
        levels.grouping = next
        levels.anchors += 1
        closingFlowers.removeAll()
        model.finishFold(at: now)
        // It comes as fast as the other went.
        model.quickSprings = MapFaceQuickSprings(response: MapFacesLevels.response, until: now + MapFacesLevels.longest)
        forgetRings()
        regroupFaces()
        dataChanged()
        // The pass that follows lays it again on the camera of then.
        guard let prepared, prepared.grouping == next else { return }
        laidLayout = prepared.layouts.laid
        restingLayout = prepared.layouts.resting
        pickableLayout = prepared.layouts.pickable
        applyLayout(prepared.layouts.shown)
    }

    /// Another level, or none: nothing it showed says what the next one does.
    private func forgetRings() {
        lastRun = nil
        lastLayout?.ringMemory = .empty
        laidLayout?.ringMemory = .empty
        restingLayout?.ringMemory = .empty
    }

    /// Each face's place now, before the index reads the anchors. What is
    /// drawn stays where it is on the screen; the layouts follow.
    func regroupFaces() {
        guard !levels.isFolding else { return }
        let level = levels.grouping.level
        let rings = openRings()
        var moved: [String: CGVector] = [:]
        var changed: [String] = []
        for (id, record) in model.records where !record.isLeaving {
            var home: MapFaceHome?
            if let level { home = levels.home?(id, level) }
            guard record.place != home?.id || !record.stands(at: home?.centre) else { continue }
            let shift = shift(of: record, to: home)
            guard model.regroup(id, place: home?.id, home: home?.centre, moved: shift) else { continue }
            changed.append(id)
            moved[id] = shift
        }
        guard !changed.isEmpty else { return }
        levels.anchors += 1
        lastRun = nil
        if hold.isHeld { hold.release(lastTopIDs: nil) }
        let others = Set(changed)
        lastLayout = lastLayout?.shifted(moved, without: others.subtracting(moved.keys))
        // The next pass lays them afresh.
        laidLayout = laidLayout?.shifted([:], without: others)
        restingLayout = restingLayout?.shifted([:], without: others)
        pickableLayout = pickableLayout?.shifted([:], without: others)
        // A ring whose dot stood on one of them fades where it was.
        for (key, ring) in rings {
            let id = Self.tetheredID(key) ?? key
            guard others.contains(id) else { continue }
            closingFlowers[key] = ring
            lastLayout?.flowers[id] = nil
            lastLayout?.tethers.remove(id)
        }
    }

    /// How far on the screen `record`'s anchor goes to stand at `home`.
    private func shift(of record: MapFaceRecord, to home: MapFaceHome?) -> CGVector? {
        let to = home.map { MapFaceAnchor($0.centre) } ?? MapFaceAnchor(record.coordinate)
        guard let here = lastFrame?.screenPoint(record.anchor),
              let there = lastFrame?.screenPoint(to) else { return nil }
        return CGVector(dx: there.x - here.x, dy: there.y - here.y)
    }

    /// The face `id` has just come: with its place at once.
    ///
    /// ⚠️ NEVER LEFT TO `regroupFaces` (#3238): that one moves the faces laid
    /// already, and throws away the pass under way. Posts come a few at each
    /// frame, so every pass was thrown away till the last had come, and a
    /// viewful stayed empty for over a second. No layout holds this one yet.
    func placeNew(_ id: String) {
        guard !levels.isFolding, let level = levels.grouping.level, let record = model.records[id],
              let home = levels.home?(id, level) else { return }
        model.regroup(id, place: home.id, home: home.centre, moved: shift(of: record, to: home))
        // Laid at the next pass, whatever layout an app's camera move held.
        if hold.isHeld { hold.release(lastTopIDs: nil) }
    }

    /// The rings a pass reads: none in a street view.
    func placementRings(_ frame: MapFacesFrame) -> PlacementRings? {
        rings(levels.grouping, frame, memory: (restingLayout ?? lastLayout)?.ringMemory ?? .empty)
    }

    private func rings(
        _ grouping: MapFaceGrouping, _ frame: MapFacesFrame, memory: PlacementRings.Memory
    ) -> PlacementRings? {
        guard let level = grouping.level else { return nil }
        return PlacementRings(
            places: grouping.places, byCloseness: grouping.byCloseness, memory: memory,
            // A country's faces reach over its neighbours and the sea: at that
            // scale no small country would keep a ring.
            land: level == .cities ? Self.spreadLand : nil, bearing: frame.bearing
        )
    }

    /// The rings drawn now, each with where its dot stands.
    func openRings() -> [String: MapClosingFlower] {
        let now = CACurrentMediaTime()
        var rings: [String: MapClosingFlower] = [:]
        for (key, petals) in Self.drawnFlowers(lastLayout) {
            guard let record = model.records[Self.tetheredID(key) ?? key] else { continue }
            rings[key] = MapClosingFlower(petals: petals, anchor: record.anchor, since: now)
        }
        return rings
    }
}

extension MapFacesFrame {
    /// The distances between places at this frame's scale, the same wherever
    /// the camera looks (`PlacementMetric`).
    var metric: PlacementMetric {
        let flat = PlacementMetric.flat(pointsPerMapPoint: worldSize / WebMercator.worldSide)
        guard phase >= 0.5 else { return flat }
        // The ground at the centre: a hundredth of a degree to the north, or
        // to the south near the pole.
        let step = latitude > 80 ? -0.01 : 0.01
        let here = project(MapFaceAnchor(CLLocationCoordinate2D(latitude: latitude, longitude: longitude))).point
        let north = project(MapFaceAnchor(CLLocationCoordinate2D(latitude: latitude + step, longitude: longitude))).point
        let points = Double(hypot(north.x - here.x, north.y - here.y)) / (abs(step) * .pi / 180)
        return points.isFinite && points > 0 ? .globe(pointsPerRadian: points) : flat
    }
}
