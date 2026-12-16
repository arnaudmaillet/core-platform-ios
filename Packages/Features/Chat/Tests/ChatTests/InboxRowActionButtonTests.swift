import CoreModels
import DesignSystem
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Chat

// THE INBOX'S ROW ACTIONS ARE THE APP'S BUTTON (#932). The Requests rows'
// Accept and Decline and the Suggestions rows' Follow and ✕ are `AppButton` / `AppIconButton`:
// one press each (#866), Follow ⇄ Following blurred over to the quiet ground
// (#931). These pin the states per tab and that every action still lands
// through the button, optimistic and rolled back as before.

private struct Refused: Error {}

/// Two requests, nothing else.
private actor TwoRequests: ChatProviding {
    func loadInbox(_ folder: InboxFolder, after pageToken: String?) async throws -> InboxPage {
        let rows = folder == .requests ? [conversation("r1"), conversation("r2")] : []
        return InboxPage(conversations: rows, nextPageToken: nil)
    }

    private func conversation(_ id: String) -> Conversation {
        Conversation(
            id: ConversationID(id), title: "Name \(id)", lastMessage: "hi",
            lastActivityAt: Date(timeIntervalSince1970: 0),
            otherMemberIDs: [ProfileID("peer-\(id)")], lastMessageID: "\(id)-latest"
        )
    }

    func viewerProfileID() async throws -> ProfileID { ProfileID("me") }
    func loadConversations() async throws -> [Conversation] { [] }
    func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] { [] }
    func send(_ body: String, to conversationID: ConversationID, replyingTo replyToID: String?) async throws -> ChatMessage {
        ChatMessage(id: "m", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
    }
    func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {}
    func directConversation(with profileID: ProfileID) async throws -> ConversationID { ConversationID("dm") }
}

/// One suggestion; follows succeed or are refused.
private actor OneSuggestion: SuggestionsProviding {
    private var refuses = false
    private(set) var followed: [ProfileID] = []
    private(set) var unfollowed: [ProfileID] = []
    func setRefuses(_ refuses: Bool) { self.refuses = refuses }

    func suggestions(limit: Int) async throws -> [SuggestedAccount] {
        [SuggestedAccount(id: ProfileID("s1"), handle: "s1", displayName: "Name s1", avatarURL: nil, reason: .followsYou)]
    }
    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        if refuses { throw Refused() }
        followed.append(profileID)
        return .following
    }
    func unfollow(_ profileID: ProfileID) async throws {
        if refuses { throw Refused() }
        unfollowed.append(profileID)
    }
}

@MainActor
struct InboxRowActionButtonTests {

    private static func firstView<T: UIView>(_ type: T.Type, in view: UIView) -> T? {
        if let match = view as? T { return match }
        for subview in view.subviews {
            if let match = firstView(type, in: subview) { return match }
        }
        return nil
    }

    /// The screen in a window, so its rows are real cells and a change on
    /// one can animate.
    private func onScreen(_ controller: UIViewController) -> UIWindow {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = true
        controller.loadViewIfNeeded()
        controller.view.frame = window.bounds
        window.addSubview(controller.view)
        controller.view.layoutIfNeeded()
        return window
    }

    /// The `row`th row on screen, top down, whatever section it is in.
    private func cell<T: UITableViewCell>(_ type: T.Type, row: Int, in controller: UIViewController) -> T? {
        guard let table = Self.firstView(UITableView.self, in: controller.view) else { return nil }
        table.layoutIfNeeded()
        let rows = (table.indexPathsForVisibleRows ?? []).sorted()
        guard rows.indices.contains(row) else { return nil }
        return table.cellForRow(at: rows[row]) as? T
    }

    /// One press per button (#866): the button's own, and a touch-down
    /// scales it once.
    private func expectOnePress(_ button: AppControl, _ name: String) {
        #expect(PressFeedback.attached(to: button) === button.pressFeedback, "\(name) carries a second press")
        button.sendActions(for: .touchDown)
        button.sendActions(for: .touchCancel)
        let presses = button.pressFeedback?.debugEvents.filter { if case .pressed = $0 { true } else { false } }
        #expect(presses?.count == 1, "\(name) pressed \(presses?.count ?? 0) times")
    }

    // MARK: - Suggestions

    private func suggestion(following: Bool, id: String = "s1") -> SuggestionDisplayModel {
        SuggestionDisplayModel(
            account: SuggestedAccount(id: ProfileID(id), handle: id, displayName: "Name \(id)", avatarURL: nil, reason: .followsYou),
            isFollowing: following
        )
    }

