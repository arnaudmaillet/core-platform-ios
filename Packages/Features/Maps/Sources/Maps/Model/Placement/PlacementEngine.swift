import CoreGraphics
import Foundation

/// One placed marker: who, at what size, and how far from its anchor's
/// projection. The offset is in screen points and relative to the anchor,
/// so it survives a pan (the anchor moves, the offset does not) and a spring
/// can carry it (step 9).
struct PlacementEntry: Sendable, Equatable {
    let id: String
    let tier: PlacementTier
    let offset: CGVector
    /// Its diameter at scale 1, in points, when it is not its tier's: a
    /// flower's petal, at a face's default size (#2822, #2863). Nil: its
    /// tier's.
    var diameter: Double?
}

/// A pass's answer: the placed markers in placement order (highest priority
/// first; a hidden marker is absent), and the region it laid out.
struct PlacementLayout: Sendable, Equatable {
    let entries: [PlacementEntry]
    /// The Web Mercator region the pass considered (the screen and its
    /// overscan, `PlacementRegion`). A pan that keeps the screen inside it
    /// reuses this layout (`PlacementSchedule`).
    let region: MapRect
    /// How many candidates stood in the region and were visible: placed or
    /// hidden.
    let considered: Int
    /// What each placed FACE stands for (#2794): the markers the pass hid,
    /// each given to the nearest face on screen, in the pass's priority
    /// order — the order they come back in as the map zooms in. A face that
    /// hides nothing is absent. A tap opens the face's post, then these.
    let groups: [String: [String]]
    /// What the spread laid out (#2822): the next pass keeps it.
    var spreadMemory = PlacementSpread.Memory.empty
    /// The flowers it shows (#2863): each anchor's petals, the anchor first,
    /// then the others by priority. The faces' layer draws their dots and
    /// shadows.
    var flowers: [String: [String]] = [:]
    /// Where each marker the lens moved was laid (#2863, `PlacementLens`):
    /// its offset before the focus pushed it, or before the focus itself
    /// stepped off its dot. The snapped steps read these, so a push never
    /// changes their order. Empty: nothing moved.
    var undisplaced: [String: CGVector] = [:]
    /// How far the lens moved each satellite into its crown round the
    /// heard face (#2982, `PlacementSatellites.seat`): from where it was
    /// laid, its true point, to where it is drawn. Absent: it stands there.
    var crownShifts: [String: CGVector] = [:]
    /// The satellites drawn farther than
    /// `PlacementConfig.satelliteTetherShift` from their true point (#2982):
    /// it shows, a dot and a faint tether to the face — the flowers'
    /// (`MapFlowerShadows`). A flower's petal keeps its flower's own.
    var tethers: Set<String> = []

    init(entries: [PlacementEntry], region: MapRect, considered: Int, groups: [String: [String]] = [:]) {
        self.entries = entries
        self.region = region
        self.considered = considered
        self.groups = groups
    }

    static let empty = PlacementLayout(
        entries: [], region: MapRect(x: 0, y: 0, width: 0, height: 0), considered: 0
    )
}

/// Everything one pass reads, frozen: the index, the region, the camera's
/// projection, the top three and the last layout. A value, so it crosses to
/// a background task (`PlacementOffMain`).
struct PlacementSnapshot: Sendable {
    let index: PlacementIndex
    let region: MapRect
    let projection: PlacementProjection
    /// The top three by rank (#2637, `PlacementTopThree`): placed first, each
    /// at its rank's top tier. Empty: none.
    let topIDs: [String]
    /// The last layout, for the hysteresis. Nil places from scratch.
    let previous: PlacementLayout?
    let config: PlacementConfig
    /// The hidden posts spread around their faces (#2822): the map's always
    /// (`MapFacesScene`). Nil: none, for the engine's own tests.
    let spread: PlacementSpread?
    /// The heard face that stays where it stood (#2982): the lens grows the
    /// focus there and moves the others. Nil: none, or not the focus.
    var pin: PlacementPin?
    /// The heard face's satellites (#2982): grown round it by the lens.
    var satellites: PlacementSatellites?

    init(
        index: PlacementIndex, region: MapRect, projection: PlacementProjection, topIDs: [String] = [],
        previous: PlacementLayout? = nil, config: PlacementConfig = .default, spread: PlacementSpread? = nil
    ) {
        self.index = index
        self.region = region
        self.projection = projection
        self.topIDs = topIDs
        self.previous = previous
        self.config = config
        self.spread = spread
    }

