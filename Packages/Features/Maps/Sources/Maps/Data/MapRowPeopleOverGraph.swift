import CoreModels
import Foundation

/// The row's people until backend#1000 (#2712): the follow graph read on the
/// device and paged here, in the row's order (`MapRowOrder`).
///
/// - **The first page** reads the whole graph as ids (`followGraph`, no
///   profile read), each person's latest post on the map
///   (`MapAuthorPostLocating`, the mock's until backend#999), orders them —
///   friends, then everyone else followed, each most recently active first,
///   the graph's order on a tie — and keeps that order as the SNAPSHOT the
///   next pages are cut from, so a page never repeats or skips anyone even
///   when the graph changes meanwhile (a follow made since reaches the row
///   through `FollowGraphEvents`, not the pages).
/// - **Each page** hydrates only its own people (`profiles(for:)`).
/// - **No follow dates**: the wire carries none, so nobody is a recent
///   follow from here; the row seats the follows it hears this session
///   (`MapRowRoster.heardFollows`). backend#1000 is asked for them.
///
/// On the mock this is the mock's graph; on the fleet the graph resolves
/// empty until the Maps feature resolves the viewer's id (see
/// `MapFavoritesRepository`), and the row shows the favourites.
public actor MapRowPeopleOverGraph: MapRowPeopleSource {
    private struct Entry {
        let id: ProfileID
        let isFriend: Bool
        let lastActive: Date?
    }

    private let graph: any MapFavoritesProviding
    private let activity: any MapAuthorPostLocating
    private let now: @Sendable () -> Date
    /// The order the first page cut, and its graph: the next pages' source.
    private var snapshot: [Entry] = []
    private var followers: Set<ProfileID> = []
    private var following: Set<ProfileID> = []
    /// Bumped by every first page: a cursor of an older snapshot is refused.
    private var generation = 0

    public init(
        graph: any MapFavoritesProviding,
        activity: any MapAuthorPostLocating,
        now: @escaping @Sendable () -> Date = Date.init
    ) {
        self.graph = graph
        self.activity = activity
        self.now = now
    }

    public func page(after cursor: String?, limit: Int) async -> MapRowPeoplePage? {
        let start: Int
        if let cursor {
            guard let offset = Self.offset(of: cursor, generation: generation) else { return nil }
            start = offset
        } else {
            guard await readSnapshot() else { return nil }
            start = 0
        }
        let end = min(start + max(limit, 1), snapshot.count)
        guard start <= end else { return MapRowPeoplePage(people: [], next: nil) }
        let slice = Array(snapshot[start..<end])
        let faces = await graph.profiles(for: slice.map(\.id))
        let byID = Dictionary(faces.map { ($0.profileID, $0) }, uniquingKeysWith: { first, _ in first })
        let people = slice.compactMap { entry in
            byID[entry.id].map {
                MapRowPerson(person: $0, isFriend: entry.isFriend, isFollowing: true, lastActive: entry.lastActive)
            }
        }
        return MapRowPeoplePage(people: people, next: end < snapshot.count ? "\(generation):\(end)" : nil)
    }

    public func people(_ ids: [ProfileID]) async -> [MapRowPerson] {
        guard !ids.isEmpty else { return [] }
        // Someone just followed is not in the snapshot: read the graph again
        // for their edges.
        if !ids.allSatisfy(following.contains) {
            if let fresh = await graph.followGraph() {
                following = Set(fresh.following)
                followers = fresh.followers
            }
        }
        async let faces = graph.profiles(for: ids)
        async let latest = activity.latestPosts(by: ids)
        let (people, active) = await (faces, latest)
        return people.map { face in
            let id = face.profileID
            let isFollowing = following.contains(id)
            return MapRowPerson(
                person: face, isFriend: isFollowing && followers.contains(id),
                isFollowing: isFollowing, lastActive: active[id]
            )
        }
    }

    /// The graph as ids (#2925): the map's marks' people.
    public func followGraph() async -> MapFollowGraph? {
        await graph.followGraph()
    }

    /// Reads the graph and its activity, and orders them. False when the
    /// graph could not be read.
    private func readSnapshot() async -> Bool {
        guard let read = await graph.followGraph() else { return false }
        let ids = read.following
        let latest = await activity.latestPosts(by: ids)
        generation += 1
        following = Set(ids)
        followers = read.followers
        let candidates = ids.map { id in
            MapRowPerson(
                person: MapFavorite(profileID: id, title: ""), isFriend: read.followers.contains(id),
                lastActive: latest[id]
            )
        }
        snapshot = MapRowOrder.sorted(candidates, now: now()).map {
            Entry(id: $0.id, isFriend: $0.isFriend, lastActive: $0.lastActive)
        }
        return true
    }

    /// A cursor's offset, when it belongs to the snapshot `generation`.
    static func offset(of cursor: String, generation: Int) -> Int? {
        let parts = cursor.split(separator: ":")
        guard parts.count == 2, Int(parts[0]) == generation, let offset = Int(parts[1]), offset >= 0 else { return nil }
        return offset
    }
}
