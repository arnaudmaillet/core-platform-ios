import Foundation
import simd

/// What each city or country shows (#3161): its own ring, one face, a small
/// dot or nothing, by how far it stands from the bigger ones
/// (`PlacementRingTuning`). The biggest first; each takes the best state
/// that leaves every bigger one's ring free.
///
/// Every place the map knows is planned, on the screen or off it, and
/// measured along the ground (`PlacementMetric`): a pan never changes a
/// plan. Pure: the same places give the same plan.
struct PlacementRingPlan {
    /// One place and its posts.
    struct Group {
        let id: String
        let centre: MapPoint
        /// How many posts it holds: the most keeps its ring.
        let posts: Int
        /// Its posts in hand, by slot, the best first.
        let members: [Int]
    }

    /// What a group shows.
    struct Seat {
        let state: PlacementRings.State
        /// How far straight out it moves, and from which group's ring.
        var push = 0.0
        var from: Int?
        /// How many times larger the map must be for it to open.
        var opens = 1.0
    }

    /// The groups, the biggest first, and each one's seat.
    let groups: [Group]
    let seats: [Seat]

    init(groups all: [Group], metric: PlacementMetric, memory: PlacementRings.Memory) {
        groups = all.sorted { $0.posts != $1.posts ? $0.posts > $1.posts : $0.id < $1.id }
        var plan = Planner(metric: metric)
        for (index, group) in groups.enumerated() {
            plan.seat(group, at: index, last: memory.places[group.id]?.state)
        }
        seats = plan.seats
    }

    private typealias Tuning = PlacementRingTuning

    /// A group already seated: where it is drawn and where it truly is.
    private struct Seated {
        let index: Int
        let state: PlacementRings.State
        let truth: SIMD3<Double>
        let drawn: SIMD3<Double>
        /// It holds more than one post: a ring's room, once open.
        let isCrowd: Bool
    }

    private struct Cell: Hashable {
        let x: Int, y: Int, z: Int
    }

    private struct Planner {
        let metric: PlacementMetric
        var seats: [Seat] = []
        private var cells: [Cell: [Seated]] = [:]

        /// Past this, two places never meet.
        private static let reach = Tuning.ownRing + Tuning.climb + Tuning.movedFace - Tuning.dot

        init(metric: PlacementMetric) { self.metric = metric }

        private func cell(_ position: SIMD3<Double>) -> Cell {
            func part(_ value: Double) -> Int { Int((value / Self.reach).rounded(.down)) }
            return Cell(x: part(position.x), y: part(position.y), z: part(position.z))
        }

        /// The groups seated near `position`, in seating order.
        private func near(_ position: SIMD3<Double>) -> [Seated] {
            let middle = cell(position)
            var found: [Seated] = []
            for x in -1...1 {
                for y in -1...1 {
                    for z in -1...1 {
                        found += cells[Cell(x: middle.x + x, y: middle.y + y, z: middle.z + z)] ?? []
                    }
                }
            }
            return found.sorted { $0.index < $1.index }
        }

        mutating func seat(_ group: Group, at index: Int, last: PlacementRings.State?) {
            let truth = metric.position(group.centre)
            guard truth.x.isFinite, truth.y.isFinite, truth.z.isFinite else {
                seats.append(Seat(state: .hidden))
                return
            }
            let near = near(truth)
            var (seat, drawn) = best(truth, isCrowd: group.posts > 1, near: near, last: last)
            if seat.state < .face { seat.opens = opening(truth, isCrowd: group.posts > 1, near: near) }
            seats.append(seat)
            cells[cell(truth), default: []].append(
                Seated(index: index, state: seat.state, truth: truth, drawn: drawn, isCrowd: group.posts > 1)
            )
        }

        /// The best state `truth` can take, and where it is then drawn.
        private func best(
            _ truth: SIMD3<Double>, isCrowd: Bool, near: [Seated], last: PlacementRings.State?
        ) -> (Seat, SIMD3<Double>) {
            func climb(_ state: PlacementRings.State) -> Double {
                guard let last, state > last else { return 0 }
                return Tuning.climb
            }
            if isCrowd, clears(truth, near: near, ring: Tuning.ownRing, face: Tuning.face, dot: Tuning.movedFace,
                               more: climb(.ring)) {
                return (Seat(state: .ring), truth)
            }
            if let found = moved(
                truth, to: Tuning.face, from: Tuning.movedFace, near: near, face: Tuning.faceToFace,
                dot: Tuning.faceToDot, more: climb(.face)
            ) { return (Seat(state: .face, push: found.push, from: found.from), found.spot) }
            if let found = moved(
                truth, to: Tuning.movedFace, from: Tuning.dot, near: near, face: Tuning.faceToDot,
                dot: Tuning.dotToDot, more: climb(.dot)
            ) { return (Seat(state: .dot, push: found.push, from: found.from), found.spot) }
            return (Seat(state: .hidden), truth)
        }

        /// Whether `position` keeps each seated group's room.
        private func clears(
            _ position: SIMD3<Double>, near: [Seated], ring: Double, face: Double, dot: Double, more: Double,
            except: Int? = nil
        ) -> Bool {
            near.allSatisfy { other in
                guard other.index != except else { return true }
                let room: Double
                switch other.state {
                case .hidden: return true
                case .ring: room = ring
                case .face: room = face
                case .dot: room = dot
                }
                return metric.distance(position, other.drawn) >= room + more - 1e-6
            }
        }

