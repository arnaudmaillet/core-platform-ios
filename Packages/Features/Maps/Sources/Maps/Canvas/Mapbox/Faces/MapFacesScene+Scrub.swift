import QuartzCore

// The swipe scrubs the step on the faces (#2931, the MVP).
//
// ⚠️ NOTHING MOVES WHILE THE FINGER AIMS (#2982, the owner 2026-12-16: faces
// moving under the finger made it impossible to chain targets without going
// back to idle). From the swipe's first slide till the finger lifts, no pass
// runs and nothing is pushed (`aimHeld`): only the target grows, in place,
// over its neighbours (`scrubLift`), up to `MapStepScrub.aimGrowthCap` times
// its own size (`MapFacesScrub`), morphing toward its heard shape. The heard
// face keeps its size and its halo, and is never covered: the target grows
// outward from its seat, its edge keeping its crown gap from the heard face
// (`aimNudge`, `aimRoom`). Its own satellites grow only once it is heard. Released short, the target rewinds in
// place: nothing else moved. On commit its springs go on from what it draws
// (`bakeVisual`), and the step pins it (`pinFocus`) — a satellite at its
// true point, not its seat in the crown (#2982): the relens or the pass
// grows it there to its heard size and moves the others round it — the
// previous heard face shrinking back among them.

extension MapFacesScene {
    /// The swipe scrubs toward `target` by `progress`: the target, when it
    /// stands `onScreen`, grows in place over the others. A face that
    /// followed and is no longer aimed at rewinds.
    func setScrub(target: String, onScreen: Bool, progress: Double) {
        guard let heard = haloID ?? topIDs.first, heard != target else { return clearScrub() }
        var finals: [String: Double] = [:]
        if onScreen, let size = aimDiameter(of: target) { finals[target] = size }
        // It morphs toward the shape it stands in once heard: a 4:5 target
        // turns into its rectangle as it grows.
        if onScreen, let shape = shape(of: target, at: .topFirst) { scrubShapes[target] = shape }
        // A text post's words, drawn before its bubble grows (#2952).
        if onScreen { prepareTextTile(target) }
        scrub.follow(
            finals, progress: progress, lifted: onScreen ? target : nil, at: CACurrentMediaTime(), base: baseDiameter
        )
        setNeedsFrame()
    }

    /// Nothing aimed: the face that followed rewinds.
    func clearScrub() {
        guard scrub.isActive else { return }
        scrub.follow([:], progress: 0, lifted: nil, at: CACurrentMediaTime(), base: baseDiameter)
        setNeedsFrame()
    }

    /// The finger lifted: the step goes on from where the target is
    /// (`commits`), or it rewinds in place.
    func endScrub(commits: Bool) {
        guard scrub.isActive else { return }
        guard commits else {
            scrub.release(at: CACurrentMediaTime(), base: baseDiameter)
            return setNeedsFrame()
        }
        // Committed: its springs go on from what it draws — size and shape —
        // to its heard size where it is pinned (`pinFocus`). Nothing jumps.
        stepScrub(at: CACurrentMediaTime())
        for id in scrub.phases.keys { bakeVisual(of: id) }
        scrub = MapFacesScrub()
        scrubShapes = [:]
        scrubbedIDs = []
        setNeedsFrame()
    }