    /// Follow is the row action (#2231) — the tinted ground —
    /// Following the quiet one (selected), each labelled with the person;
    /// the ✕ is the same button, bare.
    @Test func suggestionRowsShowFollowAndFollowing() {
        let cell = SuggestionCell(style: .default, reuseIdentifier: nil)
        cell.configure(with: suggestion(following: false), imagePipeline: nil)
        #expect(cell.debugFollowButton.content.title == "Follow")
        #expect(cell.debugFollowButton.aspect == .rowAction)
        #expect(cell.debugFollowButton.currentGround == .tinted)
        #expect(cell.debugFollowButton.configuration?.title == "Follow")
        #expect(cell.debugFollowButton.accessibilityLabel == "Follow Name s1")

        cell.configure(with: suggestion(following: true), imagePipeline: nil)
        #expect(cell.debugFollowButton.content.title == "Following")
        #expect(cell.debugFollowButton.isSelected)
        #expect(cell.debugFollowButton.currentGround == .quiet)
        #expect(cell.debugFollowButton.accessibilityLabel == "Unfollow Name s1")
        #expect(cell.debugFollowButton.accessibilityTraits.contains(.toggleButton))

        #expect(cell.debugDismissButton.style == .glyph)
        #expect(cell.debugDismissButton.content.symbol == AppSymbol.closeMark.rawValue)
        expectOnePress(cell.debugFollowButton, "Follow")
        expectOnePress(cell.debugDismissButton, "the ✕")
    }

