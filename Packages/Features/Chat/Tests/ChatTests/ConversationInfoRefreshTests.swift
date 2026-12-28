import AuthInterface
import Connect
import CoreContracts
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreNetworkingMocks
import DesignSystem
import HeroPage
import TestSupport
import Testing
import UIKit
@testable import Chat

/// The pull to refresh of a group's and a channel's info screens (#2843): it
/// reads the page again, over what is shown, and its loader ends however the
/// read ends. Nothing ended it: the dots stayed over the title.
@MainActor
@Suite(.serialized)
struct ConversationInfoRefreshTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    /// One screen, loaded, in a stack in a window, on its own mock.
    private struct Rig {
        let bff: MockBFF
        let repository: ChatRepository
        let screen: ConversationInfoPageViewController
        let window: UIWindow
        let id: ConversationID

        var isTurning: Bool { screen.pullIndicator.debugIsRefreshing }
        var title: String? { screen.shownHeader?.title }
        /// What the conversation's service was asked so far.
        var reads: Int { bff.recordedRequests.filter { $0.path == ProposedChat.path }.count }

        /// A finger's pull past the threshold, let go.
        func pull() { screen.debugFingerPull(by: HeroPullToRefreshView.threshold) }

        func close() {
            window.rootViewController = nil
            window.isHidden = true
        }
    }

    enum Kind: CaseIterable { case group, channel }

    private func rig(_ kind: Kind) async -> Rig {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockChatService(dataset: dataset, seedsGroups: true, seedsChannels: true).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(), inboxPageSize: 100, proposals: ProposedChatClient(client: client),
            showsGroups: true, showsChannels: true
        )
        let id: ConversationID
        let screen: ConversationInfoPageViewController
        switch kind {
        case .group:
            id = ConversationID("grp-hike")
            let model = GroupInfoViewModel(conversationID: id, service: repository)
            screen = GroupInfoViewController(viewModel: model, imagePipeline: nil)
        case .channel:
            id = ConversationID("ch-daily")
            let model = ChannelInfoViewModel(conversationID: id, service: repository)
            screen = ChannelInfoViewController(viewModel: model, imagePipeline: nil)
        }
        screen.pullIndicator.minimumShown = 0
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: 852))
        window.rootViewController = UINavigationController(rootViewController: screen)
        window.isHidden = false
        window.layoutIfNeeded()
        #expect(await settle { screen.shownHeader != nil })
        return Rig(bff: bff, repository: repository, screen: screen, window: window, id: id)
    }

    /// The page is read again, and what changed on the server is drawn.
    @Test(arguments: Kind.allCases) func aPullReadsThePageAgainThenEnds(_ kind: Kind) async throws {
        let rig = await rig(kind)
        defer { rig.close() }
        let before = try #require(rig.title)
        try await rig.repository.editIdentity(of: rig.id, name: "Renamed elsewhere", photoURL: nil, description: "")
        rig.pull()
        #expect(rig.isTurning)
        #expect(rig.title == before && rig.screen.statusView.isHidden, "what is shown stays while it reads")
        #expect(await settle { !rig.isTurning }, "the loader never ended")
        #expect(rig.title == "Renamed elsewhere")
    }

    /// An answer equal to what is shown draws nothing: no render can be what
    /// ends the loader.
    @Test(arguments: Kind.allCases) func aPullThatBringsNothingNewEnds(_ kind: Kind) async {
        let rig = await rig(kind)
        defer { rig.close() }
        let title = rig.title
        for turn in 1...2 {
            let reads = rig.reads
            rig.pull()
            #expect(await settle { !rig.isTurning }, "pull \(turn): the loader never ended")
            #expect(rig.reads > reads, "pull \(turn) read nothing")
        }
        #expect(rig.title == title)
    }

    /// A read that failed or was cancelled (what a cancelled call answers:
    /// `.canceled`) leaves the page as it was.
    @Test(arguments: Kind.allCases, [Code.unavailable, .canceled])
    func aPullThatFailsEndsAndKeepsThePage(_ kind: Kind, _ code: Code) async {
        let rig = await rig(kind)
        defer { rig.close() }
        let shown = rig.screen.shownHeader
        rig.bff.simulatedConditions = SimulatedConditions(failures: [.init(code: code)])
        rig.pull()
        #expect(await settle { !rig.isTurning }, "the loader never ended")
        #expect(rig.screen.shownHeader == shown)
        #expect(rig.screen.statusView.isHidden, "a stale page beats an error over it")
    }

    /// Declared, and VoiceOver's "Refresh" does it without the pull (the
    /// owner's decision 8). One tab: → is the stack's back.
    @Test(arguments: Kind.allCases) func theTableDeclaresTheRefresh(_ kind: Kind) async throws {
        let rig = await rig(kind)
        defer { rig.close() }
        let screen = rig.screen
        let table = (screen as? any SwipeDeclaring)?.swipeTable(at: .zero)
        #expect(table == SwipeTable([.downward: .action(.refresh)]))
        let reads = rig.reads
        let action = try #require(screen.view.accessibilityCustomActions?.first { $0.name == "Refresh" })
        #expect(action.actionHandler?(action) == true)
        #expect(await settle { !rig.isTurning && rig.reads > reads })
    }
}
