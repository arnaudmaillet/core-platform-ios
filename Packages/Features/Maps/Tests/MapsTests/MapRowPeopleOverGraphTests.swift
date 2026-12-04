import CoreModels
import Foundation
import Testing
@testable import Maps

/// The row's people until backend#1000 (#2712): the follow graph paged on
/// the device, friends first then everyone else followed, the most active on
/// the map first; pages cut from one snapshot, so nobody twice and nobody
/// skipped, and only each page's faces read.
struct MapRowPeopleOverGraphTests {
    final class Graph: MapFavoritesProviding, @unchecked Sendable {
        private let lock = NSLock()
        var graph: MapFollowGraph?
        private(set) var hydrated: [[ProfileID]] = []

        init(_ graph: MapFollowGraph?) { self.graph = graph }

        func profiles(for ids: [ProfileID]) async -> [MapFavorite] {
            lock.withLock { hydrated.append(ids) }
            return ids.map { MapFavorite(profileID: $0, title: $0.rawValue.capitalized) }
        }

        func followGraph() async -> MapFollowGraph? { lock.withLock { graph } }
    }

    struct Activity: MapAuthorPostLocating {
        var latest: [ProfileID: Date] = [:]
        func posts(by author: ProfileID) async -> [MapAuthorPost] { [] }
        func latestPosts(by authors: [ProfileID]) async -> [ProfileID: Date] { latest.filter { authors.contains($0.key) } }
    }

    private static let now = MapRowRosterTests.now
    private static let following = (0..<23).map { ProfileID("p\($0)") }

    private func makeSource(_ graph: Graph, latest: [ProfileID: Date] = [:]) -> MapRowPeopleOverGraph {
        MapRowPeopleOverGraph(graph: graph, activity: Activity(latest: latest), now: { Self.now })
    }

    /// Every page, end to end: everyone followed exactly once, friends first,
    /// each group most active first, the graph's order on a tie — and each
    /// page reads only its own faces.
    @Test func thePagesCoverTheGraphOnceInTheRowsOrder() async throws {
        let friends: Set<ProfileID> = [ProfileID("p5"), ProfileID("p9")]
        let graph = Graph(MapFollowGraph(following: Self.following, followers: friends))
        let source = makeSource(graph, latest: [
            ProfileID("p9"): Self.now, ProfileID("p12"): Self.now.addingTimeInterval(-60)
        ])
        var all: [MapRowPerson] = []
        var cursor: String?
        var pages = 0
        repeat {
            let page = try #require(await source.page(after: cursor, limit: 10))
            #expect(page.people.count <= 10)
            all += page.people
            cursor = page.next
            pages += 1
        } while cursor != nil && pages < 10
        #expect(pages == 3)
        #expect(all.count == Self.following.count)
        #expect(Set(all.map(\.id)).count == all.count, "nobody twice")
        let rest = Self.following.filter { !friends.contains($0) && $0 != ProfileID("p12") }
        #expect(all.map(\.id) == [ProfileID("p9"), ProfileID("p5"), ProfileID("p12")] + rest)
        let leading = all.prefix(2).map(\.isFriend)
        #expect(leading == [true, true])
        #expect(graph.hydrated.map(\.count) == [10, 10, 3], "only each page's faces")
    }

    /// The graph changing between pages moves nothing: the next pages are
    /// cut from the first page's snapshot. A cursor of an older snapshot is
    /// refused.
    @Test func aSnapshotKeepsThePagesSteady() async throws {
        let graph = Graph(MapFollowGraph(following: Self.following, followers: []))
        let source = makeSource(graph)
        let first = try #require(await source.page(after: nil, limit: 10))
        graph.graph = MapFollowGraph(following: [ProfileID("new")] + Self.following, followers: [])
        let second = try #require(await source.page(after: first.next, limit: 10))
        #expect(second.people.first?.id == ProfileID("p10"))
        _ = await source.page(after: nil, limit: 10)
        #expect(await source.page(after: first.next, limit: 10) == nil, "an old cursor")
    }

    /// An unread graph is no page — not "no one" (#1767).
    @Test func anUnreadGraphIsNoPage() async {
        #expect(await makeSource(Graph(nil)).page(after: nil, limit: 10) == nil)
    }

    /// A person asked by id says who they are to the viewer: someone just
    /// followed reads the graph again for their edge.
    @Test func peopleSayWhoTheyAre() async {
        let graph = Graph(MapFollowGraph(following: [ProfileID("a")], followers: [ProfileID("a"), ProfileID("b")]))
        let source = makeSource(graph)
        _ = await source.page(after: nil, limit: 10)
        graph.graph = MapFollowGraph(following: [ProfileID("a"), ProfileID("b")], followers: [ProfileID("a"), ProfileID("b")])
        let people = await source.people([ProfileID("b"), ProfileID("star")])
        #expect(people.map(\.id) == [ProfileID("b"), ProfileID("star")])
        #expect(people.first?.isFollowing == true)
        #expect(people.first?.isFriend == true)
        #expect(people.last?.isFollowing == false)
    }
}
