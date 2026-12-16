import CoreLocation
import CoreModels
import Foundation

/// A new window every visit (#2938, the map review's N7, ranked first
/// against "repetition"): two clocks, as in a calm shop with a fast rotation
/// — within a visit nothing reshuffles unless the viewer acts; between
/// visits, the opening changes. What the viewer has already seen steps back
/// instead of vanishing, so the map still feels familiar.
///
/// Everything here is decided ONCE, at the visit's opening, from the visits
/// before (`MapVisits`): nothing of it moves anything during the visit.
///
/// - **The heard post** is never one heard in the last two visits; if every
///   candidate was, the least recently heard (`recentlyHeard`, read by
///   `PlacementTopThree.pick`'s `heard`).
/// - **The top three** skip those posts while others are in view.
/// - **Faces seen at the previous visit** step down one tier (`ceiling`):
///   never hidden, never a dot for that alone; their size comes back when
///   something new happens to them — a new like wave.
/// - **Age shows by size** outside the three: today full size, 1–3 days one
///   tier smaller, older two (`ageTier`).
/// - **After `ownAreaAfter` away**, the map opens on the viewer's own area
///   at neighbourhood zoom; under it, where it was left (`region`).
/// Pure.
struct MapVisitOpening: Equatable {
    /// When the visit opened: the clock every age is read at.
    let openedAt: Date
    /// The posts heard in the last two visits (≥ `heardSeconds` as the
    /// heard post, muted or not, or opened), each with when it was last
    /// heard.
    let recentlyHeard: [PostID: Date]
    /// The faces on screen at the previous visit, with their likes then.
    let seenLastVisit: [PostID: Int64]
    /// How long the viewer was away: from the previous visit's last moment
    /// on the map to this opening. Nil: the first visit.
    var away: TimeInterval?
    /// Where the map was left at the previous visit.
    let leftRegion: MapRegion?

    /// The visits whose heard posts the opening keeps out.
    static let rememberedVisits = 2
    /// The seconds a post is heard for to count as heard.
    static let heardSeconds: TimeInterval = 3
    /// Away this long or more: the map opens on the viewer's own area.
    static let ownAreaAfter: TimeInterval = 6 * 3600
    /// Back after this long away, the app still running: a new visit. A
    /// launch always is one. Analytics' usual session timeout (30 min): a
    /// glance at a message and back is the same visit.
    static let newVisitAfter: TimeInterval = 30 * 60
    /// A like wave: the likes grew by this share of what they were at the
    /// previous visit, and by `likeWaveMinimum` at least.
    static let likeWaveShare = 0.2
    static let likeWaveMinimum: Int64 = 10
    /// The age tiers' bounds: a post younger than `today` is full size;
    /// younger than `recent`, one tier smaller; older, two.
    static let today: TimeInterval = 24 * 3600
    static let recent: TimeInterval = 3 * 24 * 3600

    /// Whether a return to the map after `away` (nil: no visit known)
    /// starts a new visit: `newVisitAfter` or more.
    static func startsNewVisit(away: TimeInterval?) -> Bool {
        guard let away else { return true }
        return away >= newVisitAfter
    }

    /// Whether the map opens on the viewer's own area: away
    /// `ownAreaAfter` or more.
    var opensOnOwnArea: Bool { (away ?? 0) >= Self.ownAreaAfter }

    /// Where the map opens: after `ownAreaAfter` away, the viewer's own
    /// area — `here` (their place, location allowed and known), else where
    /// the map was left — at neighbourhood zoom (`neighbourhood`'s span);
    /// under it, where it was left. Nil: nothing to go by (the first visit),
    /// the screen's own default.
    func region(here: CLLocationCoordinate2D?, neighbourhood: MapSpan) -> MapRegion? {
        guard opensOnOwnArea else { return leftRegion }
        guard let centre = here ?? leftRegion?.center else { return nil }
        return MapRegion(center: centre, span: neighbourhood)
    }

