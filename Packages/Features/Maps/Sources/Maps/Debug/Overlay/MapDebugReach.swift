// ⚠️ THE WHOLE FILE: DEBUG only — the map's debug overlay (#2981).
#if DEBUG
import CoreGraphics
import Foundation

/// The swipe reach (#2981's first layer): the navigator's own pick asked for
/// a turn of directions — the eight an arrow shows, and every
/// `sampleStep` degrees between them — so the overlay shows every post a
/// flick can land on, and how wide a turn of the finger lands there. A post
/// only a few degrees catch is one a finger misses. Pure: the pick is given.
enum MapDebugReach {
    /// The turn's sampling, in degrees: 72 directions.
    static let sampleStep = 5.0

    /// The arrows' directions, clockwise from up (screen points: y down).
    static let octants = 8
    static let glyphs = ["↑", "↗", "→", "↘", "↓", "↙", "←", "↖"]

    /// The step direction `degrees` clockwise from up.
    static func direction(degrees: Double) -> CGVector {
        let radians = degrees * .pi / 180
        return CGVector(dx: sin(radians), dy: -cos(radians))
    }

    /// The octant `direction` falls in, 0 (up) to 7, clockwise.
    static func octant(of direction: CGVector) -> Int {
        var degrees = atan2(Double(direction.dx), Double(-direction.dy)) * 180 / .pi
        if degrees < 0 { degrees += 360 }
        return Int(((degrees + 22.5) / 45).rounded(.down)) % octants
    }

    /// A post a flick lands on, and the share of the turn that lands there.
    struct Reached: Equatable {
        let id: String
        /// The degrees of the turn that land on it.
        let span: Double
        /// The octant most of those directions fall in: its colour.
        let octant: Int
        /// Whether a flick reaches it by the trail (#2924), back or forward.
        let byTrail: Bool
    }

    /// One arrow: an octant's own direction and what it picks.
    struct Arrow: Equatable {
        let octant: Int
        let direction: CGVector
        let pick: MapSnappedNavigator.DebugPick
    }

    /// The arrows, and every post reached, the widest share first.
    static func sweep(pick: (CGVector) -> MapSnappedNavigator.DebugPick) -> (arrows: [Arrow], reached: [Reached]) {
        let samples = Int((360 / sampleStep).rounded())
        var arrows: [Arrow] = []
        var spans: [String: (count: Int, octants: [Int: Int], trail: Bool, first: Int)] = [:]
        for sample in 0..<samples {
            let degrees = Double(sample) * sampleStep
            let direction = direction(degrees: degrees)
            let picked = pick(direction)
            let octant = octant(of: direction)
            if (degrees / 45).rounded() * 45 == degrees {
                arrows.append(Arrow(octant: Int(degrees / 45) % octants, direction: direction, pick: picked))
            }
            guard let id = picked.faceID else { continue }
            var entry = spans[id] ?? (0, [:], false, sample)
            entry.count += 1
            entry.octants[octant, default: 0] += 1
            if case .retrace = picked { entry.trail = true }
            spans[id] = entry
        }
        let reached = spans.map { id, entry in
            let octant = entry.octants.max { ($0.value, -$0.key) < ($1.value, -$1.key) }?.key ?? 0
            return (Reached(id: id, span: Double(entry.count) * sampleStep, octant: octant, byTrail: entry.trail), entry.first)
        }
        .sorted { ($1.0.span, $0.1) < ($0.0.span, $1.1) }
        .map(\.0)
        return (arrows, reached)
    }
}
#endif