    /// The same pass with another top three and last layout.
    func with(topIDs: [String], previous: PlacementLayout?) -> PlacementSnapshot {
        var snapshot = PlacementSnapshot(
            index: index, region: region, projection: projection, topIDs: topIDs, previous: previous, config: config,
            spread: spread
        )
        snapshot.pin = pin
        snapshot.satellites = satellites
        return snapshot
    }

    /// Where the focus stays (#2982, `PlacementPin`): its offset when the
    /// pin is the focus's.
    var pinnedFocus: CGVector? {
        guard let pin, pin.id == topIDs.first else { return nil }
        return pin.offset
    }

    /// The satellites the lens grows (#2982): the focus's, none otherwise.
    var satelliteIDs: Set<String> {
        guard let satellites, satellites.heard == topIDs.first else { return [] }
        return satellites.ids
    }

    /// Whether the other faces keep out of the focus's satellites' crown
    /// (#2982, `PlacementSatellites.keepsOut`); never without satellites.
    var satellitesKeepOut: Bool {
        guard let satellites, satellites.heard == topIDs.first else { return false }
        return satellites.keepsOut
    }

    /// The axes the focus's satellites sit on (#2982,
    /// `PlacementSatellites.seat`); none otherwise.
    var satelliteAxes: [String: CGVector] {
        guard let satellites, satellites.heard == topIDs.first else { return [:] }
        return satellites.axes
    }

    /// The same pass without the spread: what the neighbours rest on.
    var withoutSpread: PlacementSnapshot {
        PlacementSnapshot(
            index: index, region: region, projection: projection, topIDs: topIDs, previous: previous, config: config
        )
    }
}

/// A pass made with the top three's discs, and the same pass without them
/// (#2637): what is drawn, and what the neighbours come back to.
struct PlacementRoomLayouts: Sendable, Equatable {
    /// The layout drawn: the neighbours clear of the top three's discs.
    let shown: PlacementLayout
    /// The layout without the discs: the next pass's hysteresis, so a
    /// neighbour that made room goes back to its slot once a face leaves the
    /// three, and a zoom chains from where the markers rest. What the top
    /// three's pick reads.
    let resting: PlacementLayout
    /// The shown layout before the lens (#2863, `PlacementLens`): what the
    /// faces hold while the app moves the camera (`PlacementFreeze`). The
    /// shown one when nothing is focused or the flowers are shut.
    let laid: PlacementLayout
    /// What the top three's pick reads: the faces laid with no three, their
    /// flowers open (#2822) — the same pass whatever the three are. Nil when
    /// the pass was not asked for it (the camera moving: the pick runs at
    /// rest only).
    ///
    /// ⚠️ NEVER A LAYOUT THE THREE CHANGE (the owner's device 2026-12-15, at
    /// launch over northern France): the pick read `resting`, the pass's
    /// flowers with no three but the bare pass without them once three were
    /// picked. Zoomed out, every face stands in a flower: with no three the
    /// pick found the petals and took three; with three it found no face and
    /// took none; and again, the heard face shrinking and growing back every
    /// half second, untouched.
    var pickable: PlacementLayout?
}

/// The placement pass: greedy, in priority order, in screen space.
///
/// Each candidate tries, in order: its true point, then the displaced slots
/// of a short spiral (at most `maxDisplacement` radii away), then a tier
/// down and the same tries, down to the dot; then it hides. A marker the
/// last pass placed keeps its slot while it can (`PlacementPass`), so a pack
/// at its limit does not shimmer from step to step.
///
/// Pure and deterministic: no randomness, no dictionary order, no
/// transcendental function (`PlacementSpiral`), ties broken on identity
/// (`PlacementIndex`). The same snapshot gives the same layout on every run
/// and every device.
enum PlacementEngine {
    static func layout(_ snapshot: PlacementSnapshot) -> PlacementLayout {
        measured(snapshot).layout
    }

