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
/// projection, the featured post and the last layout. A value, so it crosses
/// to a background task (`PlacementOffMain`).
struct PlacementSnapshot: Sendable {
    let index: PlacementIndex
    let region: MapRect
    let projection: PlacementProjection
    /// The featured post (the centre pick): placed first, as a large face,
    /// in the slot it had (its view stands there).
    let featuredID: String?
    /// The room its view takes once grown, in screen points, centred on the
    /// featured face (#2629): no other marker's centre lies in it. Nil: none.
    let featuredRoom: CGSize?
    /// The last layout, for the hysteresis. Nil places from scratch.
    let previous: PlacementLayout?
    let config: PlacementConfig

    init(
        index: PlacementIndex, region: MapRect, projection: PlacementProjection,
        featuredID: String? = nil, featuredRoom: CGSize? = nil, previous: PlacementLayout? = nil,
        config: PlacementConfig = .default
    ) {
        self.index = index
        self.region = region
        self.projection = projection
        self.featuredID = featuredID
        self.featuredRoom = featuredRoom
        self.previous = previous
        self.config = config
    }

    /// The same pass with another room and last layout.
    func with(room: CGSize?, previous: PlacementLayout?) -> PlacementSnapshot {
        PlacementSnapshot(
            index: index, region: region, projection: projection, featuredID: featuredID, featuredRoom: room,
            previous: previous, config: config
        )
    }
}

/// A pass made with the featured view's room, and the same pass without it
/// (#2629): what is drawn, and what the neighbours come back to.
struct PlacementRoomLayouts: Sendable, Equatable {
    /// The layout drawn: the neighbours out of the featured view's room.
    let shown: PlacementLayout
    /// The layout without the room: the next pass's hysteresis, so a
    /// neighbour that made room goes back to its slot once the room goes,
    /// and a zoom while featured chains from where the markers rest.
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

    /// The resting layout from `snapshot`'s last one, without the room; then,
    /// when the featured view takes room, the shown layout from the resting
    /// one: each neighbour keeps its resting slot unless the room covers its
    /// centre, nudged out of it on its springs, else smaller, else hidden.
    static func layouts(_ snapshot: PlacementSnapshot) -> PlacementRoomLayouts {
        let resting = layout(snapshot.with(room: nil, previous: snapshot.previous))
        guard snapshot.featuredRoom != nil, snapshot.featuredID != nil else {
            return PlacementRoomLayouts(shown: resting, resting: resting)
        }
        let shown = layout(snapshot.with(room: snapshot.featuredRoom, previous: resting))
        return PlacementRoomLayouts(shown: shown, resting: resting)
    }

    /// The layout, and the exact circle tests the pass made to reach it: the
    /// work the cost tests bound, deterministic where a wall clock is not.
    static func measured(_ snapshot: PlacementSnapshot) -> (layout: PlacementLayout, circleTests: Int) {
        let order = placementOrder(snapshot)
        var slots: [Int] = []
        var points: [CGPoint] = []
        slots.reserveCapacity(order.count)
        points.reserveCapacity(order.count)
        for slot in order {
            guard let point = snapshot.projection.screenPoint(snapshot.index.candidates[slot].anchor),
                  point.x.isFinite, point.y.isFinite
            else { continue }
            slots.append(slot)
            points.append(point)
        }
        var pass = PlacementPass(snapshot: snapshot, points: points)
        for (slot, point) in zip(slots, points) {
            pass.place(slot: slot, at: point)
        }
        let layout = PlacementLayout(entries: pass.entries, region: snapshot.region, considered: slots.count)
        return (layout, pass.circleTests)
    }

    /// The candidates standing in the region, featured first, then by
    /// priority. A featured post outside the region is not placed.
    private static func placementOrder(_ snapshot: PlacementSnapshot) -> [Int] {
        var order = snapshot.index.slots(in: snapshot.region)
        if let featuredID = snapshot.featuredID,
           let featured = snapshot.index.slot(of: featuredID),
           let position = order.firstIndex(of: featured) {
            order.remove(at: position)
            order.insert(featured, at: 0)
        }
        return order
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
