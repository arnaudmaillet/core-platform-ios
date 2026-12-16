import CoreGraphics
import Foundation

/// The three most popular posts in view, drawn as bigger discs graded by
/// rank (#2637, the owner's experiment; the packed faces' default since
/// #2645): the sizes, the pick and its give, in one place for the owner to
/// tune on the device.
///
/// - **The sizes**: ⚠️ ONE SINCE #2982 (the owner 2026-12-16: the top three
///   are no longer a size). The pick still ranks three — its first is the
///   heard face, placed first at the first top tier — but the map lays the
///   second and the third as any face (`MapFacesScene.placedTops`): bigger
///   means a satellite, a face a step reaches (`PlacementSatellites`). The
///   ranks' sizes below stay for the pick's count and the engine's tests.
/// - **The pick** reads the resting layout (no boost): the faces placed in
///   the free map (the map less the chrome, #2766), never a dot, by a SCORE
///   — a post's likes, faded by its age, times its centre factor
///   (`Weighting`), so the biggest disc leans to the middle rather than an
///   edge (the owner, 2026-12-06: "the centre should carry more visual
///   weight") and today's post can beat last week's hit (#2939). A member
///   holds its place, and its rank, unless beaten by `holdMargin`: the score
///   moves with the camera, and a small pan must not reshuffle the sizes.
/// - **Fair** (#2939, `PlacementTopThree+Fair`): one post per author, and
///   the third seat kept for a fresh or a friend's post in view.
/// - **The give**: a face joins only once its centre stands `joinInset`
///   inside the viewport; a member stays until its centre leaves the
///   viewport grown by `leaveOutset`. A small pan that brings a face to the
///   edge, or takes a member a little way toward it, changes nothing.
/// - **Apart**: a face standing on a more popular one's spot — closer than
///   the bigger disc's radius and half its own (`minimumGap`) — leaves its
///   place in the three to the next: its disc could not grow there, so it
///   would be pushed far off its post, or not drawn at all.
/// - **When**: at rest, `MapRestPick.settleDelay` after; while the map
///   moves or a finger is down (#2939, `MapFingerWatch`), the three keep
///   their sizes.
enum PlacementTopThree {
    /// The discs' diameters by rank, in points, the most popular first —
    /// against the 48 pt large face. The owner's starting values
    /// (2026-11-30), to be tuned on the device.
    static let diameters: [Double] = [88, 72, 60]
    /// How many posts are picked.
    static var count: Int { diameters.count }

    /// The top three's diameters when their post is a media (#2811, the
    /// owner 2026-12-09: the heard post a third of the screen's width, an
    /// Instagram grid tile): the first is the side of the square with the
    /// area of a 4:5 rectangle `screenWidth × share` wide (~150 pt on a
    /// 402 pt iPhone: 134 × 168). The first alone since #2982 (the owner
    /// 2026-12-16: the top three are no longer a size; ranks 2–3's 1.25 ×
    /// went): the heard face's. Pure.
    /// The heard media's tighter corner (#2811, the owner 2026-12-10:
    /// "réduire un peu le radius, garder l'effet ellipse") is its size's
    /// since #2949 (`MapFaceCornerRule`): every face past the classic one's
    /// side is a little less round, continuously.

    static func mediaDiameters(screenWidth: Double, share: Double = 1.0 / 3) -> [Double] {
        [screenWidth * share * (5.0 / 4).squareRoot()]
    }
    /// How far inside the viewport a face's centre must stand to join, in
    /// points.
    static let joinInset: CGFloat = 32
    /// How far past the viewport's edge a member's centre may stand before
    /// it leaves, in points.
    static let leaveOutset: CGFloat = 0

    /// The centre weighting and its hold (#2766), for the owner to tune on
    /// the device.
    struct Weighting: Sendable, Equatable {
        /// The central ellipse where a face counts in full: this share of
        /// the free map's half-width and half-height.
        var centreShare: Double
        /// The factor at the free map's edge (its inscribed ellipse) and
        /// past it: a face there needs 1/floor the likes of a central one.
        var edgeFloor: Double
        /// How much more a newcomer must score than a member to take its
        /// place, or a member than another to take its rank.
        var holdMargin: Double

        /// What ships: half the free map, a floor of 0.4 (2.5× the likes),
        /// a 20% hold.
        static let shipped = Weighting(centreShare: 0.5, edgeFloor: 0.4, holdMargin: 0.2)
        /// Popularity alone and no hold: the pick before #2766.
        static let flat = Weighting(centreShare: 1, edgeFloor: 1, holdMargin: 0)
    }