    /// The resting layout from `snapshot`'s last one, without the top three;
    /// then, when three faces are boosted, the shown layout from the resting
    /// one: each neighbour keeps its resting slot unless a disc covers it,
    /// nudged out on its springs, else smaller, else hidden.
    ///
    /// The spread (#2822) is the shown layout's only: the neighbours rest
    /// where the pass alone puts them, so a spread face goes back to its
    /// true point once the zoom leaves no room.
    ///
    /// `picks`: the pick's layout (`PlacementRoomLayouts.pickable`) is laid
    /// too — the pass with no three, whatever `snapshot`'s three are.
    static func layouts(_ snapshot: PlacementSnapshot, picks: Bool = true) -> PlacementRoomLayouts {
        let free = snapshot.with(topIDs: [], previous: snapshot.previous)
        guard !snapshot.topIDs.isEmpty else {
            let pass = run(free)
            var layouts = PlacementRoomLayouts(shown: pass.spread, resting: pass.base, laid: pass.laid)
            if picks { layouts.pickable = pass.laid }
            return layouts
        }
        let resting = layout(free.withoutSpread)
        let shown = run(snapshot.with(topIDs: snapshot.topIDs, previous: resting))
        var layouts = PlacementRoomLayouts(shown: shown.spread, resting: resting, laid: shown.laid)
        if picks { layouts.pickable = run(free).laid }
        return layouts
    }

    /// The layout, and the exact circle tests the pass made to reach it: the
    /// work the cost tests bound, deterministic where a wall clock is not.
    static func measured(_ snapshot: PlacementSnapshot) -> (layout: PlacementLayout, circleTests: Int) {
        let pass = run(snapshot)
        return (pass.spread, pass.circleTests)
    }

    /// The pass, before the spread (`base`) and after it (`spread`, the same
    /// layout when there is none); `laid`, after it but before the lens.
    private static func run(_ snapshot: PlacementSnapshot)
        -> (base: PlacementLayout, laid: PlacementLayout, spread: PlacementLayout, circleTests: Int) {
        let order = placementOrder(snapshot)
        var slots: [Int] = []
        var points: [CGPoint] = []
        var scales: [Double] = []
        slots.reserveCapacity(order.count)
        points.reserveCapacity(order.count)
        scales.reserveCapacity(order.count)
        for slot in order {
            guard let placed = snapshot.projection.placed(snapshot.index.candidates[slot].anchor),
                  placed.point.x.isFinite, placed.point.y.isFinite
            else { continue }
            slots.append(slot)
            points.append(placed.point)
            // A tilted camera's markers are smaller in the distance (#2668):
            // never bigger than flat, never vanishing.
            scales.append(placed.scale.isFinite ? min(max(placed.scale, 0.05), 1) : 1)
        }
        var pass = PlacementPass(snapshot: snapshot, points: points)
        // The flowers as they were laid take their room first (#2829,
        // #2863), and settle once every other marker stands: no face ever
        // overlaps another (the owner's device 2026-12-13).
        let reserved = reservedFlowers(snapshot, pass: &pass, slots: slots, points: points, scales: scales)
        // A top that stood as a satellite stays where it stood: the spread
        // places it, not its true point (#2822).
        let held = Set((snapshot.spread?.held(topIDs: snapshot.topIDs) ?? []).compactMap(snapshot.index.slot(of:)))
        let skipped = held.union(reserved?.slots ?? [])
        for index in slots.indices where !skipped.contains(slots[index]) {
            pass.place(slot: slots[index], at: points[index], scale: scales[index])
        }
        let frozen = reserved.map { pass.settleHeld($0) }
        // A frozen satellite owns no group: what is hidden goes to the faces.
        let members = frozen?.members ?? []
        let grouped = slots.indices.filter { !members.contains(snapshot.index.candidates[slots[$0]].id) }
        let groups = hiddenGroups(
            entries: pass.entries.filter { !members.contains($0.id) },
            ids: grouped.map { snapshot.index.candidates[slots[$0]].id }, points: grouped.map { points[$0] }
        )
        let base = PlacementLayout(
            entries: pass.entries, region: snapshot.region, considered: slots.count, groups: groups
        )
        guard let spread = snapshot.spread else { return (base, base, base, pass.circleTests) }
        var spreading = groups
        for face in frozen?.faces ?? [] { spreading[face] = nil }
        var spreadOf = pass.spread(
            spread, groups: spreading, slots: slots, points: points, scales: scales, projection: snapshot.projection,
            held: held
        )
        spreadOf.merge(frozen?.spreadOf ?? [:]) { own, _ in own }
        // A held top the spread could not keep, or a focus no held flower
        // had room for, goes to its true point, as any top would.
        let placed = Set(pass.entries.map(\.id))
        for index in slots.indices where skipped.contains(slots[index])
            && !placed.contains(snapshot.index.candidates[slots[index]].id) {
            pass.place(slot: slots[index], at: points[index], scale: scales[index])
        }
        guard !spreadOf.isEmpty || !held.isEmpty || frozen != nil else {
            let drawn = lensed(base, snapshot, slots: slots, points: points, scales: scales)
            return (base, base, drawn, pass.circleTests)
        }
        var layout = PlacementLayout(
            entries: pass.entries, region: snapshot.region, considered: slots.count,
            groups: spreadGroups(groups, spreadOf: spreadOf)
        )
        layout.spreadMemory = pass.spreadMemory
        layout.flowers = pass.laidFlowers
        return (base, layout, lensed(layout, snapshot, slots: slots, points: points, scales: scales), pass.circleTests)
    }

