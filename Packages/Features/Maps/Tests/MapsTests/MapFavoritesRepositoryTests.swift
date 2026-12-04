import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import Testing
@testable import Maps

/// Drives the favorites read path — repository → generated clients → real
/// ProtocolClient → MockBFF — with production wire bytes, in-process.
struct MapFavoritesRepositoryTests {
    private func makeRepository(bff: MockBFF) -> MapFavoritesRepository {
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        return MapFavoritesRepository(
            socialGraphClient: SocialGraph_V1_SocialGraphServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client)
        )
    }

    /// The whole graph as ids (#2712): everyone followed, across every page
    /// of the edge list, and the followers among them.
    @Test func readsTheWholeFollowGraph() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        // Pages of 5: the read must follow the cursor to the end.
        MockSocialGraphService(dataset: dataset, pageSizeCap: 5).register(on: bff)

        let graph = try #require(await makeRepository(bff: bff).followGraph())

        #expect(Set(graph.following.map(\.rawValue)) == dataset.followedProfileIDs)
        #expect(graph.following.count == dataset.followedProfileIDs.count, "nobody twice")
        let friends = graph.following.filter(graph.followers.contains)
        #expect(Set(friends.map(\.rawValue)) == dataset.mutualProfileIDs)
    }

    @Test func resolvesFollowedProfilesIntoTitledFavorites() async throws {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialGraphService(dataset: dataset).register(on: bff)
        MockSocialServices(dataset: dataset, postStore: MockPostStore()).register(on: bff)

        let repository = makeRepository(bff: bff)
        let graph = try #require(await repository.followGraph())
        let favorites = await repository.profiles(for: graph.following)

        // Derived from the dataset rather than pinned to a literal: the seeded
        // follow set is sized for whatever the app's screens need to show, and
        // what this test is actually about is that every followed profile
        // comes back hydrated.
        #expect(favorites.count == dataset.followedProfileIDs.count)
        #expect(Set(favorites.map(\.profileID.rawValue)) == dataset.followedProfileIDs)
        #expect(favorites.allSatisfy { !$0.title.isEmpty })
        // The avatar is the dataset's: a picture where the author has one and
        // none where they have none — the corpus seeds authors without one,
        // so "everyone has a picture" would be asserting the fixture wrong.
        let avatarByID = Dictionary(
            dataset.authors.map { ($0.profileID, $0.avatarURL) }, uniquingKeysWith: { first, _ in first }
        )
        #expect(favorites.allSatisfy {
            ($0.avatarURL != nil) == !(avatarByID[$0.profileID.rawValue] ?? "").isEmpty
        })
        #expect(favorites.contains { $0.avatarURL != nil })
        let titlesByID = Dictionary(uniqueKeysWithValues: favorites.map { ($0.profileID.rawValue, $0.title) })
        #expect(titlesByID["prof-0"] == "Ava Moreau")
    }

    @Test func hydratesACuratedIDListPreservingOrder() async {
        // The pinned-favorites store path: ids in, displayable people out,
        // order preserved, unresolvable ids dropped.
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialGraphService(dataset: dataset).register(on: bff)
        MockSocialServices(dataset: dataset, postStore: MockPostStore()).register(on: bff)

        let favorites = await makeRepository(bff: bff).profiles(for: [
            ProfileID("prof-3"), ProfileID("prof-0"), ProfileID("prof-nope")
        ])

        #expect(favorites.map(\.title) == ["Marcus Holt", "Ava Moreau"])
    }

    @Test func anUnreachableGraphIsNilNotEmpty() async {
        // No routes registered → ListFollowing answers `unimplemented`: nil,
        // so the row on show stays (#1767) — never "you follow no one".
        #expect(await makeRepository(bff: MockBFF()).followGraph() == nil)
    }
}