        /// `truth`, moved straight out of the nearest ring when it stands
        /// between `from` and `to` of its dot. Nil: no room.
        private func moved(
            _ truth: SIMD3<Double>, to: Double, from: Double, near: [Seated], face: Double, dot: Double, more: Double
        ) -> (spot: SIMD3<Double>, push: Double, from: Int?)? {
            var nearest: (ring: Seated, distance: Double)?
            for other in near where other.state == .ring {
                let distance = metric.distance(truth, other.drawn)
                if let nearest, nearest.distance <= distance { continue }
                nearest = (other, distance)
            }
            guard let nearest, nearest.distance < to else {
                // Off every ring already: only the others' room is climbed.
                let free = clears(truth, near: near, ring: to - more, face: face, dot: dot, more: more)
                return free ? (truth, 0, nil) : nil
            }
            guard nearest.distance >= from + more else { return nil }
            let spot = metric.moved(truth, awayFrom: nearest.ring.drawn, to: to)
            guard clears(spot, near: near, ring: to, face: face, dot: dot, more: 0, except: nearest.ring.index) else {
                return nil
            }
            return (spot, to - nearest.distance, nearest.ring.index)
        }

        /// How many times larger the map must be for a place at `truth` to
        /// open: its own ring, or its one face, clear of every bigger one's.
        private func opening(_ truth: SIMD3<Double>, isCrowd: Bool, near: [Seated]) -> Double {
            var factor = 1.0
            for other in near {
                let distance = metric.distance(truth, other.truth)
                guard distance > 1e-6 else { continue }
                let room = isCrowd && other.isCrowd ? Tuning.ownRing : Tuning.face
                factor = max(factor, (room + Tuning.climb) / distance)
            }
            return factor * 1.02
        }
    }
}

// MARK: - The groups

extension PlacementRingPlan {
    /// The places posts are grouped by: the ones the server counts and the
    /// ones the posts in hand name; without either, the crowds the posts make
    /// on the screen.
    static func groups(_ rings: PlacementRings, index: PlacementIndex, metric: PlacementMetric) -> [Group] {
        guard !rings.byCloseness else { return crowds(rings.memory, index: index, metric: metric) }
        var groups: [Group] = []
        var counted: Set<String> = []
        for place in rings.places where place.posts > 0 && counted.insert(place.id).inserted {
            groups.append(Group(
                id: place.id, centre: place.centre, posts: place.posts, members: index.members[place.id] ?? []
            ))
        }
        for (id, members) in index.members where !counted.contains(id) {
            guard let first = members.first else { continue }
            groups.append(Group(
                id: id, centre: index.candidates[first].anchor, posts: members.count, members: members
            ))
        }
        return groups
    }

    /// The crowds: each post joins the first one laid within
    /// `PlacementRingTuning.close`, the crowds of the last pass first, then
    /// by priority. A post that joined one needs a little more room to leave
    /// it.
    private static func crowds(
        _ memory: PlacementRings.Memory, index: PlacementIndex, metric: PlacementMetric
    ) -> [Group] {
        typealias Tuning = PlacementRingTuning
        struct Crowd {
            let seed: Int
            let position: SIMD3<Double>
            var members: [Int]
        }
        struct Cell: Hashable {
            let x: Int, y: Int, z: Int
        }
        let side = Tuning.close + Tuning.climb
        func cell(_ position: SIMD3<Double>) -> Cell {
            func part(_ value: Double) -> Int { Int((value / side).rounded(.down)) }
            return Cell(x: part(position.x), y: part(position.y), z: part(position.z))
        }
        var crowds: [Crowd] = []
        var cells: [Cell: [Int]] = [:]
        let slots = index.candidates.indices
        let wasSeed = slots.map { memory.places[crowdID(index.candidates[$0].id)] != nil }
        let isFirst = memory.places.isEmpty
        for slot in slots.filter({ wasSeed[$0] }) + slots.filter({ !wasSeed[$0] }) {
            let position = metric.position(index.candidates[slot].anchor)
            guard position.x.isFinite, position.y.isFinite, position.z.isFinite else { continue }
            let room = wasSeed[slot] || isFirst ? Tuning.close : side
            let middle = cell(position)
            var around: [Int] = []
            for x in -1...1 {
                for y in -1...1 {
                    for z in -1...1 { around += cells[Cell(x: middle.x + x, y: middle.y + y, z: middle.z + z)] ?? [] }
                }
            }
            let joined = around.filter { metric.distance(crowds[$0].position, position) < room }.min()
            if let joined {
                crowds[joined].members.append(slot)
            } else {
                cells[middle, default: []].append(crowds.count)
                crowds.append(Crowd(seed: slot, position: position, members: [slot]))
            }
        }
        return crowds.map { crowd in
            let seed = index.candidates[crowd.seed]
            return Group(
                id: crowdID(seed.id), centre: seed.anchor, posts: crowd.members.count, members: crowd.members.sorted()
            )
        }
    }

    private static func crowdID(_ seed: String) -> String { "near:" + seed }
}
