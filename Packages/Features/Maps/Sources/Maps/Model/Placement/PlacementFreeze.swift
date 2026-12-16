import CoreGraphics
import Foundation

/// The faces' layout held while the APP moves the camera (#2863, the owner's
/// device 2026-12-13, the quick fix he approved: stepping through the posts,
/// every step's glide laid the faces again — the top three leaned to the new
/// centre (#2766), the screen's edges moved — so faces came and went and the
/// others shifted at every step).
///
/// From an app's move (a snapped step's glide, a rebound, any camera move at
/// the same zoom, bearing and pitch) until the viewer moves the map
/// themselves, the faces drawn are the ones laid when the hold began:
///
/// - **The same faces, the same spots.** An entry's offset is in screen
///   points from its anchor's projection, and none of these moves changes the
///   scale: each face is drawn where its post is on the map, through the
///   moving camera, and slides with it. A face the camera leaves goes off by
///   the edge; a face the camera brings in is NOT laid (nothing pops in) until
///   the hold lifts.
/// - **The same sizes, never larger.** A face that leaves the three shrinks
///   in place to its resting size (or its new rank's); a face that joins
///   them keeps its size. Nothing grows but the focus.
/// - **The focus**, the first of the three, still grows through the pushing
///   lens (`PlacementLens`): display only, on the held layout, as the pass
///   would draw it (the flowers' rules when they are open, the pass's
///   spacing otherwise) — and its satellites with it (#2982,
///   `PlacementSatellites`).
///
/// **It lifts** (`decide`) when the viewer pans, pinches, turns or zooms the
/// map (the canvas lifts it at the gesture's start), and, only with the
/// camera at rest — never mid-animation — when a held face left the data or
/// changed shape (`isTouched`), or when the held layout no longer covers the
/// view (`covers`: another zoom, the screen out of the laid region, or the
/// centre more than half a screen from where it was laid). A pass then runs
/// once, as the schedule would have run it.
///
/// A full redesign (placement by zoom only, in world space) is tracked apart.
struct PlacementFreeze: Sendable, Equatable {
    /// The layout the pass laid, before the lens: what is held.
    let laid: PlacementLayout
    /// The same pass's resting layout: each face's size outside the three.
    let resting: PlacementLayout
    /// The camera the pass ran at.
    let camera: PlacementCamera
    /// The region the pass laid out.
    let region: MapRect
    /// The three the layout drawn now was made for.
    var shownFor: [String]
    /// A held face left the data or changed shape: laid again at the next
    /// rest.
    var isTouched = false
    /// The schedule asked for a pass while the layout was held: one runs
    /// once the hold lifts.
    var missed = false

    /// The zoom the held layout keeps: past it, its screen offsets no longer
    /// match the map (a face's size is in points, not map units).
    static let zoomTolerance = 0.01

    /// What the faces do with the camera as it is now.
    enum Decision: Sendable, Equatable {
        /// The held layout as drawn.
        case hold
        /// The held layout through the lens for the new three's focus.
        case relens
        /// A pass, once: the hold is over.
        case lift
    }

    /// The hold's decision for `now` with the three `topIDs`: it lifts only
    /// with the camera at rest; mid-animation the layout is never laid again.
    func decide(camera now: PlacementCamera, topIDs: [String]) -> Decision {
        if !now.isMoving, isTouched || !covers(now) { return .lift }
        return topIDs == shownFor ? .hold : .relens
    }

    /// Whether the held layout still covers `now`: the same zoom and
    /// projection, the screen inside the laid region, the centre within half
    /// a screen of where it was laid.
    func covers(_ now: PlacementCamera) -> Bool {
        guard now.isGlobe == camera.isGlobe, now.isTilted == camera.isTilted,
              abs(now.zoom - camera.zoom) <= Self.zoomTolerance else { return false }
        let visible = now.visible
        guard visible.minX >= region.minX, visible.maxX <= region.maxX,
              visible.minY >= region.minY, visible.maxY <= region.maxY else { return false }
        let laid = camera.visible
        return abs(visible.midX - laid.midX) <= laid.width / 2 && abs(visible.midY - laid.midY) <= laid.height / 2
    }