    /// The same person flipping blurs over; a reused row showing someone
    /// else takes their state at once.
    @Test func aSuggestionFlipCrossFadesOnlyForTheSamePerson() {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 390, height: 844))
        window.isHidden = true
        let cell = SuggestionCell(style: .default, reuseIdentifier: nil)
        cell.frame = CGRect(x: 0, y: 0, width: 390, height: 76)
        window.addSubview(cell)
        let button = cell.debugFollowButton
        button.reducesMotion = { false }
        cell.configure(with: suggestion(following: false), imagePipeline: nil)
        cell.layoutIfNeeded()
        #expect(button.events.isEmpty, "a first state animated in")

        cell.configure(with: suggestion(following: true), imagePipeline: nil)
        #expect(button.events.last == .blurMorph, "Follow → Following did not blur over")
        #expect(button.debugVeilIsShown)

        cell.prepareForReuse()
        cell.configure(with: suggestion(following: false, id: "s2"), imagePipeline: nil)
        #expect(!button.debugVeilIsShown, "a reused row kept the last person's blur")
        cell.layoutIfNeeded()
        let morphs = button.events.count
        cell.configure(with: suggestion(following: true, id: "s3"), imagePipeline: nil)
        #expect(button.events.count == morphs, "a different person's state animated in")
        #expect(button.configuration?.title == "Following")
        #expect(button.isSelected)
    }

    /// Tapping Follow flips the row at once and reaches the server; tapping
    /// Following unfollows; a refused follow puts Follow back.
    @Test func suggestionsFollowButtonFollowsOptimisticallyAndRollsBack() async throws {
        let repository = OneSuggestion()
        let viewModel = SuggestionsViewModel(repository: repository)
        let screen = SuggestionsViewController(viewModel: viewModel, imagePipeline: nil)
        let window = onScreen(screen)
        defer { window.isHidden = true }
        screen.surfaceDidBecomeActive()
        try #require(await settle { cell(SuggestionCell.self, row: 0, in: screen) != nil }, "no suggestion row")

        func button() -> AppButton? { cell(SuggestionCell.self, row: 0, in: screen)?.debugFollowButton }
        #expect(button()?.content.title == "Follow")

        button()?.sendActions(for: .primaryActionTriggered)
        // Before any await: the optimistic row (its words land under the blur).
        #expect(button()?.content.title == "Following", "the row waited for the server")
        #expect(await settle { await repository.followed == [ProfileID("s1")] }, "the follow never left")

        button()?.sendActions(for: .primaryActionTriggered)
        #expect(button()?.content.title == "Follow")
        #expect(await settle { await repository.unfollowed == [ProfileID("s1")] }, "the unfollow never left")

        await repository.setRefuses(true)
        button()?.sendActions(for: .primaryActionTriggered)
        #expect(button()?.content.title == "Following")
        #expect(await settle { button()?.content.title == "Follow" }, "a refused follow kept Following")
        #expect(await settle { button()?.configuration?.title == "Follow" }, "the rollback never landed on screen")
        #expect(!viewModel.isFollowing(ProfileID("s1")))
    }

    /// The ✕ takes the suggestion away.
    @Test func suggestionsDismissButtonRemovesTheRow() async throws {
        let viewModel = SuggestionsViewModel(repository: OneSuggestion())
        let screen = SuggestionsViewController(viewModel: viewModel, imagePipeline: nil)
        let window = onScreen(screen)
        defer { window.isHidden = true }
        screen.surfaceDidBecomeActive()
        try #require(await settle { cell(SuggestionCell.self, row: 0, in: screen) != nil }, "no suggestion row")
        let row = try #require(cell(SuggestionCell.self, row: 0, in: screen))

        row.debugDismissButton.sendActions(for: .primaryActionTriggered)
        #expect(viewModel.phase == .empty, "the ✕ did not dismiss: \(viewModel.phase)")
    }

    // MARK: - Requests

    /// Accept is the row action (#2231), on the tinted ground with the flag
    /// off; Decline is a bare ✕ glyph (#2088) — both the shared button, one
    /// press each.
    @Test func requestRowsShowAcceptAndDecline() {
        let cell = MessageRequestCell(style: .default, reuseIdentifier: nil)
        #expect(cell.debugAcceptButton.content.title == "Accept")
        #expect(cell.debugAcceptButton.aspect == .rowAction)
        #expect(cell.debugAcceptButton.currentGround == .tinted)
        let decline = cell.debugDismissButton
        #expect(decline.content.symbol == AppSymbol.closeMark.rawValue && decline.content.count == nil, "Decline is not the ✕")
        #expect(decline.style == .glyph)
        expectOnePress(cell.debugAcceptButton, "Accept")
        expectOnePress(cell.debugDismissButton, "Decline")
    }

    /// Accept on a row moves the request to All; Decline on the next takes it
    /// out of the inbox — both at once, from the row's buttons.
    @Test func requestButtonsAcceptAndDecline() async throws {
        let catalog = InboxCatalog(repository: TwoRequests())
        let viewModel = MessageRequestsViewModel(catalog: catalog)
        let screen = MessageRequestsViewController(viewModel: viewModel)
        let window = onScreen(screen)
        defer { window.isHidden = true }
        var snapshot: InboxCatalog.Snapshot?
        let token = catalog.observe { snapshot = $0 }
        defer { _ = token }
        catalog.reload()
        try #require(await settle { cell(MessageRequestCell.self, row: 1, in: screen) != nil }, "no request rows")

        func requestIDs() -> [String] {
            guard case .content(let sections) = viewModel.phase else { return [] }
            return sections.map(\.id.rawValue)
        }
        #expect(requestIDs() == ["r1", "r2"])
        let first = try #require(cell(MessageRequestCell.self, row: 0, in: screen))
        first.debugAcceptButton.sendActions(for: .primaryActionTriggered)
        #expect(requestIDs() == ["r2"], "Accept did not take the request off Requests")
        #expect(snapshot?.active.map(\.id.rawValue) == ["r1"], "Accept did not land the request in All")

        let next = try #require(cell(MessageRequestCell.self, row: 0, in: screen))
        next.debugDismissButton.sendActions(for: .primaryActionTriggered)
        #expect(viewModel.phase == .empty, "Decline did not take the request away: \(viewModel.phase)")
        #expect(snapshot?.active.map(\.id.rawValue) == ["r1"], "Decline moved the request to All")
    }

    // MARK: - The row action (#2231)

    /// Every inbox row action — Suggestions' Follow, Requests' Accept, a
    /// join request's Approve — on the tinted ground: the wash, then the
    /// quiet ground once acted. One press each.
    @Test func everyInboxRowActionWearsTheTintedLook() {
        let suggestionRow = SuggestionCell(style: .default, reuseIdentifier: nil)
        suggestionRow.configure(with: suggestion(following: false), imagePipeline: nil)
        let request = MessageRequestCell(style: .default, reuseIdentifier: nil)
        let actions: [(String, AppButton)] = [
            ("Follow", suggestionRow.debugFollowButton),
            ("Accept", request.debugAcceptButton),
            ("Approve", Self.joinRequestRow().debugAnswerButtons.approve),
        ]
        for (name, button) in actions {
            #expect(button.aspect == .rowAction, "\(name) is not the row action")
            #expect(button.currentGround == .tinted, "\(name) inviting")
            button.isSelected = true
            #expect(button.currentGround == .quiet, "\(name) acted")
            button.isSelected = false
            expectOnePress(button, name)
        }
    }

    /// A join request's Approve and ✕ name the person, in the row's one
    /// trailing slot (#2902).
    @Test func approveNamesThePerson() {
        let row = Self.joinRequestRow()
        let (approve, decline) = row.debugAnswerButtons
        #expect(approve.accessibilityLabel == "Approve Ava")
        #expect(approve.content.title == "Approve")
        #expect(decline.accessibilityLabel == "Decline Ava")
        #expect(row.debugTrailingAccessoryCount == 1, "a request's answers are one accessory")
    }

    /// A join request's row, as the channel's requests list configures it.
    private static func joinRequestRow() -> PersonListCell {
        let row = PersonListCell(frame: CGRect(x: 0, y: 0, width: 390, height: 72))
        row.configure(
            with: PersonRowContent(displayName: "Ava", handle: "@ava", monogram: "A"),
            trailing: .answer(PersonRowAnswer(name: "Ava", onApprove: {}, onDecline: {}))
        )
        return row
    }
}
