import CoreModels
import Foundation

/// "Next" in a post opened from the map (#2926, `-map-mvp`): the order the
/// reader pages through, widening ring by ring around the opened post. Pure:
/// the screen fetches each ring's posts (`MapsViewModel.pins(in:)`, the tiles
/// the map loads, #2758) and hands them in.
///
/// - **First** the opened post and the ones its face hides (#2794): the
///   aimed tap wins over every rule below.
/// - **Then the ring around it** (ring 0: the visible map plus half a
///   screen, `area(around:)`), unseen first, then by the map's ranking (its
///   likes, #2766).
/// - **Then the next ring**, and the next (`box(ring:around:)`): never more
///   than one ring at a time. It moves on EARLY (the marginal value
///   theorem): when the ring's last 3 posts each scored under 60 % of the
///   session's average, or its last 2 were already seen.
/// - **Variety**: never one author twice within 5 posts; never a post
///   watched in the last day; at most two of a kind in a row (soft: it gives
///   way when nothing else is left in the ring).
/// - **13–17** (`Limits.minor`): at most 2 rings past the first, never out
///   of the opened post's city; then it ends.
///
/// One kind of page per reader (#1421): opened on a media post, media posts;
/// on a text post, text posts — the feed drops the other kind anyway
/// (`SnapFeedKindScope`).
struct MapReaderTrail {
    /// One post the trail may take.
    struct Candidate: Equatable {
        let id: PostID
        /// Its author, when known (`MapPostAuthors`): two posts with no known
        /// author are never taken for the same author.
        let author: ProfileID?
        let kind: MapPin.Kind
        /// Its rank on the map (its likes).
        let score: Double
        /// Never seen on the map or in a reader (`MapSeenPosts`).
        let isUnseen: Bool
        /// Watched in a reader in the last day: never taken again.
        let watchedRecently: Bool
        /// Where it stands, on the flat map.
        let point: MapPoint
        /// Its city, when known (`MapPin.place`): a minor's trail keeps to the
        /// opened post's.
        let city: String?

        var isText: Bool { kind == .text }
    }

    /// How far a trail may go.
    struct Limits: Equatable {
        /// The last ring it opens (0: the area around the opened post).
        let lastRing: Int
        /// Whether it keeps to the opened post's city.
        let keepsToCity: Bool

        /// Adults: on and on, ring by ring, until the rings cover the world.
        static let adult = Limits(lastRing: 16, keepsToCity: false)
        /// 13–17: finite — two rings past the first, the same city (#2926).
        static let minor = Limits(lastRing: 2, keepsToCity: true)
    }

    /// Never the same author within this many posts.
    static let authorSpan = 5
    /// The most posts of one kind in a row (soft).
    static let sameKindRun = 2
    /// A post scoring under this share of the session's average is weak…
    static let weakShare = 0.6
    /// …and this many weak in a row leave the ring.
    static let weakRun = 3
    /// This many already seen in a row leave the ring.
    static let seenRun = 2

    let opened: Candidate
    let limits: Limits
    /// Ring 0's area: the visible map plus half a screen.
    let start: MapRect
    /// Every post served, in order: the opened one first.
    private(set) var served: [Candidate]
    /// The ring being served.
    private(set) var ring = 0
    /// The ring's posts not served yet, ranked.
    private var queue: [Candidate] = []
    /// The posts the ring has served.
    private var servedInRing: [Candidate] = []
    /// Every post served or queued: none comes twice.
    private var known: Set<PostID>

    init(opened: Candidate, hidden: [Candidate], around: [Candidate], start: MapRect, limits: Limits) {
        self.opened = opened
        self.limits = limits
        self.start = start
        // The aimed tap: the face's post, then the ones it hides (#2794).
        var first = [opened]
        var known: Set<PostID> = [opened.id]
        for post in hidden where post.isText == opened.isText && known.insert(post.id).inserted {
            first.append(post)
        }
        served = first
        self.known = known
        queue = admitted(around, ring: 0)
    }

    /// Whether another ring may open.
    var canWiden: Bool { ring < limits.lastRing }

    /// The next posts, at most `count`: from the ring being served; empty when
    /// it ran dry or was left early — then the screen opens the next ring
    /// (`widen(with:)`) while `canWiden`, and the trail ends when it cannot.
    mutating func next(count: Int) -> [PostID] {
        var taken: [PostID] = []
        while taken.count < count, !leavesRingEarly, let index = pick() {
            let post = queue.remove(at: index)
            served.append(post)
            servedInRing.append(post)
            taken.append(post.id)
        }
        if leavesRingEarly { queue.removeAll() }
        return taken
    }

