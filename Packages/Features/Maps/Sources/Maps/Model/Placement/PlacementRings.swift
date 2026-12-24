import CoreGraphics
import CoreLocation
import Foundation

/// The numbers of the cities' and countries' rings (#3161), in screen points
/// at scale 1: ONE place to tune them on the device.
///
/// By the distance between two places' true points, the smaller one — fewer
/// posts, never the one off the centre of the screen — shows:
///
/// | Distance | The smaller place |
/// |---|---|
/// | `ownRing` and more | its own ring |
/// | `face` to `ownRing` | one face on its true point |
/// | `movedFace` to `face` | one face moved straight out to `face` |
/// | `dot` to `movedFace` | a small dot moved straight out to `movedFace` |
/// | under `dot` | nothing, until the map zooms in |
enum PlacementRingTuning {
    /// The most faces on one ring.
    static let faces = 4
    /// A face's centre from the dot. Faces keep the large tier's 48 pt.
    static let radius = 43.0
    /// The ring's turn, clockwise from straight up: a badge hanging below a
    /// face touches neither the face under it nor the dot.
    static let turn = 20.0
    /// The turns tried when the sea or a border takes one of its spots.
    static let turns = [turn, 70, 45]

    static let ownRing = 160.0
    static let face = 100.0
    static let movedFace = 76.0
    static let dot = 52.0
    /// How much farther apart two places must be for the smaller one to take
    /// a better state than the one it is in: a state is left nearer than it
    /// is taken, so nothing blinks at a limit.
    static let climb = 6.0
    /// The room two single faces keep, centre to centre; a face and a small
    /// dot; two small dots.
    static let faceToFace = 60.0
    static let faceToDot = 32.0
    static let dotToDot = 14.0

    /// The map scales, over the one a ring was laid at, through which it
    /// keeps its faces: about half a zoom level either way.
    static let heldScales = (1 / 1.5)...1.5
    /// Without the server's places: how close to a face's post another one
    /// joins its group.
    static let close = 52.0
}

/// What a pass knows of the places it groups posts by (#3161): the cities in
/// a city view, the countries in a country view. Nil in a street view: every
/// post stands on its own point.
struct PlacementRings: Sendable {
    /// A place the server counts: its true point and how many posts it
    /// holds, in hand or not — a big city the screen left still keeps its
    /// room.
    struct Place: Sendable, Equatable {
        let id: String
        let centre: MapPoint
        let posts: Int
    }

    /// The land under a face: whether a coordinate stands in the same
    /// country as `centre`; nil when that is on the sea (no land test then).
    typealias Land = @Sendable (_ centre: CLLocationCoordinate2D) -> (@Sendable (CLLocationCoordinate2D) -> Bool)?

    /// The places counted. A place no count names weighs the posts in hand.
    var places: [Place] = []
    /// The server names no place: posts are grouped by how close they stand
    /// on the screen.
    var byCloseness = false
    /// What the last pass laid.
    var memory = Memory.empty
    var land: Land?
    /// The map's turn, in degrees: another one lays the sea elsewhere.
    var bearing = 0.0

    /// What a place shows, from nothing up.
    enum State: Int, Sendable, Comparable {
        case hidden
        /// The small dot, on its true point or moved out.
        case dot
        /// One face, on its true point or moved out.
        case face
        /// Its own ring.
        case ring

        static func < (lhs: State, rhs: State) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    /// A place as a pass laid it.
    struct Held: Sendable, Equatable {
        var state: State
        /// Its ring's faces, the best first, and each one's angle; a single
        /// face has none.
        var faces: [String] = []
        var angles: [Double] = []
        var turn = PlacementRingTuning.turn
        /// The map's scale its faces were chosen at.
        var scale = 0.0
        /// The map's scale and turn its spots' land was read at.
        var landScale = 0.0
        var landBearing = 0.0
    }

    /// The last pass's places, by id.
    struct Memory: Sendable, Equatable {
        var places: [String: Held] = [:]

