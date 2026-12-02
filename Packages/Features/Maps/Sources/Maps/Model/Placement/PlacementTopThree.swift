import CoreGraphics
import Foundation

/// The three most popular posts in view, drawn as bigger discs graded by
/// rank (#2637, the owner's experiment; the packed faces' default since
/// #2645): the sizes, the pick and its give, in one place for the owner to
/// tune on the device.
///
/// - **The sizes** are three placement tiers above the large face
///   (`PlacementTier.tops`): the engine places the three first, at their
///   rank's size, and the neighbours make room (`PlacementPass`).
/// - **The pick** reads the resting layout (no boost): the faces placed in
///   the viewport, never a dot, ranked by the priority the placement already
///   orders by (`PlacementIndex.ranksAbove`: class, then likes, then id).
/// - **The give**: a face joins only once its centre stands `joinInset`
///   inside the viewport; a member stays until its centre leaves the
///   viewport grown by `leaveOutset`. A small pan that brings a face to the
///   edge, or takes a member a little way toward it, changes nothing.
/// - **Apart**: a face standing on a more popular one's spot — closer than
///   the bigger disc's radius and half its own (`minimumGap`) — leaves its
///   place in the three to the next: its disc could not grow there, so it
///   would be pushed far off its post, or not drawn at all.
/// - **When**: at rest, `MapCentrePick.settleDelay` after (the featured
///   pick's moment); while the map moves, the three keep their sizes.
enum PlacementTopThree {
    /// The discs' diameters by rank, in points, the most popular first —
    /// against the 48 pt large face. The owner's starting values
    /// (2026-11-30), to be tuned on the device.
    static let diameters: [Double] = [88, 72, 60]
    /// How many posts are picked.
    static var count: Int { diameters.count }
    /// How far inside the viewport a face's centre must stand to join, in
    /// points.
    static let joinInset: CGFloat = 32
    /// How far past the viewport's edge a member's centre may stand before
    /// it leaves, in points.
    static let leaveOutset: CGFloat = 0

    /// A face the pick may take: placed as a face in the resting layout,
    /// with its picture, where it stands on screen.
    struct Candidate: Sendable, Equatable {
        let id: String
        let priority: PlacementPriority
        /// Its resting slot's centre, in the viewport's space.
        let centre: CGPoint
    }

    /// The ids picked, by rank (the most popular first): the `count`
    /// highest-ranked candidates in `viewport`, a member of `current` kept
    /// within the leave band, a newcomer taken only past the join inset.
    /// Pure.
    static func pick(
        _ candidates: [Candidate], viewport: CGRect, current: [String], config: PlacementConfig = .default
    ) -> [String] {
        guard viewport.width > 0, viewport.height > 0 else { return [] }
        let keep = viewport.insetBy(dx: -leaveOutset, dy: -leaveOutset)
        let join = viewport.insetBy(dx: joinInset, dy: joinInset)
        let members = Set(current)
        let standing = candidates.filter { candidate in
            members.contains(candidate.id) ? keep.contains(candidate.centre) : join.contains(candidate.centre)
        }
        let ranked = standing.sorted {
            PlacementIndex.ranksAbove($0.priority, $0.id, $1.priority, $1.id)
        }
        var picked: [Candidate] = []
        for candidate in ranked where picked.count < count {
            let rank = picked.count
            let clear = picked.enumerated().allSatisfy { above, other in
                distance(other.centre, candidate.centre) >= minimumGap(above: above, below: rank, config: config)
            }
            if clear { picked.append(candidate) }
        }
        return picked.map(\.id)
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
