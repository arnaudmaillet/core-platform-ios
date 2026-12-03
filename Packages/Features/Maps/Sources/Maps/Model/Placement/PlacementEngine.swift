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

    init(
        index: PlacementIndex, region: MapRect, projection: PlacementProjection, topIDs: [String] = [],
        previous: PlacementLayout? = nil, config: PlacementConfig = .default
    ) {
        self.index = index
        self.region = region
        self.projection = projection
        self.topIDs = topIDs
        self.previous = previous
        self.config = config
    }

    /// The same pass with another top three and last layout.
    func with(topIDs: [String], previous: PlacementLayout?) -> PlacementSnapshot {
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
    static func layouts(_ snapshot: PlacementSnapshot) -> PlacementRoomLayouts {
        let resting = layout(snapshot.with(topIDs: [], previous: snapshot.previous))
        guard !snapshot.topIDs.isEmpty else {
            return PlacementRoomLayouts(shown: resting, resting: resting)
        }
        let shown = layout(snapshot.with(topIDs: snapshot.topIDs, previous: resting))
        return PlacementRoomLayouts(shown: shown, resting: resting)
    }

    /// The layout, and the exact circle tests the pass made to reach it: the
    /// work the cost tests bound, deterministic where a wall clock is not.
    static func measured(_ snapshot: PlacementSnapshot) -> (layout: PlacementLayout, circleTests: Int) {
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
        for index in slots.indices {
            pass.place(slot: slots[index], at: points[index], scale: scales[index])
        }
        let layout = PlacementLayout(entries: pass.entries, region: snapshot.region, considered: slots.count)
        return (layout, pass.circleTests)
    }

    /// The candidates standing in the region: the top three by rank, then
    /// the rest by priority. A top face outside the region is not placed.
    private static func placementOrder(_ snapshot: PlacementSnapshot) -> [Int] {
        var order = snapshot.index.slots(in: snapshot.region)
        var first: [Int] = []
        for id in snapshot.topIDs.prefix(PlacementTier.tops.count) {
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
    static func layouts(_ snapshot: PlacementSnapshot) async -> PlacementRoomLayouts {
        await Task.detached(priority: .userInitiated) { PlacementEngine.layouts(snapshot) }.value
    }
}