    /// The layout drawn through the lens (#2863, `PlacementLens`, the
    /// owner's device 2026-12-13): the focus — the first of the three — at
    /// its full size, the markers round it pushed aside while it is focused.
    /// A post-pass: the pass, its memory and the resting layout never see
    /// it. As is when the flowers are shut or nothing is focused — unless
    /// the focus is pinned where it stood (#2982): it stays, the others move
    /// — or has satellites (#2982): they grow round it.
    private static func lensed(
        _ layout: PlacementLayout, _ snapshot: PlacementSnapshot, slots: [Int], points: [CGPoint], scales: [Double]
    ) -> PlacementLayout {
        let pinned = snapshot.pinnedFocus
        let satellites = snapshot.satelliteIDs
        guard let spread = snapshot.spread, spread.isOpen || pinned != nil || !satellites.isEmpty,
              let focus = snapshot.topIDs.first else { return layout }
        var places: [String: PlacementLens.Place] = [:]
        for index in slots.indices {
            let candidate = snapshot.index.candidates[slots[index]]
            places[candidate.id] = PlacementLens.Place(
                point: points[index], scale: scales[index], shape: candidate.shape
            )
        }
        let margin = Double(MapSnappedNavTuning.standard.faceMargin)
        let spacing = snapshot.config.spacing
        // The flowers shut, the pass's own spacing, as the held layout's.
        let rules = spread.isOpen
            ? PlacementLens.Rules(
                gap: spread.petalGap, spacing: spacing, dotClearance: spread.dotClearance, edgeMargin: margin
            ) : PlacementLens.Rules(gap: spacing, spacing: spacing, edgeMargin: margin)
        return PlacementLens.apply(
            layout, focus: focus, places: places, config: snapshot.config, freeArea: spread.freeArea,
            disc: snapshot.projection.disc, pinned: pinned, satellites: satellites, axes: snapshot.satelliteAxes,
            keepsOut: snapshot.satellitesKeepOut,
            rules: rules
        )
    }

    /// The flowers as they were laid (`PlacementPass.holding`), in their
    /// anchors' priority order — not the placement's, which the selection
    /// reorders (the top three first) — their room taken before every
    /// marker in none (`reserve`); they settle once the others stand
    /// (`settleHeld`). Whoever is selected, the same flowers hold with the
    /// same petals on the same spots (the owner 2026-12-12, #2829: a change
    /// of selection moves no face but the selected one and the petals it
    /// pushes, and drops none). A focused post of a held flower's place that
    /// is none of its petals joins it while focused (`host`); the flower is
    /// not laid again. Nil: none holds.
    private static func reservedFlowers(
        _ snapshot: PlacementSnapshot, pass: inout PlacementPass, slots: [Int], points: [CGPoint], scales: [Double]
    ) -> PlacementPass.Reserved? {
        guard let spread = snapshot.spread, !spread.memory.flowers.isEmpty else { return nil }
        var placedAt: [String: PlacementPass.SpreadPlace] = [:]
        for index in slots.indices {
            placedAt[snapshot.index.candidates[slots[index]].id] = (slots[index], points[index], scales[index])
        }
        let anchors = slots.sorted().map { snapshot.index.candidates[$0].id }
            .filter { spread.memory.flowers[$0] != nil }
        let held = pass.holding(spread, anchors: anchors, placedAt: placedAt, projection: snapshot.projection)
        guard !held.flowers.isEmpty else { return nil }
        let focus = snapshot.topIDs.first
        let host = focus.flatMap { pass.host(of: $0, in: held, placedAt: placedAt) }
        return pass.reserve(spread, held, focus: focus, host: host, placedAt: placedAt)
    }