    /// One frame: each scrubbed face's visual scale and shape; the faces let
    /// go are drawn at their own again.
    func stepScrub(at now: CFTimeInterval) {
        guard scrub.isActive || !scrubbedIDs.isEmpty else { return }
        scrub.step(at: now)
        var drawn: Set<String> = []
        for id in scrub.phases.keys {
            guard let base = baseDiameter(id), base > 0.1,
                  let size = scrub.diameter(of: id, base: base, at: now) else { continue }
            setVisualScale(size / base, of: id)
            let weight = scrub.shapeWeight(of: id, at: now) ?? 0
            if let final = scrubShapes[id], let own = ownShape(id) {
                setVisualShape(MapFaceVisualShape.mix(own, final, weight: weight), of: id)
            }
            // Never over the heard face (#2982): a slide away, as it grows
            // or shrinks back.
            model.setVisualOffset(aimNudge(of: id), of: id)
            drawn.insert(id)
        }
        for id in scrubbedIDs.subtracting(drawn) {
            setVisualScale(1, of: id)
            setVisualShape(nil, of: id)
            model.setVisualOffset(.zero, of: id)
            scrubShapes[id] = nil
        }
        scrubbedIDs = drawn
    }

    /// The growing target over every other face, the halo's included.
    func scrubLift(
        _ lift: (belowHalo: [String], aboveHalo: [String])
    ) -> (belowHalo: [String], aboveHalo: [String]) {
        guard let id = scrub.liftedID, !lift.aboveHalo.contains(id) else { return lift }
        return (lift.belowHalo.filter { $0 != id }, lift.aboveHalo + [id])
    }

    // MARK: - The hold and the pin (#2982)

    /// A finger aims, or lifted: while it aims no pass runs and no layout
    /// is drawn (`aimHeld`); once it lifts, a layout that landed meanwhile
    /// is drawn, and the next frame's schedule runs what waited.
    func setAimHold(_ holds: Bool) {
        guard aimHeld != holds else { return }
        aimHeld = holds
        guard !holds else { return }
        if let layout = layoutAfterAim {
            layoutAfterAim = nil
            applyLayout(layout)
        }
        setNeedsFrame()
    }

    /// A step onto `id`, drawn now: it stays where it stands while it is
    /// heard (`PlacementPin`), and the others move round it as it grows.
    /// A satellite moved into the last heard face's crown (#2982, the owner
    /// 2026-12-16; the layout drawn still says so, `crownShifts`: the
    /// satellites are already the new heard face's) stands at its true
    /// point — where the pass laid it, never its seat in the crown, or each
    /// step would drift from the map: it glides there as the camera
    /// follows, its own crown forming round it in the same layout. Any
    /// other face, where it is drawn.
    func pinFocus(_ id: String) {
        guard let frame = lastFrame, !frame.isPerspective, let record = model.records[id],
              record.tier?.isFace == true, !record.isLeaving else {
            focusPin = nil
            return
        }
        let offset: CGVector
        if let layout = lastLayout, layout.crownShifts[id] != nil,
           let entry = layout.entries.first(where: { $0.id == id }) {
            offset = layout.undisplaced[id] ?? entry.offset
        } else {
            let drawn = record.drawn
            offset = CGVector(dx: drawn.dx, dy: drawn.dy)
        }
        focusPin = PlacementPin(id: id, offset: offset, zoom: frame.zoom)
    }

    // MARK: - Sizes and shapes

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

    /// What face `id`'s own springs draw now, as a diameter in points.
    private func baseDiameter(_ id: String) -> Double? {
        model.records[id].map { $0.current.scale * model.largestDiameter }
    }

    /// The size the target `id` grows to while the finger aims (#2982):
    /// `MapStepScrub.aimGrowthCap` times its resting size (r24: discreet,
    /// the aim's cue carries the signal), never past the
    /// size it takes once heard — the first of the three's, for its kind (a
    /// media's a third of the screen wide, #2811; a text post's tile, #2952).
    private func aimDiameter(of id: String) -> Double? {
        guard let record = model.records[id] else { return nil }
        let heard = model.placement.radius(of: .topFirst, shape: record.placementShape) * 2
        let own = model.goal(of: record).scale * model.largestDiameter
        guard own > 0.1 else { return heard }
        // Under Reduce Motion it keeps its size: its cue fades in (r24).
        let cap = model.reduceMotion ? 1 : MapStepScrub.aimGrowthCap
        return max(own, min(heard, own * cap))
    }
}
