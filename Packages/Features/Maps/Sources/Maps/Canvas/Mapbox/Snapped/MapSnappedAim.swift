import CoreGraphics
import Foundation

// The swipe's target while the finger is down (#2832, `-map-swipe-target`,
// the owner 2026-12-11): which face the release would land on, shown before
// the finger lifts — and, drawing the bow (`-map-swipe-draw`), a longer
// swipe aiming farther, one candidate per detent. Pure: the navigator feeds
// it the gesture, the canvas draws what it answers: the target's quiet
// pre-halo and the dotted bridge to it (#2906, `MapPreHalo`, `MapAimBridge`).

/// Every number of the aim, tuned on the device.
struct MapSnappedAimTuning: Equatable {
    /// The neighbour holds this much of the drawn distance, in points: an
    /// ordinary, slightly long swipe never skips a post.
    var firstDetent: CGFloat = 120
    /// Each slice of drag past it aims one candidate farther, in points.
    var detentSlice: CGFloat = 50
    /// The most detents: about the screen's length.
    var maxDetents = 5
    /// A release this fast (points a second) is a flick: the neighbour,
    /// whatever its length — only the drawn distance adds reach.
    var flickSpeed: CGFloat = 900
    /// The off-screen arc's length along the edge, in points.
    var arcLength: CGFloat = 120

    static let standard = MapSnappedAimTuning()
}

enum MapSnappedAim {
    /// What the swipe aims at now.
    struct Aim: Equatable {
        /// The face the release lands on; nil when it reaches farther that
        /// way (`MapSnappedReach`).
        let target: MapSnappedPick.Candidate?
        /// Which way the step goes, on the screen: the opposite of the
        /// finger.
        let direction: CGVector
        /// The detent drawn: 0 the neighbour.
        let detent: Int
        /// Whether the target stands on the screen (its pre-halo, #2906) or
        /// off it (the edge's arc).
        let onScreen: Bool
    }

    /// The candidates in the step's cones, in the release's order: the first
    /// cone's by score, then the wider cone's; those on the screen first,
    /// then those off it within `reach` of `origin`. The first is exactly
    /// the one a plain step lands on: `MapSnappedNavigator.next` is it. Not
    /// `whole`: those on the screen alone when there are any (the off-screen
    /// posts asked for only when needed).
    static func ranked(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning, whole: Bool = true
    ) -> [MapSnappedPick.Candidate] {
        let near = rank(onScreen, from: origin, direction: direction, excluding: focused, seen: seen, tuning: tuning)
        if !whole, !near.isEmpty { return near }
        let within = offScreen().filter { hypot($0.centre.x - origin.x, $0.centre.y - origin.y) <= reach }
        let far = rank(within, from: origin, direction: direction, excluding: focused, seen: seen, tuning: tuning)
        let shown = Set(near.map(\.id))
        return near + far.filter { !shown.contains($0.id) }
    }

    /// `candidates` in the cones round `direction`, by `MapSnappedPick`'s
    /// score: the first cone's, then those only in the wider one.
    private static func rank(
        _ candidates: [MapSnappedPick.Candidate], from origin: CGPoint, direction: CGVector,
        excluding focused: String?, seen: Set<String>, tuning: MapSnappedNavTuning
    ) -> [MapSnappedPick.Candidate] {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else { return [] }
        var taken: Set<String> = []
        var ranked: [MapSnappedPick.Candidate] = []
        // Aim beats novelty (#2924): within the narrow cone, the nearest.
        if let aim = tuning.aimCone {
            typealias Aimed = (candidate: MapSnappedPick.Candidate, distance: Double, index: Int)
            let aimed = candidates.enumerated().compactMap { index, candidate -> Aimed? in
                guard candidate.id != focused,
                      let seen = bearing(of: candidate, from: origin, direction: direction, length: length),
                      seen.angle <= aim * .pi / 180 else { return nil }
                return (candidate, seen.distance, index)
            }.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
            for (candidate, _, _) in aimed {
                taken.insert(candidate.id)
                ranked.append(candidate)
            }
        }
        for cone in tuning.cones {
            let half = cone * .pi / 180
            var scored: [(candidate: MapSnappedPick.Candidate, score: Double, index: Int)] = []
            for (index, candidate) in candidates.enumerated() where candidate.id != focused && !taken.contains(candidate.id) {
                let dx = Double(candidate.centre.x - origin.x), dy = Double(candidate.centre.y - origin.y)
                let distance = hypot(dx, dy)
                guard distance > 0.5 else { continue }
                let cosine = (dx * Double(direction.dx) + dy * Double(direction.dy)) / (distance * Double(length))
                let angle = acos(max(-1, min(1, cosine)))
                guard angle <= half else { continue }
                var score = distance * (1 + tuning.angleWeight * angle)
                if seen.contains(candidate.id) { score *= tuning.seenWeight }
                scored.append((candidate, score, index))
            }
            // Ties as `MapSnappedPick.next`: the first met.
            scored.sort { ($0.score, $0.index) < ($1.score, $1.index) }
            for entry in scored {
                taken.insert(entry.candidate.id)
                ranked.append(entry.candidate)
            }
        }
        return ranked
    }