    /// The groups once posts have spread (#2822): a face's group stays
    /// whole, and a spread face's tap opens its post, then its face and the
    /// rest of that face's group.
    static func spreadGroups(_ groups: [String: [String]], spreadOf: [String: String]) -> [String: [String]] {
        var result = groups
        for (member, face) in spreadOf {
            result[member] = [face] + (groups[face] ?? []).filter { $0 != member }
        }
        return result
    }

    /// Each hidden marker given to the placed face nearest it on screen
    /// (#2794): since the clusters went (#2675, #2676), a marker the pass
    /// hides is on no face and in no feed — unreachable at that zoom. The
    /// placed faces' centres are their anchors plus their offsets; a tie
    /// goes to the face placed first (the higher priority). `ids` and
    /// `points` are the considered candidates in placement order. Pure.
    static func hiddenGroups(
        entries: [PlacementEntry], ids: [String], points: [CGPoint]
    ) -> [String: [String]] {
        let pointByID = Dictionary(zip(ids, points), uniquingKeysWith: { first, _ in first })
        let faces: [(id: String, centre: CGPoint)] = entries.compactMap { entry in
            guard entry.tier.isFace, let anchor = pointByID[entry.id] else { return nil }
            return (entry.id, CGPoint(x: anchor.x + entry.offset.dx, y: anchor.y + entry.offset.dy))
        }
        guard !faces.isEmpty else { return [:] }
        let placed = Set(entries.map(\.id))
        var groups: [String: [String]] = [:]
        for (id, point) in zip(ids, points) where !placed.contains(id) {
            var best = faces[0]
            var bestDistance = Double.infinity
            for face in faces {
                let dx = face.centre.x - point.x, dy = face.centre.y - point.y
                let distance = dx * dx + dy * dy
                if distance < bestDistance {
                    best = face
                    bestDistance = distance
                }
            }
            groups[best.id, default: []].append(id)
        }
        return groups
    }

    /// The candidates standing in the region: the top three by rank, then
    /// the rest by priority. A top face outside the region is not placed.
    /// The focus the lens grows (#2863) keeps its place in the priority, so
    /// the pass lays the same with it as without.
    private static func placementOrder(_ snapshot: PlacementSnapshot) -> [Int] {
        var order = snapshot.index.slots(in: snapshot.region)
        var first: [Int] = []
        let lensed = snapshot.spread?.isOpen == true ? snapshot.topIDs.first : nil
        for id in snapshot.topIDs.prefix(PlacementTier.tops.count) where id != lensed {
            guard let slot = snapshot.index.slot(of: id), !first.contains(slot),
                  let position = order.firstIndex(of: slot) else { continue }
            order.remove(at: position)
            first.append(slot)
        }
        return first + order
    }
}

/// The pass and the index build, run off the main thread on a snapshot.
enum PlacementOffMain {
    /// The index over `candidates`, built on a background task.
    static func index(_ candidates: [PlacementCandidate]) async -> PlacementIndex {
        await Task.detached(priority: .userInitiated) { PlacementIndex(candidates) }.value
    }

    /// `snapshot`'s layout, computed on a background task.
    static func layout(_ snapshot: PlacementSnapshot) async -> PlacementLayout {
        await Task.detached(priority: .userInitiated) { PlacementEngine.layout(snapshot) }.value
    }

    /// `snapshot`'s shown and resting layouts (`PlacementEngine.layouts`).
    static func layouts(_ snapshot: PlacementSnapshot, picks: Bool = true) async -> PlacementRoomLayouts {
        await Task.detached(priority: .userInitiated) { PlacementEngine.layouts(snapshot, picks: picks) }.value
    }

    /// The held layout drawn for `snapshot`'s three (`PlacementFreeze.layout`).
    static func held(_ freeze: PlacementFreeze, _ snapshot: PlacementSnapshot, freeArea: CGRect?) async
        -> PlacementLayout {
        await Task.detached(priority: .userInitiated) { freeze.layout(snapshot, freeArea: freeArea) }.value
    }
}
