import AuthInterface
import CoreContracts
import CoreModels
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import ShareSheet
import Testing
@testable import Chat

/// A post's share sheet sent from Messages (#2719): the profile sheet's
/// people and the viewer's groups in the row and the search, and the send —
/// the post then the note, a person's DM or the group itself.
struct ChatPostSharingTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private struct People: ShareTargeting {
        let people: [ShareTarget]
        func shareTargets(limit: Int) async -> [ShareTarget] { Array(people.prefix(limit)) }
        func searchTargets(query: String, limit: Int) async -> [ShareTarget] {
            people.filter { $0.displayName.localizedCaseInsensitiveContains(query) }
        }
    }

    private static func person(_ id: String, _ name: String) -> ShareTarget {
        ShareTarget(id: ProfileID(id), displayName: name, handle: name.lowercased(), avatarURL: nil)
    }

    private func make(people: [ShareTarget] = []) -> (ChatPostSharing, ChatRepository) {
        let backend = MockBackend(
            persistence: UserDefaults(suiteName: "ChatPostSharingTests") ?? .standard,
            seedsGroups: true, seedsChannels: true, seedsSharedPosts: true
        )
        let client = backend.makeRPCClient()
        let repository = ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            proposals: ProposedChatClient(client: client),
            showsGroups: true,
            showsChannels: true
        )
        return (ChatPostSharing(chat: repository, people: People(people: people)), repository)
    }

    @Test func theRowLeadsWithTwoPeopleThenTheViewersGroups() async {
        let people = (1...5).map { Self.person("p-\($0)", "Person \($0)") }
        let (sharing, _) = make(people: people)
        let row = await sharing.shareTargets(limit: 12)
        #expect(Array(row.prefix(2)) == Array(people.prefix(2)))
        let groups = row.filter(\.isGroup)
        #expect(!groups.isEmpty, "no group of the viewer's in the row")
        #expect(groups.count <= ChatPostSharing.groupLimit)
        #expect(
            row.dropFirst(2).prefix(groups.count).allSatisfy { $0.isGroup }, "the groups come right after two people"
        )
        #expect(row.count <= 12)
        let channels = row.filter { $0.conversationID?.rawValue.hasPrefix("ch-") == true }
        #expect(channels.isEmpty, "a channel is no group to post in")
    }

    @Test func theSearchFindsGroupsByName() async throws {
        let (sharing, _) = make(people: [Self.person("p-1", "Hiker Jo")])
        let row = await sharing.shareTargets(limit: 12)
        let group = try #require(row.first { $0.isGroup })
        let word = String(group.displayName.prefix(4))
        let found = await sharing.searchTargets(query: word, limit: 30)
        #expect(found.contains(group))
        #expect(await sharing.searchTargets(query: "  ", limit: 30).isEmpty)
        #expect(await sharing.searchTargets(query: "hiker", limit: 30).contains { $0.id == ProfileID("p-1") })
    }

    /// A person and a group get the post then the note; a channel the
    /// viewer only follows refuses it, and comes back as the one it missed.
    @Test func theSendReachesPeopleAndGroupsAndReturnsWhoItMissed() async throws {
        let (sharing, repository) = make()
        let post = SharedPost.unavailable(postID: "post-0001")
        let stranger = Self.person("prof-stranger", "Stranger")
        let group = ShareTarget(group: ConversationID("grp-hike"), name: "Hike", avatarURL: nil)
        let followedChannel = ShareTarget(group: ConversationID("ch-botanic"), name: "Botanic", avatarURL: nil)
        let failed = await sharing.send(post, note: "Look", to: [stranger, group, followedChannel])
        #expect(failed == [followedChannel])

        let hike = try await repository.loadMessages(in: ConversationID("grp-hike")).suffix(2)
        #expect(hike.first?.sharedPost?.postID == "post-0001")
        #expect(hike.last?.body == "Look")
        let dm = try await repository.openDirectConversation(with: stranger.id).id
        let messages = try await repository.loadMessages(in: dm)
        #expect(messages.map(\.body) == ["", "Look"])
        #expect(messages.first?.sharedPost?.postID == "post-0001")
    }
}
