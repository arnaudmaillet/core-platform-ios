import CoreGraphics
import Foundation

// The swipe's live target while the finger is down (#2832, the owner
// 2026-12-11): which face the release would land on, known before the finger
// lifts — the face the scrub grows (#2931). Pure: the navigator feeds it the
// gesture, the faces draw what it answers.

enum MapSnappedAim {
    /// What the swipe aims at now.
    struct Aim: Equatable {
        /// The face the release lands on; nil when it reaches farther that
        /// way (`MapSnappedReach`).
        let target: MapSnappedPick.Candidate?
        /// Which way the step goes, on the screen: the opposite of the
        /// finger.
        let direction: CGVector
        /// Whether the target stands on the screen or off it (its thumbnail
        /// at the stage's edge, #2931).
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
        scored(
            from: origin, direction: direction, onScreen: onScreen, offScreen: offScreen, reach: reach,
            excluding: focused, seen: seen, tuning: tuning, whole: whole
        ).map(\.candidate)
    }

    /// A candidate as the ranking met it (#2981: the debug overlay shows
    /// why the target wins): its distance and angle off the way, the cone it
    /// was ranked in (degrees, half angle) — the aim cone's are ranked by
    /// distance alone — and `MapSnappedPick`'s score.
    struct Ranked: Equatable {
        let candidate: MapSnappedPick.Candidate
        let distance: Double
        /// Radians.
        let angle: Double
        let cone: Double
        let isAimed: Bool
        let score: Double
    }

    /// `ranked`, each candidate with what ranked it.
    static func scored(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning, whole: Bool = true
    ) -> [Ranked] {
        let near = rank(onScreen, from: origin, direction: direction, excluding: focused, seen: seen, tuning: tuning)
        if !whole, !near.isEmpty { return near }
        let within = offScreen().filter { hypot($0.centre.x - origin.x, $0.centre.y - origin.y) <= reach }
        let far = rank(within, from: origin, direction: direction, excluding: focused, seen: seen, tuning: tuning)
        let shown = Set(near.map(\.candidate.id))
        return near + far.filter { !shown.contains($0.candidate.id) }
    }

    /// `candidates` in the cones round `direction`: within the aim cone the
    /// nearest first (#2924), then by `MapSnappedPick`'s score, the first
    /// cone's, then those only in the wider ones.
    private static func rank(
        _ candidates: [MapSnappedPick.Candidate], from origin: CGPoint, direction: CGVector,
        excluding focused: String?, seen: Set<String>, tuning: MapSnappedNavTuning
    ) -> [Ranked] {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else { return [] }
        var taken: Set<String> = []
        var ranked: [Ranked] = []
        func score(_ id: String, distance: Double, angle: Double) -> Double {
            let score = distance * (1 + tuning.angleWeight * angle)
            return seen.contains(id) ? score * tuning.seenWeight : score
        }
        // Aim beats novelty (#2924): within the narrow cone, the nearest.
        typealias Aimed = (candidate: MapSnappedPick.Candidate, distance: Double, angle: Double, index: Int)
        let aimed = candidates.enumerated().compactMap { index, candidate -> Aimed? in
            guard candidate.id != focused,
                  let seen = bearing(of: candidate, from: origin, direction: direction, length: length),
                  seen.angle <= tuning.aimCone * .pi / 180 else { return nil }
            return (candidate, seen.distance, seen.angle, index)
        }.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
        for (candidate, distance, angle, _) in aimed {
            taken.insert(candidate.id)
            ranked.append(Ranked(
                candidate: candidate, distance: distance, angle: angle, cone: tuning.aimCone, isAimed: true,
                score: score(candidate.id, distance: distance, angle: angle)
            ))
        }
        for cone in tuning.cones {
            let half = cone * .pi / 180
            var scored: [(ranked: Ranked, index: Int)] = []
            for (index, candidate) in candidates.enumerated() where candidate.id != focused && !taken.contains(candidate.id) {
                let dx = Double(candidate.centre.x - origin.x), dy = Double(candidate.centre.y - origin.y)
                let distance = hypot(dx, dy)
                guard distance > 0.5 else { continue }
                let cosine = (dx * Double(direction.dx) + dy * Double(direction.dy)) / (distance * Double(length))
                let angle = acos(max(-1, min(1, cosine)))
                guard angle <= half else { continue }
                let entry = Ranked(
                    candidate: candidate, distance: distance, angle: angle, cone: cone, isAimed: false,
                    score: score(candidate.id, distance: distance, angle: angle)
                )
                scored.append((entry, index))
            }
            // Ties as `MapSnappedPick.next`: the first met.
            scored.sort { ($0.ranked.score, $0.index) < ($1.ranked.score, $1.index) }
            for entry in scored {
                taken.insert(entry.ranked.candidate.id)
                ranked.append(entry.ranked)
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

    /// A swipe to aim: `translation`, from the focused face at `origin`,
    /// among the faces on the screen and those off it within `reach`.
    struct Swipe {
        let translation: CGVector
        let origin: CGPoint
        let onScreen: [MapSnappedPick.Candidate]
        let offScreen: () -> [MapSnappedPick.Candidate]
        let reach: CGFloat
        let focused: String?
        let seen: Set<String>
    }

    /// What `swipe` aims at: nil under the scrub's start
    /// (`MapStepScrub.start`); else the release's own target — the
    /// neighbour that way — or none when it reaches farther.
    static func aim(_ swipe: Swipe, tuning: MapSnappedNavTuning = .standard) -> Aim? {
        guard hypot(swipe.translation.dx, swipe.translation.dy) >= MapStepScrub.start else { return nil }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: swipe.translation)
        let target = ranked(
            from: swipe.origin, direction: direction, onScreen: swipe.onScreen, offScreen: swipe.offScreen,
            reach: swipe.reach, excluding: swipe.focused, seen: swipe.seen, tuning: tuning, whole: false
        ).first
        let onScreen = target.map { target in swipe.onScreen.contains { $0.id == target.id } } ?? false
        return Aim(target: target, direction: direction, onScreen: onScreen)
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