        static let empty = Memory()
    }
}

/// A place reduced to its small dot (#3161): what its tap does.
struct PlacementPlaceDot: Sendable, Equatable {
    /// The place's id, and its true point: the dot may stand a little out.
    let place: String
    let centre: MapPoint
    /// How many times larger the map must be for the place to open.
    let opens: Double
}

extension PlacementRings {
    /// The posts a ring shows, of `members` (the best first): one an author,
    /// then the best of the others when the authors are too few. An unknown
    /// author is one of their own.
    static func choice(
        _ members: [Int], count: Int = PlacementRingTuning.faces, author: (Int) -> String?
    ) -> [Int] {
        var seen: Set<String> = []
        var chosen: [Int] = []
        var others: [Int] = []
        for member in members {
            guard chosen.count < count else { break }
            if let name = author(member), !seen.insert(name).inserted {
                if others.count < count { others.append(member) }
            } else {
                chosen.append(member)
            }
        }
        return chosen + others.prefix(count - chosen.count)
    }

    /// The posts a place laid as `held` shows now: the same while it is
    /// drawn at about the same scale, new ones only in free seats — a post
    /// the map loads never takes another's place under a finger (#2890) —
    /// unless its authors can now fill it better, or for a post that
    /// `takesSeat` (`PlacementPriority.takesSeat`): one its author has just
    /// published is seen at once, however full the ring.
    static func keeping(
        _ held: Held?, of members: [Int], count: Int = PlacementRingTuning.faces, scale: Double,
        slot: (String) -> Int?, author: (Int) -> String?, takesSeat: (Int) -> Bool = { _ in false }
    ) -> [Int] {
        let best = choice(members, count: count, author: author)
        guard let held, held.scale > 0, PlacementRingTuning.heldScales.contains(scale / held.scale) else { return best }
        let present = Set(members)
        var kept: [Int] = []
        for face in held.faces.prefix(count) {
            if let slot = slot(face), present.contains(slot) { kept.append(slot) }
        }
        for member in best where kept.count < count && !kept.contains(member) { kept.append(member) }
        // They stand first in line, for the spots the sea leaves and never the
        // seat a heard post borrows (`layRing`: the last one's).
        let sure = best.filter(takesSeat)
        var others = kept.filter { !sure.contains($0) }
        for member in sure where !kept.contains(member) {
            // Its author's own face there gives its seat, else the least
            // ranked: a slot is a rank (`PlacementIndex.candidates`).
            let own = others.filter { author($0) != nil && author($0) == author(member) }
            if let leaves = own.max() ?? others.max() { others.removeAll { $0 == leaves } }
        }
        kept = sure + others
        func authors(_ slots: [Int]) -> Int {
            var named: Set<String> = []
            var unknown = 0
            for slot in slots {
                if let name = author(slot) { named.insert(name) } else { unknown += 1 }
            }
            return named.count + unknown
        }
        return authors(kept) < authors(best) ? best : kept
    }

    /// Where `count` faces stand on a ring: evenly round it when every spot
    /// is `free`, else on the free ones of four — the turn that keeps the
    /// most. Fewer than two: the place shows one face on its true point.
    static func angles(count: Int, held: Double?, free: (Double) -> Bool) -> (turn: Double, angles: [Double]) {
        guard count > 1 else { return (PlacementRingTuning.turn, []) }
        var turns = PlacementRingTuning.turns
        if let held {
            turns.removeAll { $0 == held }
            turns.insert(held, at: 0)
        }
        func spots(_ turn: Double, _ number: Int) -> [Double] {
            (0..<number).map { turn + Double($0) * 360 / Double(number) }
        }
        for turn in turns {
            let even = spots(turn, count)
            if even.allSatisfy(free) { return (turn, even) }
        }
        var best: (turn: Double, angles: [Double]) = (PlacementRingTuning.turn, [])
        for turn in turns {
            let left = spots(turn, PlacementRingTuning.faces).filter(free)
            if left.count > best.angles.count { best = (turn, left) }
        }
        guard best.angles.count > 1 else { return (PlacementRingTuning.turn, []) }
        return (best.turn, Array(best.angles.prefix(count)))
    }

    /// `faces` on `angles`: one that had an angle keeps it, the others take
    /// what is left, the best nearest the top. As many as there are angles.
    static func seated(_ faces: [String], on angles: [Double], held: Held?) -> [(face: String, angle: Double)] {
        var before: [String: Double] = [:]
        if let held { for (face, angle) in zip(held.faces, held.angles) { before[face] = angle } }
        let seated = Array(faces.prefix(angles.count))
        var free = angles
        var taken: [String: Double] = [:]
        for face in seated {
            guard let angle = before[face], let index = free.firstIndex(where: { abs($0 - angle) < 0.01 }) else { continue }
            taken[face] = free.remove(at: index)
        }
        return seated.map { face in (face, taken[face] ?? free.removeFirst()) }
    }
}
