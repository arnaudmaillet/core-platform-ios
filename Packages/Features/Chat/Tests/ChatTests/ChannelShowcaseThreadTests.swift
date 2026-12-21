import AuthInterface
import CoreContracts
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreNetworkingMocks
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Chat

/// A channel opened from its showcase (#3053), driven against the mock's
/// channels: the thread is the channel's from the first frame; a viewer
/// whose joining waits for an admin never has its history asked for — none
/// of it is on the device — and reads it the moment they are let in; the
/// routes from a card and from the builder.
///
/// The mock's viewer: not in ch-printroom (on request), a pending request
/// on ch-film (on request), not in ch-harbour (public).
@MainActor
struct ChannelShowcaseThreadTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    @MainActor
    private final class SpyRouter: Router {
        private(set) var routes: [AppRoute] = []
        func route(to route: AppRoute) { routes.append(route) }
    }

    private let printroom = ConversationID("ch-printroom")
    private let film = ConversationID("ch-film")
    private let harbour = ConversationID("ch-harbour")
    private static let history = "/chat.v1.ChatService/GetHistory"

    private func make() -> (ChatRepository, MockBFF) {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockChatService(dataset: dataset, seedsGroups: false, seedsChannels: true).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            inboxPageSize: 100,
            proposals: ProposedChatClient(client: client),
            showsGroups: false,
            showsChannels: true
        )
        return (repository, bff)
    }

    /// The channel as its showcase's card says it, read by the mock now.
    private func opening(_ id: ConversationID, _ repository: ChatRepository) async throws -> ChannelOpening {
        let identity = try await repository.details(of: id)
        let channel = ChannelEmbed(
            conversationID: id, name: identity.name, photoURL: identity.photoURL, description: identity.description,
            subscriberCount: identity.subscriberCount,
            visibility: identity.visibility == .public ? .public : .onRequest,
            viewerState: ChannelEmbedActions.embedState(identity.viewerState)
        )
        return ChannelOpening(channel: channel, pitch: ChannelPitch(
            authorName: "Leo Marchetti", authorAvatarURL: nil, text: "Ask to join and I'll let you in."
        ))
    }

    private func driver(
        _ opening: ChannelOpening, _ repository: ChatRepository
    ) -> (ConversationThreadDriver, Recorder) {
        let viewModel = ConversationViewModel(conversationID: opening.channel.conversationID, repository: repository)
        var context = GroupThreadContext(
            service: repository, makeInfo: { _, _ in UIViewController() }, openProfile: { _, _ in },
            createdAt: { _ in nil }, knownKind: { _ in nil }
        )
        context.kinds = [.channel]
        let driver = ConversationThreadDriver(viewModel: viewModel, viewer: repository, avatars: nil, groupContext: context)
        driver.channelOpening = opening
        driver.audienceWatchInterval = .milliseconds(50)
        let recorder = Recorder()
        driver.onGroupChange = { recorder.groups.append($0) }
        driver.onPhaseChange = { recorder.phases.append($0) }
        return (driver, recorder)
    }

    @MainActor
    private final class Recorder {
        var groups: [ConversationThreadGroup?] = []
        var phases: [ConversationThreadPhase] = []
        var group: ConversationThreadGroup? { groups.last ?? nil }
        var messages: [ConversationThreadMessage] {
            phases.reduce(into: []) { found, phase in if case .content(let messages) = phase { found = messages } }
        }
    }

    /// The channel's owner lets the viewer in, now: never on a clock, which a
    /// loaded machine can outrun before the thread is even open.
    private func letIn(to id: ConversationID, _ bff: MockBFF) async throws {
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        var request = Chat_V1_ListMembersRequest()
        request.conversationID = id.rawValue
        let members = await Chat_V1_ChatServiceClient(client: client).listMembers(request: request, headers: [:])
        let owner = try #require(members.message?.members.first { $0.role == .owner })
        let reply = try await ProposedChatClient(client: client).call(.answerJoinRequest(
            viewer: owner.profileID, conversationID: id.rawValue,
            requester: MockSocialDataset.viewerProfileID, approve: true
        ))
        #expect(reply.error.isEmpty, "\(reply.error)")
    }

    private func historyReads(_ bff: MockBFF) -> Int {
        bff.recordedRequests.filter { $0.path == Self.history }.count
    }

    private func detailsReads(_ bff: MockBFF) -> Int {
        bff.recordedRequests.filter { $0.path == ProposedChat.path }.count
    }

    // MARK: - Never asked, a request waiting

    /// The channel from the push's first frame — its card before any read —
    /// and its history never asked for: the placeholders stand for nothing
    /// on the device.
    @Test func onRequestTheHistoryIsNeverReadAndTheCardIsThereAtOnce() async throws {
        let (repository, bff) = make()
        let opening = try await opening(printroom, repository)
        let (driver, recorder) = driver(opening, repository)
        driver.viewDidLoad()
        // At once, from the card: no read has answered yet.
        let first = try #require(recorder.groups.first ?? nil)
        #expect(first.isChannel && first.readerStanding == .canRequest)
        #expect(first.channelCard?.body == .pitch(description: opening.channel.description, pitch: opening.pitch))
        // The details answered; then the viewer asks to join, and the watch
        // reads the request's answer more than once: never the history.
        let reads = detailsReads(bff)
        driver.join()
        #expect(await settle { recorder.group?.readerStanding == .requested })
        #expect(await settle { detailsReads(bff) >= reads + 3 }, "the request's answer is never read")
        #expect(historyReads(bff) == 0, "the history was asked for under the card")
        #expect(recorder.messages.isEmpty)
        #expect(recorder.group?.channelCard?.body == .requested)
    }

    /// Let in with the thread open: the card goes and the history is read,
    /// once, and drawn.
    @Test func acceptedWhileOpenTheHistoryArrives() async throws {
        let (repository, bff) = make()
        let opening = try await opening(film, repository)
        #expect(opening.channel.viewerState == .requested, "guard: the mock's pending request moved")
        let (driver, recorder) = driver(opening, repository)
        driver.viewDidLoad()
        #expect(recorder.group?.channelCard?.body == .requested)
        #expect(historyReads(bff) == 0)
        try await letIn(to: film, bff)
        #expect(await settle { recorder.group?.readerStanding == .subscribed })
        #expect(recorder.group?.channelCard == nil, "the card stayed")
        #expect(await settle { !recorder.messages.isEmpty }, "the history never came")
        #expect(historyReads(bff) >= 1)
    }

    /// A public channel reads at once, the card's Join under it.
    @Test func aPublicChannelReadsAtOnce() async throws {
        let (repository, bff) = make()
        let opening = try await opening(harbour, repository)
        let (driver, recorder) = driver(opening, repository)
        driver.viewDidLoad()
        #expect(recorder.group?.readerStanding == .canJoin)
        #expect(recorder.group?.channelCard == nil)
        #expect(await settle { !recorder.messages.isEmpty })
        #expect(historyReads(bff) >= 1)
    }

    /// A thread that read before its standing was known (a cold link)
    /// takes its transcript off screen once the card stands over it.
    @Test func aColdTranscriptLeavesTheScreenUnderTheCard() async throws {
        let (repository, _) = make()
        let viewModel = ConversationViewModel(conversationID: printroom, repository: repository)
        var context = GroupThreadContext(
            service: repository, makeInfo: { _, _ in UIViewController() }, openProfile: { _, _ in },
            createdAt: { _ in nil }, knownKind: { _ in nil }
        )
        context.kinds = [.channel]
        let driver = ConversationThreadDriver(viewModel: viewModel, viewer: repository, avatars: nil, groupContext: context)
        let recorder = Recorder()
        driver.onGroupChange = { recorder.groups.append($0) }
        driver.onPhaseChange = { recorder.phases.append($0) }
        driver.viewDidLoad()
        #expect(await settle { recorder.group?.channelCard != nil })
        // Whatever arrived before the card, the last word is no transcript.
        #expect(await settle {
            if case .content = recorder.phases.last { return false }
            return true
        })
        #expect(driver.lastMessages == nil)
    }

    // MARK: - Routes

    /// A tap on a card outside its button: the channel's own thread.
    @Test func aCardsTapRoutesToTheChannel() throws {
        let (repository, _) = make()
        let router = SpyRouter()
        let actions = ChannelEmbedActions(service: repository, router: router, membershipDidChange: {})
        let opening = ChannelOpening(channel: ChannelEmbed(conversationID: printroom, visibility: .onRequest))
        actions.openChannel(opening)
        #expect(router.routes == [.channel(opening)])
    }

    /// The builder's channel thread carries its opening to its driver.
    @Test func theBuilderHandsTheOpeningToTheThread() throws {
        let (repository, _) = make()
        let builder = ChatFeatureBuilder(dependencies: .testing(repository: repository, channels: repository))
        let opening = ChannelOpening(channel: ChannelEmbed(conversationID: printroom, visibility: .onRequest))
        let screen = try #require(builder.makeChannelViewController(opening: opening) as? ConversationThreadViewController)
        let driver = try #require(screen.driver as? ConversationThreadDriver)
        #expect(driver.channelOpening == opening)
    }
}
