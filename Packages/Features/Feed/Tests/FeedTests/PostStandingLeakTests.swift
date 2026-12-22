import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import CoreStorage
import EntityStore
import Foundation
import LocalStore
import PostGrid
import Testing
@testable import Feed

/// Nobody but its author learns that a post is limited or age-restricted
/// (#3112), though the server sends the state to every reader: not another
/// viewer, not the next account on the device, and no cache.
@MainActor
struct PostStandingLeakTests {
    private struct Member: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> { AsyncStream { $0.finish() } }
        func logout() async {}
    }

    private let backend = MockBackend()
    private let entities = EntityStore()
    private let author = ProfileID(MockSocialDataset.viewerProfileID)

    /// The repository as the app builds it, for whoever `viewer` is.
    private func repository(for viewer: ProfileID?) -> FeedRepository {
        let client = backend.makeRPCClient()
        return FeedRepository(
            timelineClient: Timeline_V1_TimelineServiceClient(client: client),
            postClient: Post_V1_PostServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            engagementClient: Engagement_V1_EngagementServiceClient(client: client),
            authSession: Member(),
            standings: OwnPostStandings(entities: entities) { viewer }
        )
    }

    private func seed(_ moderation: Post_V1_ModerationRestriction) throws -> PostID {
        PostID(try #require(MockPostStanding.seeds.first { $0.moderation == moderation }).postID)
    }

    @Test func theAuthorReadsEachState() async throws {
        let repository = repository(for: author)
        let expected: [(Post_V1_ModerationRestriction, PostStanding)] = [
            (.limited, .limited), (.ageGated, .ageRestricted), (.removed, .removed)
        ]
        for (moderation, standing) in expected {
            let id = try seed(moderation)
            _ = try await repository.loadPost(id)
            #expect(entities.post(id)?.standing == standing)
        }
    }

    /// ⚠️ The answer does carry the state: this is the client keeping quiet.
    @Test func anotherViewerIsToldNothing() async throws {
        let id = try seed(.limited)
        var request = Post_V1_GetPostRequest()
        request.postID = id.rawValue
        let view = await Post_V1_PostServiceClient(client: backend.makeRPCClient()).getPost(request: request, headers: [:])
        #expect(view.message?.moderation == .limited)

        for reader in [ProfileID("prof-1"), nil] {
            let entry = try await repository(for: reader).loadPost(id)
            entities.upsert([entry])
            #expect(entities.post(id)?.standing == nil)
        }
    }

    /// The author's session, then another account's on the same device: what
    /// the author's left behind says nothing.
    @Test func theNextAccountOnTheDeviceIsToldNothing() async throws {
        let id = try seed(.limited)
        let entry = try await repository(for: author).loadPost(id)
        entities.upsert([entry])
        #expect(entities.post(id)?.standing == .limited)

        entities.viewerDidChange()

        entities.upsert([try await repository(for: ProfileID("prof-1")).loadPost(id)])
        #expect(entities.post(id)?.standing == nil)
    }

    /// What the caches hold is the post, and the post says nothing of it: not
    /// the feed's memory, not the device's row, not a snapshot's JSON.
    @Test func noCacheCarriesIt() async throws {
        let id = try seed(.limited)
        let entry = try await repository(for: author).loadPost(id)
        #expect(FeedLocalCache.postView(from: entry.post).moderation == .unspecified)
        let json = String(decoding: try JSONEncoder().encode(entry), as: UTF8.self).lowercased()
        #expect(!json.contains("limited") && !json.contains("standing") && !json.contains("moderation"))
        #expect(!String(describing: DiscoverRepository.galleryPost(from: entry)).lowercased().contains("standing"))
    }

    /// The decision is reversed while the app is open: the next read takes the
    /// label off, with nothing else to do.
    @Test func aReversedDecisionTakesTheLabelOff() async throws {
        let id = try seed(.limited)
        let repository = repository(for: author)
        _ = try await repository.loadPost(id)
        #expect(entities.post(id)?.standing == .limited)
        backend.postStore.setModeration(.none, for: id.rawValue)
        _ = try await repository.revalidatePost(id)
        #expect(entities.post(id)?.standing == nil)
    }
}