    /// The centre factor at `point` in `freeMap`: 1 inside the central
    /// ellipse, easing (smoothstep, no step) to `edgeFloor` at the free
    /// map's inscribed ellipse, the floor past it.
    static func centreFactor(at point: CGPoint, in freeMap: CGRect, weighting: Weighting = .shipped) -> Double {
        guard freeMap.width > 0, freeMap.height > 0 else { return weighting.edgeFloor }
        let across = Double((point.x - freeMap.midX) / (freeMap.width / 2))
        let down = Double((point.y - freeMap.midY) / (freeMap.height / 2))
        let reach = (across * across + down * down).squareRoot()
        let span = max(1 - weighting.centreShare, 1e-9)
        let t = min(max((reach - weighting.centreShare) / span, 0), 1)
        let eased = t * t * (3 - 2 * t)
        return 1 - (1 - weighting.edgeFloor) * eased
    }

    /// `candidate`'s score in `freeMap` (#2939): its likes, faded by its age
    /// (`fade(age:)`), times its centre factor.
    static func score(of candidate: Candidate, in freeMap: CGRect, weighting: Weighting = .shipped) -> Double {
        likes(of: candidate) * fade(age: candidate.facts.age)
            * centreFactor(at: candidate.centre, in: freeMap, weighting: weighting)
    }

    /// A face the pick may take: placed as a face in the resting layout,
    /// with its picture, where it stands on screen.
    struct Candidate: Sendable, Equatable {
        let id: String
        /// A likes-ranked face's score is its likes (`likes(of:)`).
        let priority: PlacementPriority
        /// Its resting slot's centre, in the viewport's space.
        let centre: CGPoint
        /// Its author, its age and whether a friend posted it (#2939).
        var facts = Facts()
        /// Its tier in the resting layout: how large its face is there.
        var tier: PlacementTier = .large
    }

    /// The ids picked, by rank (the best first): the `count` best
    /// candidates in `viewport` (the free map) by score (`score(of:in:)`) —
    /// a member of `current` kept within the leave band and holding its
    /// place and rank unless beaten by the hold margin, a newcomer taken only
    /// past the join inset, one post per author, the third seat kept for a
    /// fresh or a friend's post (`seated`). The posts `heard` in the last
    /// two visits (#2938, by id, with when) come after every other in view,
    /// the least recently heard first. Pure.
    static func pick(
        _ candidates: [Candidate], viewport: CGRect, current: [String], config: PlacementConfig = .default,
        weighting: Weighting = .shipped, heard: [String: Date] = [:]
    ) -> [String] {
        guard viewport.width > 0, viewport.height > 0 else { return [] }
        let ranking = Ranking(candidates, viewport: viewport, current: current, weighting: weighting, heard: heard)
        var picked: [Candidate] = []
        for candidate in ranking.order where picked.count < count && admits(candidate, after: picked, config: config) {
            picked.append(candidate)
        }
        // Members keep their ranks among themselves unless beaten by the
        // margin (88 ↔ 72 follows the same hold) — where the gaps allow it.
        let holding = holdingRanks(
            picked, current: current, scores: ranking.scores, margin: weighting.holdMargin, heard: heard
        )
        let holdingIsClear = holding.indices.allSatisfy { isClear(holding[$0], of: Array(holding[..<$0]), config: config) }
        if holding.map(\.id) != picked.map(\.id), holdingIsClear {
            picked = holding
        }
        return seated(picked, ranking: ranking.order, config: config).map(\.id)
    }

    /// The standing candidates in `viewport`, best first, and their scores:
    /// a member of `current` within the leave band, held by the margin; a
    /// newcomer past the join inset. A post `heard` in the last two visits
    /// (#2938) after every other, the least recently heard first.
    struct Ranking {
        let order: [Candidate]
        let scores: [String: Double]

        init(
            _ candidates: [Candidate], viewport: CGRect, current: [String], weighting: Weighting,
            heard: [String: Date] = [:]
        ) {
            let keep = viewport.insetBy(dx: -leaveOutset, dy: -leaveOutset)
            let join = viewport.insetBy(dx: joinInset, dy: joinInset)
            let members = Set(current)
            let standing = candidates.filter { candidate in
                members.contains(candidate.id) ? keep.contains(candidate.centre) : join.contains(candidate.centre)
            }
            let scores = Dictionary(
                standing.map { ($0.id, score(of: $0, in: viewport, weighting: weighting)) }, uniquingKeysWith: max
            )
            let factors = Dictionary(
                standing.map { ($0.id, centreFactor(at: $0.centre, in: viewport, weighting: weighting)) },
                uniquingKeysWith: max
            )
            // A member's score, held by the margin against a newcomer.
            func held(_ candidate: Candidate) -> Double {
                let value = scores[candidate.id] ?? 0
                return members.contains(candidate.id) ? value * (1 + weighting.holdMargin) : value
            }
            order = standing.sorted { lhs, rhs in
                let leftHeard = heard[lhs.id], rightHeard = heard[rhs.id]
                if (leftHeard == nil) != (rightHeard == nil) { return leftHeard == nil }
                if let leftHeard, let rightHeard, leftHeard != rightHeard { return leftHeard < rightHeard }
                let left = held(lhs), right = held(rhs)
                if left != right { return left > right }
                // Equal scores: a member keeps its place — a fresh post with
                // no like yet holds at 0, where the margin holds nothing.
                let leftIsMember = members.contains(lhs.id), rightIsMember = members.contains(rhs.id)
                if leftIsMember != rightIsMember { return leftIsMember }
                // Equal scores: the more popular, then the more central.
                let leftLikes = likes(of: lhs), rightLikes = likes(of: rhs)
                if leftLikes != rightLikes { return leftLikes > rightLikes }
                let leftFactor = factors[lhs.id] ?? 0, rightFactor = factors[rhs.id] ?? 0
                if leftFactor != rightFactor { return leftFactor > rightFactor }
                return lhs.id < rhs.id
            }
            self.scores = scores
        }
    }