    /// The next ring opens on `posts`: those in its band (inside its box,
    /// outside the last ring's), not served yet, by the rules.
    mutating func widen(with posts: [Candidate]) {
        guard canWiden else { return }
        ring += 1
        servedInRing = []
        queue = admitted(posts, ring: ring)
    }

    // MARK: - The rings

    /// The part of the world ring 0 is drawn from: the visible map plus half a
    /// screen — a quarter of its size on each side.
    static func area(around visible: MapRect) -> MapRect {
        let dx = visible.width / 4, dy = visible.height / 4
        return MapRect(x: visible.minX - dx, y: visible.minY - dy, width: visible.width + 2 * dx,
                       height: visible.height + 2 * dy)
    }

    /// How many times ring `ring`'s box is ring 0's on each side: 1, 3, 5, 7
    /// (the city, a ring of tiles at a time), then doubling — past the city,
    /// each further ring is a new city.
    static func scale(ring: Int) -> Double {
        ring <= 3 ? Double(2 * ring + 1) : 7 * pow(2, Double(ring - 3))
    }

    /// Ring `ring`'s box: `start` grown about its centre.
    static func box(ring: Int, around start: MapRect) -> MapRect {
        let scale = scale(ring: ring)
        let width = start.width * scale, height = start.height * scale
        return MapRect(x: start.midX - width / 2, y: start.midY - height / 2, width: width, height: height)
    }

    /// `posts` a ring may take: its band, the opened post's kind of page, none
    /// watched in the last day, none served or queued, and for a minor none
    /// from another city. Ranked: unseen first, then the score.
    private mutating func admitted(_ posts: [Candidate], ring: Int) -> [Candidate] {
        let outer = Self.box(ring: ring, around: start)
        let inner = ring > 0 ? Self.box(ring: ring - 1, around: start) : nil
        var kept: [Candidate] = []
        for post in posts where outer.contains(post.point) && !(inner?.contains(post.point) ?? false) {
            guard post.isText == opened.isText, !post.watchedRecently, !leavesCity(post),
                  known.insert(post.id).inserted else { continue }
            kept.append(post)
        }
        return kept.sorted { lhs, rhs in
            if lhs.isUnseen != rhs.isUnseen { return lhs.isUnseen }
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.id.rawValue < rhs.id.rawValue
        }
    }

    private func leavesCity(_ post: Candidate) -> Bool {
        guard limits.keepsToCity, let city = post.city, let home = opened.city else { return false }
        return city != home
    }

    // MARK: - Picking

    /// The first queued post that keeps the variety rules after the ones
    /// served; the kind rule gives way when nothing else fits. Never the
    /// author rule.
    private func pick() -> Int? {
        queue.firstIndex { fits($0, kinds: true) } ?? queue.firstIndex { fits($0, kinds: false) }
    }

    /// Whether `post` may come next: no author of the last `authorSpan - 1`
    /// posts, and (`kinds`) not a third of a kind in a row.
    func fits(_ post: Candidate, kinds: Bool) -> Bool {
        if let author = post.author, served.suffix(Self.authorSpan - 1).contains(where: { $0.author == author }) {
            return false
        }
        guard kinds else { return true }
        let run = served.suffix(Self.sameKindRun)
        return !(run.count == Self.sameKindRun && run.allSatisfy { $0.kind == post.kind })
    }

    /// The session's average score: every post served.
    var averageScore: Double {
        served.isEmpty ? 0 : served.map(\.score).reduce(0, +) / Double(served.count)
    }

    /// Whether the ring has run dry early: its last `weakRun` posts each
    /// under `weakShare` of the session's average, or its last `seenRun`
    /// seen already.
    var leavesRingEarly: Bool {
        let average = averageScore
        let weak = servedInRing.suffix(Self.weakRun)
        if average > 0, weak.count == Self.weakRun, weak.allSatisfy({ $0.score < Self.weakShare * average }) {
            return true
        }
        let seen = servedInRing.suffix(Self.seenRun)
        return seen.count == Self.seenRun && seen.allSatisfy { !$0.isUnseen }
    }
}