    /// Whether showing `target` from `current` is a move at all: its centre
    /// a twentieth of the view's width away or more, or its width a tenth
    /// larger or smaller. Widths, not heights: a region is fitted to the
    /// screen by its width, and the map's own region is the screen's
    /// shape. A move to where the map already is only holds the faces.
    static func moves(from current: MapRegion, to target: MapRegion) -> Bool {
        let width = max(current.span.longitudeDelta, 1e-9)
        let across = abs(target.center.longitude - current.center.longitude) / width
        let down = abs(target.center.latitude - current.center.latitude) / width
        let ratio = target.span.longitudeDelta / width
        return max(across, down) >= 0.05 || abs(ratio - 1) >= 0.1
    }

    /// The tier a post's age allows (#2938): posted under `today`, the
    /// large face; under `recent`, the medium; older, the small. Unknown, or
    /// ahead of the clock: full size. Never hidden for age alone.
    static func ageTier(age: TimeInterval?) -> PlacementTier {
        guard let age, age >= today else { return .large }
        return age < recent ? .medium : .small
    }

    /// Whether `post`'s face steps down this visit: seen at the previous
    /// one, and nothing new since — no like wave over the likes it had then
    /// (`likes` now).
    func stepsDown(_ post: PostID, likes: Int64) -> Bool {
        guard let before = seenLastVisit[post] else { return false }
        return !Self.isLikeWave(from: before, to: likes)
    }

    /// Whether the likes went from `before` to `now` in a wave: up by
    /// `likeWaveShare` of `before`, and by `likeWaveMinimum` at least.
    static func isLikeWave(from before: Int64, to now: Int64) -> Bool {
        let share = Int64((Double(max(before, 0)) * likeWaveShare).rounded(.up))
        return now - before >= max(likeWaveMinimum, share)
    }

    /// The largest tier `post`'s face may take this visit, outside the top
    /// three: its age's (`ageTier`), a tier smaller again when it steps
    /// down (`stepsDown`) — never smaller than the small face: a dot only
    /// where it does not fit.
    func ceiling(for post: PostID, publishedAt: Date?, likes: Int64) -> PlacementTier {
        let aged = Self.ageTier(age: publishedAt.map { openedAt.timeIntervalSince($0) })
        guard stepsDown(post, likes: likes) else { return aged }
        return min(aged.demoted ?? .small, .small)
    }
}

/// A face's largest tier this visit (`MapVisitOpening.ceiling`), and whether
/// it waits as a dot for its post's age (`MapVisitAgeWait`).
struct MapFaceCeiling: Equatable {
    var tier: PlacementTier
    var awaitsAge = false
}

/// A face waits for its post's age before it first shows (#2938): the age
/// decides its size, and a face on screen never resizes for it. The dates
/// come with the posts' authors (`MapPostAuthors`), a moment after the pins
/// — at an install's first visit, after the faces would have shown at full
/// size, so that visit alone skipped the rule. A face waits as a dot, as it
/// does for its picture, at most `limit`: past it, the date the map learned
/// at an earlier visit, else full size. Pure, on the caller's clock.
struct MapVisitAgeWait {
    /// The longest a face waits for its age.
    static let limit: TimeInterval = 1.5
    /// When each post first waited.
    private var since: [PostID: TimeInterval] = [:]

    /// Whether `post`'s face waits at `now`: its author not `known` yet,
    /// and first asked under `limit` ago.
    mutating func waits(_ post: PostID, known: Bool, now: TimeInterval) -> Bool {
        guard !known else {
            since[post] = nil
            return false
        }
        let start = since[post] ?? now
        since[post] = start
        return now - start < Self.limit
    }

    /// When the next wait runs out, after `now`; nil, none.
    func nextEnd(after now: TimeInterval) -> TimeInterval? {
        since.values.map { $0 + Self.limit }.filter { $0 > now }.min()
    }
}
