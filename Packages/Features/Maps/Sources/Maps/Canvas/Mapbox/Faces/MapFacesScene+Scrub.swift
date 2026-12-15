import QuartzCore

// The swipe scrubs the step on the faces (#2931, the MVP): the
// heard face shrinks toward its rank's size and the target grows toward the
// heard size with the finger (`MapFacesScrub`); each morphs toward its shape
// after the step, and every face the step changes — a neighbour making room,
// a rank's new size, a face it hides — moves toward its place in the layout
// worked out ahead (`placeAhead`), all as visual layers over the faces' own
// springs. The halo stays on the heard face, shrinking with it. On commit
// the springs take over from what each face draws (`bakeVisual`).

/// What a face draws after the step (#2931): its size, shape and place in
/// the layout worked out ahead.
struct MapScrubFinal: Equatable {
    let diameter: Double
    let shape: MapFaceVisualShape
    let offset: CGVector
}

extension MapFacesScene {
    /// The swipe scrubs toward `target` by `progress`: the heard face
    /// shrinks; the target, when it stands `onScreen`, grows over the
    /// others. Every other face that followed rewinds.
    func setScrub(target: String, onScreen: Bool, progress: Double) {
        guard let heard = haloID ?? topIDs.first, heard != target else { return clearScrub() }
        var finals: [String: Double] = [:]
        if let size = rankDiameter(of: heard, after: target) { finals[heard] = size }
        if onScreen, let size = heardDiameter(of: target) { finals[target] = size }
        // Each morphs toward the shape it stands in after the step: a 4:5
        // target turns into its rectangle as it grows, the heard face back.
        if let shape = rankShape(of: heard, after: target) { scrubShapes[heard] = shape }
        if onScreen, let shape = shape(of: target, at: .topFirst) { scrubShapes[target] = shape }
        // A text post's words, drawn before its bubble grows (#2952).
        if onScreen { prepareTextTile(target) }
        // And toward its place: the layout after the step, worked out ahead.
        // Every face it changes follows the slide too — a neighbour making
        // room, a rank's new size, a face the step hides (the owner,
        // 2026-12-14: one motion, in time with the finger).
        if onScreen, let places = scrubPlaces, places.target == target {
            for (id, final) in places.finals where finals[id] == nil {
                finals[id] = final.diameter
                scrubShapes[id] = final.shape
            }
        }
        if onScreen, scrubPlaces?.target != target {
            scrubPlaces = (target, [:])
            placeAhead(focus: target) { [weak self] layout, frame in
                guard let self, scrubPlaces?.target == target else { return }
                scrubPlaces = (target, scrubFinals(after: layout, onto: target, in: frame))
                setNeedsFrame()
            }
        }
        scrub.follow(
            finals, progress: progress, lifted: onScreen ? target : nil, at: CACurrentMediaTime(), base: baseDiameter
        )
        setNeedsFrame()
    }

    /// Nothing aimed: every face that followed rewinds.
    func clearScrub() {
        guard scrub.isActive else { return }
        scrub.follow([:], progress: 0, lifted: nil, at: CACurrentMediaTime(), base: baseDiameter)
        setNeedsFrame()
    }

    /// The finger lifted: the step goes on from where the faces are
    /// (`commits`), or they rewind.
    func endScrub(commits: Bool) {
        guard scrub.isActive else { return }
        guard commits else {
            scrub.release(at: CACurrentMediaTime(), base: baseDiameter)
            return setNeedsFrame()
        }
        // Committed: each face's springs go on from what it draws — size,
        // shape and place — into the layout after the step. Nothing jumps,
        // even where that layout differs from the one worked out ahead.
        stepScrub(at: CACurrentMediaTime())
        for id in scrub.phases.keys { bakeVisual(of: id) }
        scrub = MapFacesScrub()
        scrubShapes = [:]
        scrubGoals = [:]
        scrubPlaces = nil
        scrubbedIDs = []
        setNeedsFrame()
    }

    /// One frame: each scrubbed face's visual scale; the faces let go are
    /// drawn at their own size again.
    func stepScrub(at now: CFTimeInterval) {
        guard scrub.isActive || !scrubbedIDs.isEmpty else { return }
        scrub.step(at: now)
        var drawn: Set<String> = []
        for id in scrub.phases.keys {
            guard let base = baseDiameter(id), base > 0.1,
                  let size = scrub.diameter(of: id, base: base, at: now) else { continue }
            setVisualScale(size / base, of: id)
            let weight = scrub.shapeWeight(of: id, at: now) ?? 0
            // Growing toward the heard look, its author mark fades with the
            // growth (#2952): the pill it will wear names the author.
            model.setMarkShare(size > base ? 1 - weight : 1, of: id)
            if let final = scrubShapes[id], let own = ownShape(id) {
                setVisualShape(MapFaceVisualShape.mix(own, final, weight: weight), of: id)
            }
            if case .following = scrub.phases[id], let goal = scrubPlaces?.finals[id]?.offset { scrubGoals[id] = goal }
            if let goal = scrubGoals[id], let own = model.records[id]?.current {
                let dx = (Double(goal.dx) - own.dx) * weight
                let dy = (Double(goal.dy) - own.dy) * weight
                setVisualOffset(CGVector(dx: CGFloat(dx), dy: CGFloat(dy)), of: id)
            }
            drawn.insert(id)
        }
        for id in scrubbedIDs.subtracting(drawn) {
            setVisualScale(1, of: id)
            setVisualShape(nil, of: id)
            setVisualOffset(.zero, of: id)
            model.setMarkShare(1, of: id)
            scrubShapes[id] = nil
            scrubGoals[id] = nil
        }
        scrubbedIDs = drawn
        if !scrub.isActive { scrubPlaces = nil }
    }