    /// `candidate`'s distance from `origin` and its angle off `direction`
    /// (radians); nil on `origin` itself.
    private static func bearing(
        of candidate: MapSnappedPick.Candidate, from origin: CGPoint, direction: CGVector, length: CGFloat
    ) -> (distance: Double, angle: Double)? {
        let dx = Double(candidate.centre.x - origin.x), dy = Double(candidate.centre.y - origin.y)
        let distance = hypot(dx, dy)
        guard distance > 0.5 else { return nil }
        let cosine = (dx * Double(direction.dx) + dy * Double(direction.dy)) / (distance * Double(length))
        return (distance, acos(max(-1, min(1, cosine))))
    }

    /// The detent a drawn `distance` (from the gesture's start to the finger
    /// now) holds: the first wide, then even slices, capped. A flick (`speed`
    /// past `flickSpeed`) holds the first, whatever its length.
    static func detent(distance: CGFloat, speed: CGFloat, tuning: MapSnappedAimTuning = .standard) -> Int {
        guard speed < tuning.flickSpeed, distance >= tuning.firstDetent, tuning.detentSlice > 0 else { return 0 }
        let past = Int(((distance - tuning.firstDetent) / tuning.detentSlice).rounded(.down)) + 1
        return min(past, max(tuning.maxDetents - 1, 0))
    }

    /// A swipe to aim: `translation` at `speed`, from the focused face at
    /// `origin`, among the faces on the screen and those off it within
    /// `reach`; `draws` when the bow is on.
    struct Swipe {
        let translation: CGVector
        let speed: CGFloat
        let origin: CGPoint
        let onScreen: [MapSnappedPick.Candidate]
        let offScreen: () -> [MapSnappedPick.Candidate]
        let reach: CGFloat
        let focused: String?
        let seen: Set<String>
        let draws: Bool
        /// The swipe scrubs the step (#2931, the MVP): it aims from
        /// `MapStepScrub.start`, before it counts as a step.
        var scrubs = false
    }

    /// What `swipe` aims at: nil while it would not count as a step. Plain,
    /// the release's own target; drawing, the candidate its detent holds, or
    /// the reach past the last one.
    static func aim(
        _ swipe: Swipe, tuning: MapSnappedNavTuning = .standard, aimTuning: MapSnappedAimTuning = .standard
    ) -> Aim? {
        let distance = hypot(swipe.translation.dx, swipe.translation.dy)
        guard swipe.scrubs
            ? distance >= MapStepScrub.start
            : MapSwipeClassifier.isStep(distance: distance, speed: swipe.speed, tuning: tuning) else { return nil }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: swipe.translation)
        let shown = Set(swipe.onScreen.map(\.id))
        let ranked = ranked(
            from: swipe.origin, direction: direction, onScreen: swipe.onScreen, offScreen: swipe.offScreen,
            reach: swipe.reach, excluding: swipe.focused, seen: swipe.seen, tuning: tuning, whole: swipe.draws
        )
        // Plain, the neighbour: the release's own target.
        let detent = swipe.draws ? detent(distance: distance, speed: swipe.speed, tuning: aimTuning) : 0
        let target = ranked.indices.contains(detent) ? ranked[detent] : nil
        return Aim(target: target, direction: direction, detent: detent, onScreen: target.map { shown.contains($0.id) } ?? false)
    }

    /// Where the line from `origin` along `direction` leaves `rect`, whose
    /// corners are rounded by `corner` (the display's): on a side, or on a
    /// corner's curve. Nil when `origin` is outside or the direction none.
    static func edgePoint(from origin: CGPoint, direction: CGVector, in rect: CGRect, corner: CGFloat) -> CGPoint? {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0, rect.contains(origin) else { return nil }
        let ux = direction.dx / length, uy = direction.dy / length
        // The square rectangle's exit.
        var exit = CGFloat.infinity
        if ux > 0 { exit = min(exit, (rect.maxX - origin.x) / ux) }
        if ux < 0 { exit = min(exit, (rect.minX - origin.x) / ux) }
        if uy > 0 { exit = min(exit, (rect.maxY - origin.y) / uy) }
        if uy < 0 { exit = min(exit, (rect.minY - origin.y) / uy) }
        guard exit.isFinite else { return nil }
        let point = CGPoint(x: origin.x + ux * exit, y: origin.y + uy * exit)
        let radius = min(max(corner, 0), rect.width / 2, rect.height / 2)
        guard radius > 0 else { return point }
        // In a corner's square: where the line meets that corner's curve.
        let cx = point.x < rect.minX + radius ? rect.minX + radius : (point.x > rect.maxX - radius ? rect.maxX - radius : nil)
        let cy = point.y < rect.minY + radius ? rect.minY + radius : (point.y > rect.maxY - radius ? rect.maxY - radius : nil)
        guard let cx, let cy else { return point }
        // origin + t u on the circle (cx, cy, radius): the far root.
        let ox = origin.x - cx, oy = origin.y - cy
        let b = ox * ux + oy * uy
        let c = ox * ox + oy * oy - radius * radius
        let discriminant = b * b - c
        guard discriminant >= 0 else { return point }
        let t = -b + discriminant.squareRoot()
        return CGPoint(x: origin.x + ux * t, y: origin.y + uy * t)
    }
}
