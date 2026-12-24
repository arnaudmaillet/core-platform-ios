import CoreGraphics
import Foundation

// The cities' and countries' rings laid by a pass (#3161): the plan says what
// each place shows (`PlacementRingPlan`), this puts it on the screen — before
// every post on its own, which then keeps off the rings.

extension PlacementPass {
    /// Where a considered post lands: its slot, its point and its scale.
    typealias Placed = (slot: Int, point: CGPoint, scale: Double)

    /// What the places of a pass came to.
    struct LaidPlaces {
        var memory = PlacementRings.Memory.empty
        /// Each ring's faces, by the first: its dot stands on that post's
        /// anchor.
        var flowers: [String: [String]] = [:]
        var dots: [String: PlacementPlaceDot] = [:]
        /// What each face or small dot stands for: its place's other posts.
        var groups: [String: [String]] = [:]
    }

    /// Lays every place `isShown` lets on the screen. `placed`: the posts
    /// that land on it, by slot. `focus`: the heard post, which takes a seat
    /// of its place's ring while it is heard.
    mutating func layPlaces(
        _ rings: PlacementRings, projection: PlacementProjection, index: PlacementIndex, placed: [Int: Placed],
        focus: Int?, isShown: (MapPoint) -> Bool
    ) -> LaidPlaces {
        let metric = projection.metric
        let plan = PlacementRingPlan(
            groups: PlacementRingPlan.groups(rings, index: index, metric: metric), metric: metric, memory: rings.memory
        )
        var laid = LaidPlaces()
        var taken: [(point: CGPoint, scale: Double)] = []
        for (group, seat) in zip(plan.groups, plan.seats) {
            var held = rings.memory.places[group.id] ?? PlacementRings.Held(state: seat.state)
            held.state = seat.state
            defer { laid.memory.places[group.id] = held }
            guard seat.state != .hidden, isShown(group.centre), let at = projection.placed(group.centre),
                  !projection.culls(at.point) else { continue }
            let scale = Self.kept(at.scale)
            var push = CGVector.zero
            if let from = seat.from, let ring = projection.placed(plan.groups[from].centre) {
                push = Self.away(from: ring.point, to: at.point, by: seat.push * scale)
            }
            // Flat, the plan's distances are the screen's. Near the globe's
            // limb the ground is foreshortened: what would come nearer a dot
            // than its own faces is not drawn there.
            let reach = seat.state == .ring ? 2 * PlacementRingTuning.radius : PlacementRingTuning.radius
            let stands = CGPoint(x: at.point.x + push.dx, y: at.point.y + push.dy)
            guard Self.clears(stands, of: taken, by: reach + PlacementRingTuning.climb) else { continue }
            let around = Around(centre: group.centre, point: at.point, scale: scale)
            // Kept free even with none of its posts in hand.
            if seat.state == .ring { taken.append((at.point, scale)) }
            guard !group.members.isEmpty else { continue }
            switch seat.state {
            case .hidden:
                continue
            case .dot:
                // The post it showed as a face turns into the dot.
                let before = group.members.first { candidates[$0].id == held.faces.first }
                guard let first = before ?? group.members.first, let post = placed[first] else { continue }
                layDot(post, around: around, push: push, group: group, opens: seat.opens, into: &laid)
            case .face:
                let chosen = seats(of: group, rings: rings, held: &held, metric: metric, count: 1)
                layRing(chosen, angles: [], around: around, push: push, group: group, placed: placed, focus: focus,
                        into: &laid)
            case .ring:
                let chosen = seats(of: group, rings: rings, held: &held, metric: metric, count: PlacementRingTuning.faces)
                let angles = settle(chosen, around: around, rings: rings, held: &held, projection: projection)
                layRing(chosen, angles: angles, around: around, push: .zero, group: group, placed: placed, focus: focus,
                        into: &laid)
            }
        }
        // The posts on their own stand no nearer a dot than its faces do.
        for ring in taken {
            grid.insert(x: ring.point.x, y: ring.point.y, radius: PlacementRingTuning.movedFace * ring.scale)
        }
        return laid
    }

