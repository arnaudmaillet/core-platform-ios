import CoreGraphics
import Foundation

// The swipe's target (#2832): which face the release lands on, known while
// the finger is down — the face the scrub grows (#2931). Pure: the navigator
// feeds it the gesture and the faces as they are drawn now, the faces draw
// what it answers.
//
// The rule (#2982, the owner 2026-12-16: "the first face the finger points
// at"), from the focused face's drawn centre:
//
// 1. **The corridor.** The step's way casts a band a face wide
//    (`MapSnappedCorridor`); the target is the face whose drawn frame it
//    meets first along the way, within `fallbackCone` of it. A face behind
//    another is never the first: it is two steps away. Seen or not (#2924:
//    aim beats novelty).
// 2. **The fallback**, only when the corridor meets no face on the screen:
//    the nearest face within `fallbackCone` (the eight directions).
// 3. **Off the screen**, as before (#2803, #2924): within the aim cone the
//    nearest, then the cones by `MapSnappedPick`'s score, within `reach`.
// 4. None: the map reaches farther (`MapSnappedReach`).
//
// The faces are read as drawn — the scrub's growth, the lens's push, the
// springs (`MapSnappedPick.Candidate.drawn`) — every time the finger moves.
//
// ⚠️ WITH SATELLITES (#2982, `MapSatellites`): the heard face's satellites
// are the step's targets — the one whose frozen way (the axis it is drawn
// on) lies nearest the step's within ±45°, never where it is drawn — and
// they alone (#2989, the owner: the same eight places, so the viewer knows
// which gesture reaches which face): none answering, the way is EMPTY —
// nothing steps, the heard face leans and springs back with a light haptic
// (`MapEmptyWayLean`). Steps 3 and 4 (off the screen, farther) are a heard
// face's with no satellite at all (an isolated post, a crown not frozen).

enum MapSnappedAim {
    /// What the swipe aims at now.
    struct Aim: Equatable {
        /// The face the release lands on; nil when it reaches farther that
        /// way (`MapSnappedReach`).
        let target: MapSnappedPick.Candidate?
        /// Which way the step goes, on the screen: the finger's own way
        /// (#2982, `MapSwipeClassifier.stepDirection`).
        let direction: CGVector
        /// Whether the target stands on the screen or off it (its thumbnail
        /// at the stage's edge, #2931).
        let onScreen: Bool
        /// No target because the heard face's crown has none that way
        /// (#2989): an empty way, which resists. False when the target is
        /// nil for the map to reach farther (no crown).
        var isEmptyWay = false
    }

    /// The candidates in the release's order: on the screen, those the
    /// corridor meets by where it meets them, then the rest within the
    /// fallback cone by distance; then those off the screen within `reach`
    /// of `origin`, as before. The first is exactly the one a plain step
    /// lands on: `MapSnappedNavigator.next` is it. Not `whole`: those on the
    /// screen alone when there are any (the off-screen posts asked for only
    /// when needed).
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

    /// The step's target `direction` (#2982): with `satellites`, the one
    /// answering that way among `onScreen`, else none — an empty way
    /// (#2989); without, the ranking's first (`ranked`, not whole), nil:
    /// the map reaches farther. Takes `ranked`'s inputs plus the crown.
    // swiftlint:disable:next function_parameter_count
    static func first(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning, satellites: MapSatellites?
    ) -> MapSnappedPick.Candidate? {
        guard let satellites else {
            return ranked(
                from: origin, direction: direction, onScreen: onScreen, offScreen: offScreen, reach: reach,
                excluding: focused, seen: seen, tuning: tuning, whole: false
            ).first
        }
        return satellites.target(direction, among: onScreen, tuning: tuning)
    }

    /// Where a candidate was ranked (#2982).
    enum Stage: Equatable {
        /// The corridor meets its drawn frame: ranked by where.
        case corridor
        /// Within the fallback cone, off the corridor: ranked by distance.
        case fallback
        /// Off the screen, as before (#2924): within the aim cone by
        /// distance (`aimed`), else in `cone` (degrees, half angle) by
        /// `MapSnappedPick`'s score.
        case offScreen(cone: Double, aimed: Bool)
    }

    /// A candidate as the ranking met it (#2981: the debug overlay shows
    /// why the target wins): its drawn centre's distance and its angle off
    /// the way, its stage, and what ranked it there — the corridor's entry
    /// along the way (points), the fallback's distance, off the screen the
    /// aim cone's distance or `MapSnappedPick`'s score.
    struct Ranked: Equatable {
        let candidate: MapSnappedPick.Candidate
        let distance: Double
        /// Radians.
        let angle: Double
        let stage: Stage
        let key: Double
    }

    /// `ranked`, each candidate with what ranked it.
    static func scored(
        from origin: CGPoint, direction: CGVector, onScreen: [MapSnappedPick.Candidate],
        offScreen: () -> [MapSnappedPick.Candidate], reach: CGFloat, excluding focused: String?,
        seen: Set<String>, tuning: MapSnappedNavTuning, whole: Bool = true
    ) -> [Ranked] {
        let near = rankOnScreen(onScreen, from: origin, direction: direction, excluding: focused, tuning: tuning)
        if !whole, !near.isEmpty { return near }
        let within = offScreen().filter { hypot($0.centre.x - origin.x, $0.centre.y - origin.y) <= reach }
        let far = rankOffScreen(
            within, from: origin, direction: direction, excluding: focused, seen: seen, tuning: tuning
        )
        let shown = Set(near.map(\.candidate.id))
        return near + far.filter { !shown.contains($0.candidate.id) }
    }

