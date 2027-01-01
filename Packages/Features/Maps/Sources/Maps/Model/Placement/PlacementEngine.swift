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
    /// What each city or country shows (#3161): the next pass keeps it.
    var ringMemory = PlacementRings.Memory.empty
    /// The rings it shows (#2863, #3161): each one's faces, the best first,
    /// by the post whose anchor its dot stands on. The faces' layer draws
    /// their dots and branches.
    var flowers: [String: [String]] = [:]
    /// The places reduced to a small dot (#3161), by the post drawn as it.
    var placeDots: [String: PlacementPlaceDot] = [:]
    /// Where each marker the lens moved was laid (#2863, `PlacementLens`):
    /// its offset before the focus pushed it, or before the focus itself
    /// stepped off its dot. The pick of the post nearest the focus spot
    /// reads these, so a push never changes it. Empty: nothing moved.
    var undisplaced: [String: CGVector] = [:]
    /// The heard face drawn farther than `PlacementConfig.tetherShift` from
    /// its true point (#2996, `PlacementHeardDrift`): it shows, a dot and a
    /// faint tether to the face — the flowers' (`MapFlowerShadows`). A
    /// ring's face keeps its ring's own.
    var tethers: Set<String> = []

    init(entries: [PlacementEntry], region: MapRect, considered: Int, groups: [String: [String]] = [:]) {
        self.entries = entries
        self.region = region
        self.considered = considered
        self.groups = groups
    }

    /// The same layout with other entries.
    func drawing(_ entries: [PlacementEntry]) -> PlacementLayout {
        var layout = PlacementLayout(entries: entries, region: region, considered: considered, groups: groups)
        layout.ringMemory = ringMemory
        layout.flowers = flowers
        layout.placeDots = placeDots
        return layout
    }

    /// The same layout once some anchors moved on the screen (#3161), by
    /// `moved`: each marker stays where it was. `without`: the ones whose
    /// move is not known, left out.
    func shifted(_ moved: [String: CGVector], without gone: Set<String>) -> PlacementLayout {
        func back(_ offset: CGVector, _ id: String) -> CGVector {
            guard let by = moved[id] else { return offset }
            return CGVector(dx: offset.dx - by.dx, dy: offset.dy - by.dy)
        }
        var layout = drawing(entries.filter { !gone.contains($0.id) }.map { entry in
            PlacementEntry(id: entry.id, tier: entry.tier, offset: back(entry.offset, entry.id), diameter: entry.diameter)
        })
        for (id, offset) in undisplaced { layout.undisplaced[id] = back(offset, id) }
        layout.tethers = tethers
        return layout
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
    /// The post a glide chose (#3213): placed before its neighbours, at its
    /// plain size, whatever their scores become. Nil: none.
    let keptID: String?
    /// The last layout, for the hysteresis. Nil places from scratch.
    let previous: PlacementLayout?
    let config: PlacementConfig
    /// The places the posts are grouped by (#3161). Nil: a street view,
    /// every post on its own point.
    let rings: PlacementRings?
    /// The free map, off the bars, the row and the sheets: where the heard
    /// face grows (`PlacementLens`). Nil: anywhere.
    let freeArea: CGRect?
    /// The heard face under a finger (#3249): it grows over its neighbours,
    /// where it was laid, and none of them moves (`PlacementEngine.floating`).
    var floats = false

    init(
        index: PlacementIndex, region: MapRect, projection: PlacementProjection, topIDs: [String] = [],
        previous: PlacementLayout? = nil, config: PlacementConfig = .default, rings: PlacementRings? = nil,
        freeArea: CGRect? = nil, keptID: String? = nil
    ) {
        self.index = index
        self.region = region
        self.projection = projection
        self.topIDs = topIDs
        self.keptID = keptID
        self.previous = previous
        self.config = config
        self.rings = rings
        self.freeArea = freeArea
    }

    /// The same pass with another top three and last layout; `kept`: a post
    /// placed before its neighbours, whatever a glide chose.
    func with(topIDs: [String], previous: PlacementLayout?, kept: String? = nil) -> PlacementSnapshot {
        PlacementSnapshot(
            index: index, region: region, projection: projection, topIDs: topIDs, previous: previous, config: config,
            rings: rings, freeArea: freeArea, keptID: kept ?? keptID
        )
    }

    /// The lens's numbers here (`PlacementLens`): the rings' while the posts
    /// are grouped, the pass's own spacing in a street view.
    var lensRules: PlacementLens.Rules {
        let margin = Double(MapFocusTuning.standard.faceMargin)
        guard rings != nil else {
            return PlacementLens.Rules(gap: config.spacing, spacing: config.spacing, edgeMargin: margin)
        }
        return PlacementLens.Rules(
            gap: PlacementFlower.petalGap, spacing: config.spacing, dotClearance: PlacementFlower.dotClearance,
            edgeMargin: margin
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
    /// faces hold while the app moves the camera (`PlacementFreeze`).
    let laid: PlacementLayout
    /// What the top three's pick reads: the faces laid with no three — the
    /// same pass whatever the three are. Nil when the pass was not asked for
    /// it (the camera moving: the pick runs at rest only).
    ///
    /// ⚠️ NEVER A LAYOUT THE THREE CHANGE (the owner's device 2026-12-15, at
    /// launch over northern France): a pick that read a layout the three had
    /// a part in took three, then none, and again: the heard face shrank and
    /// grew back every half second, untouched.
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
    /// `picks`: the pick's layout (`PlacementRoomLayouts.pickable`) is
    /// handed too — the pass with no three, whatever `snapshot`'s three are.
    static func layouts(_ snapshot: PlacementSnapshot, picks: Bool = true) -> PlacementRoomLayouts {
        let resting = run(snapshot.with(topIDs: [], previous: snapshot.previous)).laid
        guard !snapshot.topIDs.isEmpty else {
            return PlacementRoomLayouts(shown: resting, resting: resting, laid: resting, pickable: picks ? resting : nil)
        }
        if snapshot.floats {
            return PlacementRoomLayouts(
                shown: floating(over: resting, snapshot), resting: resting, laid: resting, pickable: picks ? resting : nil
            )
        }
        let shown = run(snapshot.with(topIDs: snapshot.topIDs, previous: resting))
        return PlacementRoomLayouts(
            shown: shown.shown, resting: resting, laid: shown.laid, pickable: picks ? resting : nil
        )
    }

    /// The heard face at its full size over `resting`, where it was laid, its
    /// neighbours where they rest (#3249): under a finger nothing makes room.
    /// One the resting layout hides — drawn thanks to its size till the finger
    /// landed — is laid before the others, at its plain size.
    private static func floating(over resting: PlacementLayout, _ snapshot: PlacementSnapshot) -> PlacementLayout {
        guard let focus = snapshot.topIDs.first else { return resting }
        func grown(_ layout: PlacementLayout) -> PlacementLayout? {
            guard let at = layout.entries.firstIndex(where: { $0.id == focus && $0.tier.isFace }) else { return nil }
            var entries = layout.entries
            entries[at] = PlacementEntry(id: focus, tier: .topFirst, offset: entries[at].offset)
            return layout.drawing(entries)
        }
        return grown(resting)
            ?? grown(run(snapshot.with(topIDs: [], previous: resting, kept: focus)).laid) ?? resting
    }

    /// The layout, and the exact circle tests the pass made to reach it: the
    /// work the cost tests bound, deterministic where a wall clock is not.
    static func measured(_ snapshot: PlacementSnapshot) -> (layout: PlacementLayout, circleTests: Int) {
        let pass = run(snapshot)
        return (pass.shown, pass.circleTests)
    }

    /// The candidates standing in the region and visible, in placement
    /// order: where each lands, and how big a marker is there.
    private struct Considered {
        var slots: [Int] = []
        var points: [CGPoint] = []
        var scales: [Double] = []

        init(_ snapshot: PlacementSnapshot) {
            let order = PlacementEngine.placementOrder(snapshot)
            slots.reserveCapacity(order.count)
            points.reserveCapacity(order.count)
            scales.reserveCapacity(order.count)
            for slot in order {
                guard let placed = snapshot.projection.placed(snapshot.index.candidates[slot].anchor),
                      placed.point.x.isFinite, placed.point.y.isFinite, !snapshot.projection.culls(placed.point)
                else { continue }
                slots.append(slot)
                points.append(placed.point)
                // A tilted camera's markers are smaller in the distance
                // (#2668): never bigger than flat, never vanishing.
                scales.append(PlacementPass.kept(placed.scale))
            }
        }
    }

    /// The pass before the lens (`laid`) and through it (`shown`).
    private static func run(_ snapshot: PlacementSnapshot)
        -> (laid: PlacementLayout, shown: PlacementLayout, circleTests: Int) {
        let considered = Considered(snapshot)
        let slots = considered.slots
        var pass = PlacementPass(snapshot: snapshot, points: considered.points)
        // The cities and countries first (#3161), then every post on its own.
        let places = snapshot.rings.map { layPlaces($0, snapshot, considered, pass: &pass) }
        let grouped = snapshot.rings?.byCloseness == true
        let candidates = snapshot.index.candidates
        let alone = slots.indices.filter { !grouped && (places == nil || candidates[slots[$0]].place == nil) }
        let before = pass.entries.count
        for index in alone {
            pass.place(slot: slots[index], at: considered.points[index], scale: considered.scales[index])
        }
        // A hidden post goes to a face on its own, never to a city's (#3142).
        var groups = hiddenGroups(
            entries: Array(pass.entries[before...]), ids: alone.map { candidates[slots[$0]].id },
            points: alone.map { considered.points[$0] }
        )
        groups.merge(places?.groups ?? [:]) { own, _ in own }
        var laid = PlacementLayout(
            entries: pass.entries, region: snapshot.region, considered: slots.count, groups: groups
        )
        laid.ringMemory = places?.memory ?? .empty
        laid.flowers = places?.flowers ?? [:]
        laid.placeDots = places?.dots ?? [:]
        return (laid, lensed(laid, snapshot, considered), pass.circleTests)
    }

    private static func layPlaces(
        _ rings: PlacementRings, _ snapshot: PlacementSnapshot, _ considered: Considered, pass: inout PlacementPass
    ) -> PlacementPass.LaidPlaces {
        var placed: [Int: PlacementPass.Placed] = [:]
        placed.reserveCapacity(considered.slots.count)
        for index in considered.slots.indices {
            let slot = considered.slots[index]
            placed[slot] = (slot, considered.points[index], considered.scales[index])
        }
        return pass.layPlaces(
            rings, projection: snapshot.projection, index: snapshot.index, placed: placed,
            focus: snapshot.topIDs.first.flatMap(snapshot.index.slot(of:)), isShown: { snapshot.region.contains($0) }
        )
    }

    /// The layout drawn through the lens (#2863, `PlacementLens`, the
    /// owner's device 2026-12-13): the focus — the first of the three — at
    /// its full size, the markers round it pushed aside while it is focused.
    /// A post-pass: the pass, its memory and the resting layout never see
    /// it. As is when nothing is focused, and in a street view — unless the
    /// focus drifts toward the free map's centre (`PlacementHeardDrift`).
    private static func lensed(
        _ layout: PlacementLayout, _ snapshot: PlacementSnapshot, _ considered: Considered
    ) -> PlacementLayout {
        guard snapshot.rings != nil || snapshot.config.heardDrift != nil,
              let focus = snapshot.topIDs.first else { return layout }
        var places: [String: PlacementLens.Place] = [:]
        for index in considered.slots.indices {
            let candidate = snapshot.index.candidates[considered.slots[index]]
            places[candidate.id] = PlacementLens.Place(
                point: considered.points[index], scale: considered.scales[index], shape: candidate.shape
            )
        }
        return PlacementLens.apply(
            layout, focus: focus, places: places, config: snapshot.config, freeArea: snapshot.freeArea,
            disc: snapshot.projection.disc, rules: snapshot.lensRules
        )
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

    /// The candidates standing in the region: the top three by rank, then the
    /// post a glide chose (#3213), then the rest by priority. A top face
    /// outside the region is not placed. The focus the lens grows (#2863)
    /// keeps its place in the priority, so the pass lays the same with it as
    /// without.
    fileprivate static func placementOrder(_ snapshot: PlacementSnapshot) -> [Int] {
        var order = snapshot.index.slots(in: snapshot.region)
        var first: [Int] = []
        let lensed = snapshot.rings != nil ? snapshot.topIDs.first : nil
        for id in snapshot.topIDs.prefix(PlacementTier.tops.count) where id != lensed {
            guard let slot = snapshot.index.slot(of: id), !first.contains(slot),
                  let position = order.firstIndex(of: slot) else { continue }
            order.remove(at: position)
            first.append(slot)
        }
        if let slot = snapshot.keptID.flatMap(snapshot.index.slot(of:)), let position = order.firstIndex(of: slot) {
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