    private typealias Group = PlacementRingPlan.Group

    /// A place on the screen.
    private struct Around {
        let centre: MapPoint
        let point: CGPoint
        let scale: Double
    }

    /// A tilted camera's scale, as the pass reads it (#2668).
    static func kept(_ scale: Double) -> Double {
        scale.isFinite ? min(max(scale, 0.05), 1) : 1
    }

    /// Whether `point` stands `reach` or more from every ring's dot.
    private static func clears(_ point: CGPoint, of rings: [(point: CGPoint, scale: Double)], by reach: Double) -> Bool {
        rings.allSatisfy { ring in
            let dx = Double(point.x - ring.point.x)
            let dy = Double(point.y - ring.point.y)
            return (dx * dx + dy * dy).squareRoot() >= reach * ring.scale
        }
    }

    private static func away(from ring: CGPoint, to point: CGPoint, by push: Double) -> CGVector {
        let dx = point.x - ring.x, dy = point.y - ring.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard push > 0, length > 1e-6 else { return .zero }
        return CGVector(dx: dx / length * push, dy: dy / length * push)
    }

    /// The posts `group` shows, `held` kept (`PlacementRings.keeping`).
    private func seats(
        of group: Group, rings: PlacementRings, held: inout PlacementRings.Held, metric: PlacementMetric, count: Int
    ) -> [Int] {
        var slots: [String: Int] = [:]
        for member in group.members where held.faces.contains(candidates[member].id) {
            slots[candidates[member].id] = member
        }
        let chosen = PlacementRings.keeping(
            held, of: group.members, count: count, scale: metric.scale, slot: { slots[$0] },
            author: { candidates[$0].author }, takesSeat: { candidates[$0].priority.takesSeat }
        )
        let ids = chosen.map { candidates[$0].id }
        guard ids != held.faces || held.scale == 0
            || !PlacementRingTuning.heldScales.contains(metric.scale / held.scale) else { return chosen }
        // Laid again: where each stood is known till `settle` seats them.
        if count == 1 { held.angles = [] }
        if count == 1 { held.faces = ids }
        held.scale = metric.scale
        return chosen
    }

    /// The angles `faces` take, in their order: the ones they had while the
    /// ring is the same, else the spots the land leaves free.
    private func settle(
        _ faces: [Int], around: Around, rings: PlacementRings, held: inout PlacementRings.Held,
        projection: PlacementProjection
    ) -> [Double] {
        let ids = faces.map { candidates[$0].id }
        // The same faces over the same ground: nothing to read again, and a
        // turn of the globe never moves one.
        if ids == held.faces, !held.angles.isEmpty, held.landBearing == rings.bearing,
           abs(projection.metric.scale / held.landScale - 1) < 1e-3 { return held.angles }
        let free = land(around, rings: rings, projection: projection)
        let found = PlacementRings.angles(count: ids.count, held: held.angles.isEmpty ? nil : held.turn) { degrees in
            free(PlacementFlower.spot(degrees: degrees, radius: PlacementRingTuning.radius * around.scale))
        }
        let seated = PlacementRings.seated(ids, on: found.angles, held: held)
        held.faces = ids
        held.angles = seated.map(\.angle)
        held.turn = found.turn
        held.landBearing = rings.bearing
        held.landScale = projection.metric.scale
        return held.angles
    }

    /// Whether a spot stands in the place's own country, on land: everywhere
    /// when the place itself is on none.
    private func land(
        _ around: Around, rings: PlacementRings, projection: PlacementProjection
    ) -> (CGVector) -> Bool {
        let step = PlacementFlower.inverseStep
        let east = MapPoint(x: around.centre.x + step, y: around.centre.y)
        let south = MapPoint(x: around.centre.x, y: around.centre.y + step)
        guard let holds = rings.land?(around.centre.coordinate), let right = projection.placed(east),
              let below = projection.placed(south),
              let inverse = PlacementFlower.LocalInverse(
                  at: around.point, east: right.point, south: below.point, step: step
              ) else { return { _ in true } }
        let centre = around.centre
        return { spot in
            let offset = inverse.mapOffset(dx: Double(spot.dx), dy: Double(spot.dy))
            return holds(MapPoint(x: centre.x + offset.dx, y: centre.y + offset.dy).coordinate)
        }
    }