    /// The three led by `lead` (the owner 2026-12-09: a sound always
    /// plays from the largest face): `lead` first, then `ranked`'s others
    /// clear of it and of another author than those before them, `count`
    /// at most. No lead: `ranked` as it is. Pure.
    static func led(
        by lead: String?, _ ranked: [String], candidates: [Candidate], config: PlacementConfig = .default
    ) -> [String] {
        guard let lead, ranked.first != lead, let leader = candidates.first(where: { $0.id == lead }) else {
            return ranked
        }
        var picked = [leader]
        for id in ranked where id != lead && picked.count < count {
            guard let candidate = candidates.first(where: { $0.id == id }),
                  admits(candidate, after: picked, config: config) else { continue }
            picked.append(candidate)
        }
        return picked.map(\.id)
    }

    /// Each candidate's score and centre factor in `freeMap`, for the run's
    /// lines (`-map-top-three-run`).
    static func scoring(
        _ candidates: [Candidate], in freeMap: CGRect, weighting: Weighting = .shipped
    ) -> [String: (score: Double, factor: Double)] {
        Dictionary(candidates.map { candidate in
            (candidate.id, (score(of: candidate, in: freeMap, weighting: weighting),
                            centreFactor(at: candidate.centre, in: freeMap, weighting: weighting)))
        }, uniquingKeysWith: { first, _ in first })
    }

    /// Whether `candidate` stands clear of every disc above it, at the rank
    /// it would take after `above`.
    static func isClear(_ candidate: Candidate, of above: [Candidate], config: PlacementConfig) -> Bool {
        let rank = above.count
        return above.enumerated().allSatisfy { index, other in
            distance(other.centre, candidate.centre) >= minimumGap(above: index, below: rank, config: config)
        }
    }

    /// `picked` with its members back in their `current` order wherever the
    /// one now ahead does not beat the other by `margin` — never a post
    /// `heard` in the last two visits back over one that was not (#2938).
    private static func holdingRanks(
        _ picked: [Candidate], current: [String], scores: [String: Double], margin: Double, heard: [String: Date]
    ) -> [Candidate] {
        guard margin > 0 else { return picked }
        var order = picked
        for _ in 0..<order.count {
            var swapped = false
            for index in 0..<max(0, order.count - 1) {
                let ahead = order[index], behind = order[index + 1]
                guard (heard[ahead.id] == nil) == (heard[behind.id] == nil),
                      let aheadWas = current.firstIndex(of: ahead.id),
                      let behindWas = current.firstIndex(of: behind.id), behindWas < aheadWas else { continue }
                let aheadScore = scores[ahead.id] ?? 0, behindScore = scores[behind.id] ?? 0
                guard aheadScore <= behindScore * (1 + margin) else { continue }
                order.swapAt(index, index + 1)
                swapped = true
            }
            if !swapped { break }
        }
        return order
    }

    /// How far apart the discs of ranks `above` and `below` (0 the most
    /// popular) must stand, centre to centre, in points: the bigger one's
    /// radius and half the smaller's. Closer, the smaller cannot be nudged
    /// clear within its reach (`PlacementPass`).
    static func minimumGap(above: Int, below: Int, config: PlacementConfig = .default) -> CGFloat {
        guard let bigger = tier(rank: above), let smaller = tier(rank: below) else { return 0 }
        return CGFloat(config.radius(of: bigger) + config.radius(of: smaller) / 2)
    }

    private static func distance(_ lhs: CGPoint, _ rhs: CGPoint) -> CGFloat {
        hypot(lhs.x - rhs.x, lhs.y - rhs.y)
    }

    /// The tier `rank` takes (0 the most popular); nil past the three.
    static func tier(rank: Int) -> PlacementTier? {
        rank >= 0 && rank < PlacementTier.tops.count && rank < count ? PlacementTier.tops[rank] : nil
    }
}
