import AuthInterface
import CoreContracts
import CoreModels
import CoreNavigation
import CoreNetworking
import CoreNetworkingMocks
import DesignSystem
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Chat

/// Making a channel or a group (#3270): "Create" in the bar, then the new
/// conversation, unless the viewer left before the answer.
@MainActor
@Suite(.timeLimit(.minutes(10)))
struct ConversationCreationTests {
    private struct Session: AuthSessionProviding {
        func currentState() async -> AuthState { .authenticated(AccountID(MockAuthService.accountID)) }
        func stateUpdates() async -> AsyncStream<AuthState> {
            AsyncStream { $0.yield(.authenticated(AccountID(MockAuthService.accountID))); $0.finish() }
        }
        func logout() async {}
    }

    private final class SpyRouter: Router {
        private(set) var routes: [AppRoute] = []
        func route(to route: AppRoute) { routes.append(route) }
    }

    private func make() -> (builder: ChatFeatureBuilder, router: SpyRouter) {
        let dataset = MockSocialDataset()
        let bff = MockBFF()
        MockSocialServices(dataset: dataset).register(on: bff)
        MockChatService(dataset: dataset, seedsGroups: true, seedsChannels: true).register(on: bff)
        let client = ConnectClientFactory.makeUnauthenticated(host: "https://mock.bff.local", httpClient: bff)
        let repository = ChatRepository(
            chatClient: Chat_V1_ChatServiceClient(client: client),
            profileClient: Profile_V1_ProfileServiceClient(client: client),
            authSession: Session(),
            inboxPageSize: 100,
            proposals: ProposedChatClient(client: client),
            showsGroups: true,
            showsChannels: true
        )
        var dependencies = ChatFeatureBuilder.Dependencies.testing(
            repository: repository, groups: repository, channels: repository
        )
        let router = SpyRouter()
        dependencies.router = router
        return (ChatFeatureBuilder(dependencies: dependencies), router)
    }

    private func tap(_ item: UIBarButtonItem?) {
        guard let item, item.isEnabled else { return }
        item.primaryAction?.performWithSender(item, target: nil)
    }

    /// The new channel's form in a sheet that is up, named.
    private func channelForm(
        of builder: ChatFeatureBuilder, landing: ChatFeatureBuilder.ChannelLanding = .inMessages
    ) throws -> (screen: ChannelCreationViewController, sheet: FakeSheet, presenter: FakePresenter) {
        let (sheet, presenter) = FakeSheet.presented()
        let screen = try #require(builder.makeChannelCreation(landing: landing, in: sheet))
        sheet.setViewControllers([screen], animated: false)
        screen.loadViewIfNeeded()
        try #require(TypedInput("Channel name", in: screen.view)).type("Night trains")
        return (screen, sheet, presenter)
    }

    private func created(_ name: String, in builder: ChatFeatureBuilder) -> ConversationID? {
        builder.catalog.snapshot.active.first { $0.title == name }?.id
    }

    // MARK: - "Create" in the bar

    @Test func createIsANativeItemThatWaitsForAName() throws {
        let (builder, _) = make()
        let sheet = try #require(builder.makeChannelCreationViewController() as? UINavigationController)
        let screen = try #require(sheet.viewControllers.first)
        screen.loadViewIfNeeded()
        #expect(screen.view.backgroundColor == Surface.plainPage, "a page's ground, full screen")
        #expect(screen.navigationItem.leftBarButtonItem?.accessibilityLabel == "Cancel")
        let create = try #require(screen.navigationItem.rightBarButtonItem)
        #expect(create.title == "Create" && create.style == .prominent && create.customView == nil)
        #expect(!create.isEnabled, "a channel needs a name")
        let name = try #require(TypedInput("Channel name", in: screen.view))
        name.type("Night trains")
        #expect(create.isEnabled)
        name.type("  ")
        #expect(!create.isEnabled)
        #expect(!Self.hasButton("Create", in: screen.view), "a second Create in the form")
    }

