import CoreContracts
import CoreModels
import Foundation

/// The viewer's follow graph, as ids: everyone they follow, in the graph's
/// order, and everyone who follows them back among the rest (#2712).
public struct MapFollowGraph: Equatable, Sendable {
    public let following: [ProfileID]
    public let followers: Set<ProfileID>

    public init(following: [ProfileID], followers: Set<ProfileID>) {
        self.following = following
        self.followers = followers
    }
}

/// Reads the people the map's row is made of; implemented by
/// `MapFavoritesRepository`, faked in tests.
public protocol MapFavoritesProviding: Sendable {
    /// Hydrates ids into displayable people, preserving order; unresolvable
    /// ids are dropped. Exactly the ids asked: the row asks a page at a time
    /// (`MapRowPeopleOverGraph`) and the favourites, which the viewer curates.
    func profiles(for ids: [ProfileID]) async -> [MapFavorite]
    /// The whole follow graph as ids — cheap, no profile read — or nil when
    /// it could not be read (#1767): a host already showing people keeps them
    /// rather than reading a failure as "you follow no one".
    func followGraph() async -> MapFollowGraph?
}

/// Reads the viewer's people lists from `social_graph.v1` and hydrates names
/// via `profile.v1.GetProfileById`. Phase-1 semantics: friends = following ∩
/// followers (the implicit "mutual" state — `social_graph.v1` has no
/// mutual-list RPC).
///
/// Fleet caveat: both edge lists need the viewer's profile id, which the Maps
/// feature has no resolver for yet — requests go out with an empty
/// follower/followee id, so on the fleet everything resolves empty and the
/// row shows the favourites alone (consistent with the filter header being
/// fleet-ignored, see `MapFilter`). The mock ignores the ids and serves the
/// seeded graph.
public actor MapFavoritesRepository: MapFavoritesProviding {
    private let socialGraphClient: any SocialGraph_V1_SocialGraphServiceClientInterface
    private let profileClient: any Profile_V1_ProfileServiceClientInterface

    /// One edge page: the mock's ceiling.
    private static let edgePage: Int32 = 50
    /// Pages read at most per list: 2,000 people. Every follow is in the row
    /// (#2712), but a runaway cursor must not spin forever.
    private static let maxEdgePages = 40

    public init(
        socialGraphClient: any SocialGraph_V1_SocialGraphServiceClientInterface,
        profileClient: any Profile_V1_ProfileServiceClientInterface
    ) {
        self.socialGraphClient = socialGraphClient
        self.profileClient = profileClient
    }

    public func profiles(for ids: [ProfileID]) async -> [MapFavorite] {
        await hydrate(ids: ids.map(\.rawValue))
    }

    public func followGraph() async -> MapFollowGraph? {
        // Both edge lists in flight together — the intersection needs both
        // anyway, so serializing them would just sum their latencies.
        async let following = readFollowingIDs()
        async let followers = readFollowerIDs()
        guard let following = await following else { return nil }
        return MapFollowGraph(
            following: following.map { ProfileID($0) },
            followers: Set((await followers ?? []).map { ProfileID($0) })
        )
    }

    // MARK: - Edges

    /// Every page of who the viewer follows, in the graph's order; nil when
    /// the first page could not be read. A later page that fails ends the
    /// list where it stands.
    private func readFollowingIDs() async -> [String]? {
        var ids: [String] = []
        var token = ""
        for page in 0..<Self.maxEdgePages {
            var request = SocialGraph_V1_ListFollowingRequest()
            request.limit = Self.edgePage
            request.pageToken = token
            let response = await socialGraphClient.listFollowing(request: request, headers: [:])
            guard case .success(let body) = response.result else { return page == 0 ? nil : ids }
            ids += body.following.map(\.profileID).filter { !$0.isEmpty }
            token = body.nextPageToken
            if token.isEmpty { break }
        }
        return ids
    }

    /// Every page of who follows the viewer; nil when unread.
    private func readFollowerIDs() async -> [String]? {
        var ids: [String] = []
        var token = ""
        for page in 0..<Self.maxEdgePages {
            var request = SocialGraph_V1_ListFollowersRequest()
            request.limit = Self.edgePage
            request.pageToken = token
            let response = await socialGraphClient.listFollowers(request: request, headers: [:])
            guard case .success(let body) = response.result else { return page == 0 ? nil : ids }
            ids += body.followers.map(\.profileID)
            token = body.nextPageToken
            if token.isEmpty { break }
        }
        return ids
    }

    // MARK: - Hydration

    /// All profile lookups in flight concurrently (a serial per-id chain sums
    /// N round trips — the original sub-filter-row lag). Input order is
    /// preserved; a profile that fails to hydrate is dropped, not a blocker.
    /// No cap any more (#2712): the callers ask a page, or the favourites.
    private func hydrate(ids: [String]) async -> [MapFavorite] {
        await withTaskGroup(of: (Int, MapFavorite?).self) { group in
            for (index, id) in ids.enumerated() {
                group.addTask { (index, await self.fetchProfile(id)) }
            }
            var slots: [MapFavorite?] = Array(repeating: nil, count: ids.count)
            for await (index, favorite) in group { slots[index] = favorite }
            return slots.compactMap(\.self)
        }
    }

    private func fetchProfile(_ id: String) async -> MapFavorite? {
        var request = Profile_V1_GetProfileByIdRequest()
        request.profileID = id
        let profile = await profileClient.getProfileByID(request: request, headers: [:])
        guard case .success(let view) = profile.result else { return nil }
        let title = view.displayName.isEmpty ? "@\(view.handle)" : view.displayName
        return MapFavorite(
            profileID: ProfileID(id),
            title: title,
            avatarURL: view.avatarURL.isEmpty ? nil : URL(string: view.avatarURL),
            handle: view.handle.isEmpty ? nil : view.handle
        )
    }
}