    /// The faces on the screen within the fallback cone round `direction`:
    /// those the corridor meets first, by where it meets them (ties: the
    /// nearer centre, then the first met); then the others by distance.
    private static func rankOnScreen(
        _ candidates: [MapSnappedPick.Candidate], from origin: CGPoint, direction: CGVector,
        excluding focused: String?, tuning: MapSnappedNavTuning
    ) -> [Ranked] {
        let length = hypot(direction.dx, direction.dy)
        guard length > 0 else { return [] }
        let half = tuning.fallbackCone * .pi / 180
        var corridor: [(ranked: Ranked, index: Int)] = []
        var fallback: [(ranked: Ranked, index: Int)] = []
        for (index, candidate) in candidates.enumerated() where candidate.id != focused {
            guard let seen = bearing(of: candidate.aimCentre, from: origin, direction: direction, length: length),
                  seen.angle <= half else { continue }
            if let entry = MapSnappedCorridor.entry(
                of: candidate.aimFrame, from: origin, way: direction, halfWidth: tuning.corridorHalfWidth
            ) {
                let ranked = Ranked(
                    candidate: candidate, distance: seen.distance, angle: seen.angle, stage: .corridor, key: entry
                )
                corridor.append((ranked, index))
            } else {
                let ranked = Ranked(
                    candidate: candidate, distance: seen.distance, angle: seen.angle, stage: .fallback,
                    key: seen.distance
                )
                fallback.append((ranked, index))
            }
        }
        corridor.sort { lhs, rhs in
            (lhs.ranked.key, lhs.ranked.distance, lhs.index) < (rhs.ranked.key, rhs.ranked.distance, rhs.index)
        }
        fallback.sort { lhs, rhs in (lhs.ranked.key, lhs.index) < (rhs.ranked.key, rhs.index) }
        return corridor.map(\.ranked) + fallback.map(\.ranked)
    }

    /// The faces off the screen in the cones round `direction`, as before
    /// (#2924): within the aim cone the nearest first, then by
    /// `MapSnappedPick`'s score, the first cone's, then those only in the
    /// wider ones.
    private static func rankOffScreen(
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
                  let seen = bearing(of: candidate.centre, from: origin, direction: direction, length: length),
                  seen.angle <= tuning.aimCone * .pi / 180 else { return nil }
            return (candidate, seen.distance, seen.angle, index)
        }.sorted { ($0.distance, $0.index) < ($1.distance, $1.index) }
        for (candidate, distance, angle, _) in aimed {
            taken.insert(candidate.id)
            ranked.append(Ranked(
                candidate: candidate, distance: distance, angle: angle,
                stage: .offScreen(cone: tuning.aimCone, aimed: true), key: distance
            ))
        }
        for cone in tuning.cones {
            let half = cone * .pi / 180
            var scored: [(ranked: Ranked, index: Int)] = []
            for (index, candidate) in candidates.enumerated() where candidate.id != focused && !taken.contains(candidate.id) {
                guard let seen = bearing(of: candidate.centre, from: origin, direction: direction, length: length),
                      seen.angle <= half else { continue }
                let entry = Ranked(
                    candidate: candidate, distance: seen.distance, angle: seen.angle,
                    stage: .offScreen(cone: cone, aimed: false),
                    key: score(candidate.id, distance: seen.distance, angle: seen.angle)
                )
                scored.append((entry, index))
            }
            // Ties as `MapSnappedPick.next`: the first met.
            scored.sort { ($0.ranked.key, $0.index) < ($1.ranked.key, $1.index) }
            for entry in scored {
                taken.insert(entry.ranked.candidate.id)
                ranked.append(entry.ranked)
            }
        }
        return ranked
    }

    /// `point`'s distance from `origin` and its angle off `direction`
    /// (radians); nil on `origin` itself.
    private static func bearing(
        of point: CGPoint, from origin: CGPoint, direction: CGVector, length: CGFloat
    ) -> (distance: Double, angle: Double)? {
        let dx = Double(point.x - origin.x), dy = Double(point.y - origin.y)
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
        /// The heard face's satellites (#2982): the targets first.
        var satellites: MapSatellites?
    }

    /// What `swipe` aims at: nil under the scrub's start
    /// (`MapStepScrub.start`); else the release's own target — the first
    /// face that way — or none when it reaches farther.
    static func aim(_ swipe: Swipe, tuning: MapSnappedNavTuning = .standard) -> Aim? {
        guard hypot(swipe.translation.dx, swipe.translation.dy) >= MapStepScrub.start else { return nil }
        let direction = MapSwipeClassifier.stepDirection(forTranslation: swipe.translation)
        let target = first(
            from: swipe.origin, direction: direction, onScreen: swipe.onScreen, offScreen: swipe.offScreen,
            reach: swipe.reach, excluding: swipe.focused, seen: swipe.seen, tuning: tuning,
            satellites: swipe.satellites
        )
        let onScreen = target.map { target in swipe.onScreen.contains { $0.id == target.id } } ?? false
        var aim = Aim(target: target, direction: direction, onScreen: onScreen)
        aim.isEmptyWay = target == nil && swipe.satellites != nil
        return aim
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