    /// The growing target over every other face, the halo's included.
    func scrubLift(
        _ lift: (belowHalo: [String], aboveHalo: [String])
    ) -> (belowHalo: [String], aboveHalo: [String]) {
        guard let id = scrub.liftedID, !lift.aboveHalo.contains(id) else { return lift }
        return (lift.belowHalo.filter { $0 != id }, lift.aboveHalo + [id])
    }

    /// What each face the step changes draws after it, in `layout`: the
    /// faces drawn now whose size, shape or place differs, and those it
    /// hides (to nothing).
    private func scrubFinals(
        after layout: PlacementLayout, onto target: String, in frame: MapFacesFrame
    ) -> [String: MapScrubFinal] {
        var finals: [String: MapScrubFinal] = [:]
        var placed: Set<String> = []
        for entry in layout.entries {
            placed.insert(entry.id)
            guard var record = model.records[entry.id], record.tier != nil, !record.isLeaving,
                  model.isDrawn(record) else { continue }
            let now = record.current
            record.tier = entry.tier
            record.offset = entry.offset
            record.diameter = entry.diameter
            let goal = model.goal(of: record)
            let offset = entry.id == target
                ? edgeShifted(entry.offset, of: target, in: frame) : CGVector(dx: goal.dx, dy: goal.dy)
            let final = MapScrubFinal(
                diameter: goal.scale * model.largestDiameter,
                shape: MapFaceVisualShape(aspect: goal.aspect, corner: goal.corner), offset: offset
            )
            let moves = abs(Double(offset.dx) - now.dx) >= 0.5 || abs(Double(offset.dy) - now.dy) >= 0.5
            let resizes = abs(goal.scale - now.scale) * model.largestDiameter >= 0.5
            let reshapes = !MapFaceVisualShape(aspect: now.aspect, corner: now.corner).isNear(final.shape)
            if moves || resizes || reshapes { finals[entry.id] = final }
        }
        for (id, record) in model.records
        where record.tier != nil && !record.isLeaving && !placed.contains(id) && model.isDrawn(record) {
            let now = record.current
            finals[id] = MapScrubFinal(
                diameter: 0, shape: MapFaceVisualShape(aspect: now.aspect, corner: now.corner),
                offset: CGVector(dx: now.dx, dy: now.dy)
            )
        }
        return finals
    }

    /// `offset` for `id` as the heard face: pushed in from the screen's edge
    /// as the heard face is (#2811, `heardEdgeShift`).
    private func edgeShifted(_ offset: CGVector, of id: String, in frame: MapFacesFrame) -> CGVector {
        guard let free = freeArea, let record = model.records[id], record.shape == .square || record.tile != nil,
              record.hasPicture, let point = frame.screenPoint(record.anchor) else { return offset }
        // A media's heard size (#2811), a text post's tile (#2952).
        let radius = model.placement.radius(of: .topFirst, shape: record.placementShape)
        let aspect = MapFacesModel.aspect(of: record, tier: .topFirst, showsFace: true)
        let halves = PlacementShape.halves(radius: radius, aspect: aspect)
        let centre = CGPoint(x: point.x + offset.dx, y: point.y + offset.dy)
        guard let shift = MapFacesModel.edgeShift(
            centre: centre, halves: CGSize(width: halves.width, height: halves.height), free: free,
            margin: MapSnappedNavTuning.standard.faceMargin
        ) else { return offset }
        return CGVector(dx: offset.dx + shift.dx, dy: offset.dy + shift.dy)
    }

    /// The shape `id`'s own springs draw now.
    private func ownShape(_ id: String) -> MapFaceVisualShape? {
        model.records[id].map { MapFaceVisualShape(aspect: $0.current.aspect, corner: $0.current.corner) }
    }

    /// The shape `id` stands in at `tier`: its aspect and corner there
    /// (`MapFacesModel.aspect`, `corner`).
    private func shape(of id: String, at tier: PlacementTier) -> MapFaceVisualShape? {
        guard let record = model.records[id] else { return nil }
        let showsFace = tier.isFace && record.hasPicture
        let media = record.shape == .square
        return MapFaceVisualShape(
            aspect: MapFacesModel.aspect(of: record, tier: tier, showsFace: showsFace),
            corner: model.corner(of: record, tier: tier, media: media && showsFace)
        )
    }

    /// The shape the heard face `id` takes once `target` is heard.
    private func rankShape(of id: String, after target: String) -> MapFaceVisualShape? {
        let three = MapSnappedOrder.three(focus: target, ranked: topIDs)
        return shape(of: id, at: three.firstIndex(of: id).map { PlacementTier.tops[$0] } ?? .large)
    }

    /// What face `id`'s own springs draw now, as a diameter in points.
    private func baseDiameter(_ id: String) -> Double? {
        model.records[id].map { $0.current.scale * model.largestDiameter }
    }

    /// The size `id` takes once heard: the first of the three's, for its
    /// kind (a media's a third of the screen wide, #2811; a text post's tile,
    /// #2952).
    private func heardDiameter(of id: String) -> Double? {
        guard let record = model.records[id] else { return nil }
        return model.placement.radius(of: .topFirst, shape: record.placementShape) * 2
    }

    /// The size the heard face `id` takes once `target` is heard: its rank
    /// among the three after the step (`MapSnappedOrder`), else a large
    /// face's.
    private func rankDiameter(of id: String, after target: String) -> Double? {
        guard let record = model.records[id] else { return nil }
        let three = MapSnappedOrder.three(focus: target, ranked: topIDs)
        let tier = three.firstIndex(of: id).map { PlacementTier.tops[$0] } ?? .large
        return model.diameter(of: record, at: tier)
    }
}
