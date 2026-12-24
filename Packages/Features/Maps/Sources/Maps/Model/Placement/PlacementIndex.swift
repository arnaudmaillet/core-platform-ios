import Foundation

/// How much a marker matters: its class first, then its score within the
/// class (higher first). Ties break on the marker's identity
/// (`PlacementIndex`), so the order never depends on the input's.
struct PlacementPriority: Sendable, Equatable {
    let rank: PlacementClass
    /// Higher places first within `rank`. A NaN reads as the lowest score.
    let score: Double

    init(rank: PlacementClass, score: Double = 0) {
        self.rank = rank
        self.score = score.isNaN ? -.infinity : score
    }

    /// The least score of a post that takes a seat of its city's ring at once,
    /// whatever stands there: a clear step above every ordinary marker, whose
    /// key stops at 1,999,999 (`MapboxMarkerFeature.sortKey`).
    ///
    /// ⚠️ For the posts the viewer has just published (#3108): their sort key
    /// starts here (`justPublishedRank`), the newest the highest. No key gets
    /// this far before that change is in.
    static let takesSeatScore = 2_000_000.0

    var takesSeat: Bool { rank == .rest && score >= Self.takesSeatScore }

    /// How long a post counts as recent: two days.
    static let recentWindowMs: Int64 = 48 * 60 * 60 * 1000

    /// The priority the map's inputs give: a friend's post, then a post
    /// published within `recentWindowMs` of `nowMs`, then the rest.
    /// Friends and recent posts rank by recency, the rest by likes.
    ///
    /// The inputs are the client's: friendship from the session's social
    /// graph against the post's author, recency from the post's publication
    /// time. Today's `RadarPin` carries neither (see the PR's backend check),
    /// so until it does a pin is `rest`, ranked by its likes.
    static func of(
        isFriend: Bool, publishedAtMs: Int64?, likeCount: Int64,
        nowMs: Int64, recentWindowMs: Int64 = recentWindowMs
    ) -> PlacementPriority {
        if isFriend { return PlacementPriority(rank: .friend, score: Double(publishedAtMs ?? 0)) }
        if let publishedAtMs, nowMs - publishedAtMs <= recentWindowMs {
            return PlacementPriority(rank: .recent, score: Double(publishedAtMs))
        }
        return PlacementPriority(rank: .rest, score: Double(likeCount))
    }
}

/// One marker the engine may place: a stable identity, where it stands on
/// the Web Mercator world, and how much it matters.
struct PlacementCandidate: Sendable, Equatable {
    /// Stable across fetches and launches: a post's id, or a person's
    /// prefixed with their kind. The engine keys its hysteresis on it.
    let id: String
    let anchor: MapPoint
    let priority: PlacementPriority
    /// Its face's outline (#2648): a media face's rounded square collides as
    /// a square. A circle by default; a dot is always one.
    var shape: PlacementShape = .circle
    /// The city or country it is drawn with (#3161): its anchor is then that
    /// place's point, as every other's of the place. Nil: on its own.
    var place: String?
    /// Who published it, once known: a ring shows one post an author.
    var author: String?
}

/// The markers in priority order, with the KD-tree over their anchors.
/// Rebuilt off the main thread when the data changes
/// (`PlacementOffMain.index(_:)`); a pass then only reads it.
struct PlacementIndex: Sendable {
    /// Every candidate, highest priority first: a candidate's position here
    /// (its slot) IS its rank, so a pass orders by sorting integers.
    let candidates: [PlacementCandidate]
    /// Each place's posts, by slot, the best first (#3161).
    let members: [String: [Int]]
    private let tree: PlacementKDTree
    private let slotByID: [String: Int]

    static let empty = PlacementIndex([])

    /// Sorts `candidates` by priority (class, then score descending, then id
    /// ascending) and indexes them. A repeated id keeps its highest-priority
    /// entry.
    init(_ candidates: [PlacementCandidate]) {
        let sorted = candidates.sorted(by: Self.ranksAbove)
        var unique: [PlacementCandidate] = []
        unique.reserveCapacity(sorted.count)
        var slotByID: [String: Int] = [:]
        slotByID.reserveCapacity(sorted.count)
        for candidate in sorted where slotByID[candidate.id] == nil {
            slotByID[candidate.id] = unique.count
            unique.append(candidate)
        }
        self.candidates = unique
        var members: [String: [Int]] = [:]
        for (slot, candidate) in unique.enumerated() {
            if let place = candidate.place { members[place, default: []].append(slot) }
        }
        self.members = members
        self.slotByID = slotByID
        tree = PlacementKDTree(points: unique.map(\.anchor))
    }

    /// The slot of the candidate called `id`, nil when it is not indexed.
    func slot(of id: String) -> Int? { slotByID[id] }

    /// The slots of the candidates standing in `region`, highest priority
    /// first.
    func slots(in region: MapRect) -> [Int] {
        tree.items(in: region).map { Int($0) }.sorted()
    }

    /// The total order: class, then score (higher first), then identity.
    static func ranksAbove(_ lhs: PlacementCandidate, _ rhs: PlacementCandidate) -> Bool {
        ranksAbove(lhs.priority, lhs.id, rhs.priority, rhs.id)
    }

    /// The same order on a priority and an id (`PlacementTopThree`).
    static func ranksAbove(
        _ lhs: PlacementPriority, _ lhsID: String, _ rhs: PlacementPriority, _ rhsID: String
    ) -> Bool {
        if lhs.rank != rhs.rank { return lhs.rank < rhs.rank }
        if lhs.score != rhs.score { return lhs.score > rhs.score }
        return lhsID < rhsID
    }
}