    /// The held layout drawn for `snapshot`'s three, through its projection:
    /// the held faces only, each at its held spot; a top face that left the
    /// three, or went down a rank, shrinks in place; the focus grows through
    /// the lens, the faces in its way pushed aside. `freeArea`: the free map,
    /// for the lens (the spread's when nil).
    func layout(_ snapshot: PlacementSnapshot, freeArea: CGRect?) -> PlacementLayout {
        let config = snapshot.config
        var ranks: [String: Int] = [:]
        for (rank, id) in snapshot.topIDs.prefix(PlacementTier.tops.count).enumerated() where ranks[id] == nil {
            ranks[id] = rank
        }
        var restingTiers: [String: PlacementTier] = [:]
        for entry in resting.entries where restingTiers[entry.id] == nil { restingTiers[entry.id] = entry.tier }
        let entries: [PlacementEntry] = laid.entries.compactMap { entry in
            // A face the data no longer holds is drawn by no one.
            guard let slot = snapshot.index.slot(of: entry.id) else { return nil }
            guard entry.tier.isTop else { return entry }
            let wanted = ranks[entry.id].flatMap { PlacementTopThree.tier(rank: $0) }
                ?? restingTiers[entry.id] ?? .large
            // Never larger: the tiers' raw values grow as they shrink.
            guard wanted.rawValue > entry.tier.rawValue else { return entry }
            let shape = snapshot.index.candidates[slot].shape
            let held = entry.diameter ?? 2 * config.radius(of: entry.tier, shape: shape)
            let diameter = held < 2 * config.radius(of: wanted, shape: shape) ? held : nil
            return PlacementEntry(id: entry.id, tier: wanted, offset: entry.offset, diameter: diameter)
        }
        var layout = PlacementLayout(
            entries: entries, region: laid.region, considered: laid.considered, groups: laid.groups
        )
        layout.spreadMemory = laid.spreadMemory
        layout.flowers = laid.flowers
        guard let focus = snapshot.topIDs.first else { return layout }
        let margin = Double(MapSnappedNavTuning.standard.faceMargin)
        // The flowers' rules while they are open, as the pass's lens; the
        // pass's own spacing otherwise, so a focus it laid at its top size
        // pushes nothing.
        let open = snapshot.spread.flatMap { $0.isOpen ? $0 : nil }
        let rules = open.map {
            PlacementLens.Rules(
                gap: $0.petalGap, spacing: config.spacing, dotClearance: $0.dotClearance, edgeMargin: margin
            )
        } ?? PlacementLens.Rules(gap: config.spacing, spacing: config.spacing, edgeMargin: margin)
        // A focus pinned where it stood stays there (#2982, `PlacementPin`).
        return PlacementLens.apply(
            layout, focus: focus, places: Self.places(of: layout, snapshot), config: config,
            freeArea: freeArea ?? snapshot.spread?.freeArea, disc: snapshot.projection.disc,
            pinned: snapshot.pinnedFocus, satellites: snapshot.satelliteIDs, axes: snapshot.satelliteAxes,
            keepsOut: snapshot.satellitesKeepOut, rules: rules
        )
    }

    /// Where `layout`'s faces and its flowers' dots land through
    /// `snapshot`'s projection, as the pass reads them: a tilted camera's
    /// scale kept between 0.05 and 1 (#2668).
    static func places(of layout: PlacementLayout, _ snapshot: PlacementSnapshot) -> [String: PlacementLens.Place] {
        var places: [String: PlacementLens.Place] = [:]
        for id in layout.entries.map(\.id) + layout.flowers.keys.sorted() where places[id] == nil {
            guard let slot = snapshot.index.slot(of: id) else { continue }
            let candidate = snapshot.index.candidates[slot]
            guard let placed = snapshot.projection.placed(candidate.anchor),
                  placed.point.x.isFinite, placed.point.y.isFinite else { continue }
            let scale = placed.scale.isFinite ? min(max(placed.scale, 0.05), 1) : 1
            places[id] = PlacementLens.Place(point: placed.point, scale: scale, shape: candidate.shape)
        }
        return places
    }
}

/// The hold from frame to frame (#2863): what the faces' scene keeps — the
/// held layout, a hold asked for while a pass ran, a pass owed once it lifts
/// — and what each frame does with it. Pure: the canvas says when the app
/// moves the camera (`hold`) and when the viewer does (`release`).
struct PlacementHold: Sendable, Equatable {
    private(set) var freeze: PlacementFreeze?
    /// A hold asked for while a pass ran: that pass's layout is held once it
    /// lands.
    private(set) var waitsForPass = false
    /// The hold lifted with a pass owed: one runs at the next frame.
    private(set) var owesPass = false

    var isHeld: Bool { freeze != nil }

    /// What a frame does.
    enum Step: Sendable, Equatable {
        /// No hold: the schedule decides (`PlacementSchedule`).
        case schedule
        /// A pass, now: the hold lifted at rest, or a pass it owed.
        case pass
        /// The held layout as drawn.
        case hold
        /// The held layout through the lens for the new focus.
        case relens
    }

    /// The app moves the camera: `held()` is held — or, with a pass under
    /// way (`placing`), the layout it lands. Kept if already held.
    mutating func hold(placing: Bool, _ held: () -> PlacementFreeze?) {
        guard freeze == nil else { return }
        guard !placing else {
            waitsForPass = true
            return
        }
        freeze = held()
    }

    /// A pass landed: held, if a hold waited for it.
    mutating func passLanded(_ held: () -> PlacementFreeze?) {
        guard waitsForPass else { return }
        waitsForPass = false
        freeze = held()
    }

    /// The viewer moves the map — a pan, a pinch, a turn, a zoom begins — or
    /// changes what it shows: the hold lifts, owing the pass it held back.
    /// `lastTopIDs`: the three the last pass boosted.
    mutating func release(lastTopIDs: [String]?) {
        waitsForPass = false
        guard let freeze else { return }
        self.freeze = nil
        if freeze.missed || freeze.isTouched || freeze.shownFor != lastTopIDs { owesPass = true }
    }

    /// `ids` left the data or changed shape: a hold that draws one is laid
    /// again at the next rest.
    mutating func touch(_ ids: [String]) {
        guard let freeze else { return }
        let held = Set(freeze.laid.entries.map(\.id))
        if ids.contains(where: held.contains) { self.freeze?.isTouched = true }
    }

    /// This frame's step for `camera` and the three `topIDs`; `wantsPass`,
    /// whether the schedule asks for a pass (noted while held).
    mutating func step(camera: PlacementCamera, topIDs: [String], wantsPass: Bool) -> Step {
        guard let freeze else {
            guard owesPass else { return .schedule }
            owesPass = false
            return .pass
        }
        switch freeze.decide(camera: camera, topIDs: topIDs) {
        case .lift:
            self.freeze = nil
            owesPass = false
            return .pass
        case .relens:
            self.freeze?.shownFor = topIDs
            return .relens
        case .hold:
            if wantsPass { self.freeze?.missed = true }
            return .hold
        }
    }
}