    /// A group needs no name: "Create" is offered at once.
    @Test func aGroupsCreateIsInTheBarToo() throws {
        let (builder, router) = make()
        let (sheet, _) = FakeSheet.presented()
        let screen = try groupForm(of: builder, in: sheet)
        let create = try #require(screen.navigationItem.rightBarButtonItem)
        #expect(create.title == "Create" && create.style == .prominent && create.isEnabled)
        #expect(!Self.hasButton("Create", in: screen.view), "a second Create in the form")
        #expect(router.routes.isEmpty)
    }

    private static func hasButton(_ title: String, in view: UIView) -> Bool {
        if view is UIControl, view.accessibilityLabel == title { return true }
        return view.subviews.contains { hasButton(title, in: $0) }
    }

    /// The new group's name step, alone in `sheet`, its people picked.
    private func groupForm(of builder: ChatFeatureBuilder, in sheet: FakeSheet) throws -> GroupNameViewController {
        sheet.setViewControllers([UIViewController()], animated: false)
        builder.pushGroupCreation(in: sheet)
        let picker = try #require(sheet.viewControllers.last as? GroupMemberPickerViewController)
        picker.onNext?((1...2).map { index in
            PersonDisplayModel(
                id: ProfileID("prof-\(index)"), displayName: "Person \(index)", handle: "p\(index)", monogram: "P"
            )
        })
        let screen = try #require(sheet.viewControllers.last as? GroupNameViewController)
        // Only the form, so a push of the test's is not still under way.
        sheet.setViewControllers([screen], animated: false)
        screen.loadViewIfNeeded()
        return screen
    }

    // MARK: - The work

    @MainActor
    private final class Form {
        let clock = ManualLoadingClock()
        let screen = UIViewController()
        let input = UIView()
        var greys: [Bool] = []
        var taps = 0
        private(set) lazy var create = CreateBarItem(
            id: "test.create", on: screen, inputs: [input], clock: clock.clock,
            grey: { [weak self] in self?.greys.append($0) }, onTap: { [weak self] in self?.taps += 1 }
        )
        var item: UIBarButtonItem? { screen.navigationItem.rightBarButtonItem }
    }

    /// The loader is the tap's answer; the fields do not flash grey (#2270).
    @Test func aQuickAnswerShowsTheLoaderAndGreysNothing() {
        let form = Form()
        form.create.start()
        #expect(form.item?.customView?.accessibilityLabel == "Creating", "the loader, at once")
        #expect(form.item?.identifier == "test.create")
        #expect(!form.input.isUserInteractionEnabled, "locked at once")
        form.clock.advance(LoadingTiming.loaderGrace / 2)
        var ended = false
        form.create.stop { ended = true }
        #expect(ended)
        #expect(form.item?.title == "Create" && form.input.isUserInteractionEnabled)
        form.clock.advance(1)
        #expect(!form.greys.contains(true))
    }

    @Test func aSlowAnswerGreysTheFieldsUntilItComes() {
        let form = Form()
        form.create.start()
        form.clock.advance(LoadingTiming.loaderGrace)
        #expect(form.greys == [true])
        var ended = false
        form.create.stop { ended = true }
        #expect(!ended && form.item?.title != "Create", "grey for a frame")
        form.clock.advance(LoadingTiming.minimum)
        #expect(ended && form.greys == [true, false])
        #expect(form.item?.title == "Create" && form.input.isUserInteractionEnabled)
    }

    // MARK: - Where it lands

    @Test func creatingAChannelClosesTheSheetAndOpensIt() async throws {
        let (builder, router) = make()
        let (screen, _, presenter) = try channelForm(of: builder)
        let create = screen.navigationItem.rightBarButtonItem
        tap(create)
        // The same item, tapped again on its way out.
        tap(create)
        #expect(screen.navigationItem.rightBarButtonItem?.customView != nil, "the loader")
        #expect(await settle { presenter.leave != nil && created("Night trains", in: builder) != nil })
        #expect(router.routes.isEmpty, "not before the sheet has left")
        #expect(screen.navigationItem.rightBarButtonItem?.customView != nil, "Create is not offered again")
        presenter.leave?()
        let id = try #require(created("Night trains", in: builder))
        #expect(router.routes == [.messages(.all), .conversation(id)])
        #expect(builder.catalog.snapshot.active.count { $0.title == "Night trains" } == 1, "created twice")
    }