    /// Puts `chosen` round the dot on `angles`, or the first alone on the
    /// place's point, `push` aside. A face the globe's limb or a bigger
    /// place's faces leave no room is not drawn: the others stay.
    private mutating func layRing(
        _ chosen: [Int], angles: [Double], around: Around, push: CGVector, group: Group, placed: [Int: Placed],
        focus: Int?, into laid: inout LaidPlaces
    ) {
        var faces = angles.count > 1 ? Array(chosen.prefix(angles.count)) : Array(chosen.prefix(1))
        guard let first = faces.first else { return }
        // The heard post is never a seat's owner: it leaves with the focus.
        if let focus, !faces.contains(focus), group.members.contains(focus) { faces[faces.count - 1] = focus }
        var drawn: [String] = []
        for (number, face) in faces.enumerated() {
            guard let post = placed[face] else { continue }
            var spot = push
            if angles.count > 1 {
                spot = PlacementFlower.spot(
                    degrees: angles[number], radius: PlacementRingTuning.radius * around.scale
                )
            }
            let centre = CGPoint(x: around.point.x + spot.dx, y: around.point.y + spot.dy)
            scale = around.scale
            guard stands(slot: face, at: centre, tier: .large) else { continue }
            commit(
                slot: face, tier: .large, offset: CGVector(dx: centre.x - post.point.x, dy: centre.y - post.point.y),
                anchor: post.point
            )
            drawn.append(candidates[face].id)
        }
        let members = group.members.map { candidates[$0].id }
        for face in drawn where members.count > 1 { laid.groups[face] = members.filter { $0 != face } }
        // Its dot stands on the place's true point: a post anchored there.
        guard angles.count > 1, !drawn.isEmpty else { return }
        laid.flowers[candidates[anchor(of: group, among: first)].id] = drawn
    }

    /// The post whose anchor is the place's point: any of a known place's,
    /// the first one of a crowd's.
    private func anchor(of group: Group, among first: Int) -> Int {
        guard candidates[first].anchor != group.centre else { return first }
        return group.members.first { candidates[$0].anchor == group.centre } ?? first
    }

    private mutating func layDot(
        _ post: Placed, around: Around, push: CGVector, group: Group, opens: Double, into laid: inout LaidPlaces
    ) {
        let centre = CGPoint(x: around.point.x + push.dx, y: around.point.y + push.dy)
        scale = around.scale
        guard stands(slot: post.slot, at: centre, tier: .dot) else { return }
        commit(
            slot: post.slot, tier: .dot, offset: CGVector(dx: centre.x - post.point.x, dy: centre.y - post.point.y),
            anchor: post.point
        )
        let id = candidates[post.slot].id
        laid.dots[id] = PlacementPlaceDot(place: group.id, centre: group.centre, opens: opens)
        let others = group.members.filter { $0 != post.slot }.map { candidates[$0].id }
        if !others.isEmpty { laid.groups[id] = others }
    }

    /// Whether `slot` may stand at `centre`: inside the globe's disc, over
    /// no other marker. The screen's chrome moves no city's face (#3161): a
    /// pan opens and closes no ring.
    private func stands(slot: Int, at centre: CGPoint, tier: PlacementTier) -> Bool {
        let radius = scaledRadius(slot: slot, tier: tier)
        let corner = corner(slot: slot, tier: tier)
        let outline = PlacementFlower.Outline(halfWidth: radius, halfHeight: radius, corner: corner ?? radius)
        guard disc?.contains(outline, at: centre) ?? true else { return false }
        return grid.isFree(
            x: centre.x, y: centre.y, radius: radius, corner: corner, clearance: 0, skirt: skirt(slot: slot, tier: tier)
        )
    }
}