    @Test func creatingAGroupOpensIt() async throws {
        let (builder, router) = make()
        let (sheet, presenter) = FakeSheet.presented()
        let screen = try groupForm(of: builder, in: sheet)
        try #require(TypedInput("Group name", in: screen.view)).type("Darkroom")
        tap(screen.navigationItem.rightBarButtonItem)
        #expect(await settle { presenter.leave != nil && created("Darkroom", in: builder) != nil })
        presenter.leave?()
        #expect(router.routes == [.conversation(try #require(created("Darkroom", in: builder)))])
    }

    /// The thread says what was made before its details are in (a slow
    /// network): a new channel is not called a group.
    @Test(arguments: [ConversationKind.channel, .group])
    func theFirstLineNamesWhatWasMade(kind: ConversationKind) async throws {
        let (builder, _) = make()
        let id = ConversationID(kind == .channel ? "ch-daily" : "grp-hike")
        // No kind is drawn as one, so the details never reach the thread.
        let context = GroupThreadContext(
            service: try #require(builder.groups), makeInfo: { _, _ in UIViewController() }, openProfile: { _, _ in },
            createdAt: { _ in Date(timeIntervalSince1970: 0) }, knownKind: { _ in kind }, kinds: []
        )
        let driver = ConversationThreadDriver(
            viewModel: ConversationViewModel(conversationID: id, repository: builder.repository),
            viewer: builder.repository, avatars: nil, groupContext: context
        )
        var first: String?
        driver.onPhaseChange = { if case .content(let shown) = $0 { first = shown.first?.body } }
        driver.viewDidLoad()
        #expect(await settle { first != nil })
        #expect(first == (kind == .channel ? "You created the channel" : "You created the group"))
    }

    /// Closed before the answer: the channel is in Chats, and nothing opens.
    @Test func aSheetClosedMeanwhileOpensNothing() async throws {
        let (builder, router) = make()
        do {
            let (screen, sheet, _) = try channelForm(of: builder)
            tap(screen.navigationItem.rightBarButtonItem)
            sheet.presenter = nil
        }
        #expect(await settle { created("Night trains", in: builder) != nil }, "Chats never heard of it")
        #expect(router.routes.isEmpty)
    }

    /// Back to the people or to "New message" before the answer: the sheet
    /// stays where the viewer took it.
    @Test func goingBackMeanwhileOpensNothing() async throws {
        let (builder, router) = make()
        let (screen, sheet, presenter) = try channelForm(of: builder, landing: .onTheStack)
        tap(screen.navigationItem.rightBarButtonItem)
        sheet.setViewControllers([UIViewController()], animated: false)
        #expect(await settle { created("Night trains", in: builder) != nil })
        #expect(presenter.leave == nil && router.routes.isEmpty)
    }

    /// The answer comes while a finger drags the sheet away: gone, nothing
    /// opens; let go, the channel does.
    @Test(arguments: [true, false])
    func theFingerDecidesForASheetItHolds(letGo: Bool) async throws {
        let (sheet, presenter) = FakeSheet.presented(UIViewController())
        let screen = try #require(sheet.topViewController)
        let drag = FakeDrag()
        sheet.drag = drag
        var landed = false
        ChatFeatureBuilder.leave(sheet, from: screen) { landed = true }
        #expect(presenter.leave == nil, "closed under the finger")
        sheet.drag = nil
        if !letGo { sheet.presenter = nil }
        drag.end(cancelled: letGo)
        #expect(await settle { presenter.leave != nil } == letGo)
        presenter.leave?()
        #expect(landed == letGo)
    }
}
