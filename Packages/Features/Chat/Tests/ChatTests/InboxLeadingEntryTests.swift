import ChatInterface
import CoreModels
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Chat

private struct Offline: Error {}

/// An inbox that answers what it is told to, or nothing at all.
private actor ScriptedInbox: ChatProviding {
    enum Answer { case rows([Conversation]), failure, silence }
    private var answer: Answer
    init(_ answer: Answer) { self.answer = answer }

    func loadInbox(_ folder: InboxFolder, after pageToken: String?) async throws -> InboxPage {
        guard folder == .inbox else { return InboxPage(conversations: [], nextPageToken: nil) }
        switch answer {
        case .rows(let rows): return InboxPage(conversations: rows, nextPageToken: nil)
        case .failure: throw Offline()
        case .silence:
            try await Task.sleep(for: .seconds(3_600))
            return InboxPage(conversations: [], nextPageToken: nil)
        }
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

/// The row the shell puts above the conversations (#3259).
@MainActor
struct InboxLeadingEntryTests {
    private static let entry = InboxLeadingEntry(
        glyph: UIImage(systemName: "bell"), title: "Notifications", line: "Ava liked your post",
        date: Date(timeIntervalSinceNow: -7_200), isUnread: true
    )

    private func conversation(_ id: String) -> Conversation {
        Conversation(
            id: ConversationID(id), title: id, lastMessage: "hi", lastActivityAt: Date(timeIntervalSince1970: 0),
            otherMemberIDs: [ProfileID("peer-\(id)")], lastMessageID: "\(id)-latest"
        )
    }

    private func chats(_ answer: ScriptedInbox.Answer, entry: InboxLeadingEntry? = entry) -> (ConversationListViewController, InboxCatalog) {
        let catalog = InboxCatalog(repository: ScriptedInbox(answer))
        let screen = ConversationListViewController(viewModel: ConversationListViewModel(catalog: catalog))
        screen.leadingEntry = entry
        screen.loadViewIfNeeded()
        screen.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        screen.view.layoutIfNeeded()
        return (screen, catalog)
    }

    private func firstCell(_ screen: ConversationListViewController) -> UITableViewCell? {
        screen.debugTableView.layoutIfNeeded()
        return screen.debugTableView.cellForRow(at: IndexPath(row: 0, section: 0))
    }

    /// There from the first frame, whatever the list does: loading, empty,
    /// failed, then the conversations under it, at the same place.
    @Test func itStandsFirstInEveryState() async throws {
        let (loading, _) = chats(.silence)
        #expect(loading.debugTableView.isHidden)
        #expect(!loading.debugLeadingTwin.isHidden && loading.debugLeadingTwin.isAccessibilityElement)
        #expect(loading.debugLeadingTwin.frame.minY == loading.view.safeAreaInsets.top)

        for answer in [ScriptedInbox.Answer.rows([]), .failure] {
            let (screen, catalog) = chats(answer)
            catalog.reload()
            let status = try #require(screen.view.subviews.first { $0 is InboxStatusView })
            #expect(await settle { !status.isHidden }, "no status")
            screen.view.layoutIfNeeded()
            #expect(!screen.debugLeadingTwin.isHidden)
            #expect(status.frame.minY >= screen.debugLeadingTwin.frame.maxY - 0.5, "the status covers the row")
        }

        let (full, catalog) = chats(.rows([conversation("a"), conversation("b")]))
        catalog.reload()
        #expect(await settle { !full.debugTableView.isHidden && full.debugRowIDs.count == 2 })
        let cell = try #require(firstCell(full) as? InboxLeadingEntryCell)
        full.view.layoutIfNeeded()
        let place = cell.convert(cell.bounds, to: full.view)
        #expect(abs(place.minY - full.debugLeadingTwin.frame.minY) < 0.5)
        #expect(abs(place.height - full.debugLeadingTwin.frame.height) < 0.5, "the list's row is not the twin's size")
        #expect(!full.debugLeadingTwin.isAccessibilityElement, "VoiceOver finds the row twice")
    }

    /// Pinning, deleting and receiving move the conversations, never the row.
    @Test func noChangeOfTheConversationsMovesIt() {
        let table = UITableView(frame: CGRect(x: 0, y: 0, width: 390, height: 800))
        let adapter = ConversationListTableAdapter(tableView: table) { _, _, _ in UITableViewCell() }
        table.dataSource = adapter
        adapter.leadingCellProvider = { _, _ in InboxLeadingEntryCell(style: .default, reuseIdentifier: nil) }
        let ids = ["a", "b", "c"].map { ConversationID($0) }
        for order in [ids, [ids[2], ids[0], ids[1]], [ids[2], ids[1]], [ConversationID("new")] + ids, []] {
            adapter.apply(order.map { ConversationDisplayModel(conversation: conversation($0.rawValue)) }, animated: false)
            table.layoutIfNeeded()
            let first = IndexPath(row: 0, section: 0)
            #expect(table.numberOfSections == 2)
            #expect(table.cellForRow(at: first) is InboxLeadingEntryCell)
            #expect(adapter.isLeading(first) && adapter.itemIdentifier(for: first) == nil, "the row answers for a conversation")
            #expect(adapter.allIdentifiers == order)
            for (row, id) in order.enumerated() { #expect(adapter.indexPath(for: id) == IndexPath(row: row, section: 1)) }
        }
    }

    /// One more on Chats while it has something new, whatever it holds, and so
    /// one more on the tab; without a number of its own.
    @Test func newsCountsForOneOnChats() {
        let (screen, _) = chats(.silence)
        #expect(screen.chrome.badgeCount == 1)
        var told: [Int] = []
        screen.onChromeChange = { told.append($0.badgeCount) }
        var entry = Self.entry
        entry.line = "Noah liked your post"
        screen.leadingEntry = entry
        #expect(told.isEmpty, "another line is not another count")
        entry.isUnread = false
        screen.leadingEntry = entry
        #expect(told == [0])
        #expect(chats(.silence, entry: nil).0.chrome.badgeCount == 0)
    }

    /// The age is whole beside a line too long for the row: it was cut to the
    /// dot's width.
    @Test func aLongLineGivesWayToTheAge() {
        var entry = Self.entry
        entry.line = String(repeating: "Ava Moreau and 1 other liked your post ", count: 3)
        let row = ConversationRowView()
        row.configure(with: entry)
        let host = UIView(frame: CGRect(x: 0, y: 0, width: 320, height: 72))
        host.addSubview(row)
        row.frame = host.bounds
        row.layoutIfNeeded()
        let age = row.debugTimeLabel
        #expect(age.bounds.width >= age.intrinsicContentSize.width - 0.5, "\(age.bounds.width) for \(age.intrinsicContentSize.width)")
    }

    @Test func aTapOpensWhatItStandsForAndItHasNoMenu() async {
        let (screen, catalog) = chats(.rows([conversation("a")]))
        var taps = 0
        screen.onLeadingEntrySelected = { taps += 1 }
        screen.debugLeadingTwin.sendActions(for: .touchUpInside)
        #expect(taps == 1)
        catalog.reload()
        #expect(await settle { screen.debugRowIDs.count == 1 })
        let first = IndexPath(row: 0, section: 0), table = screen.debugTableView
        screen.tableView(table, didSelectRowAt: first)
        #expect(taps == 2)
        #expect(screen.tableView(table, contextMenuConfigurationForRowAt: first, point: .zero) == nil)
    }

    /// Its name, what happened, when, and that it is new.
    @Test func voiceOverReadsTheWholeRow() {
        let (screen, _) = chats(.silence)
        let spoken = screen.debugLeadingTwin.accessibilityLabel ?? ""
        #expect(spoken.hasPrefix("Notifications, Ava liked your post"), "\(spoken)")
        #expect(spoken.hasSuffix("new"), "\(spoken)")
        var read = Self.entry
        read.isUnread = false
        screen.leadingEntry = read
        #expect(screen.debugLeadingTwin.accessibilityLabel?.hasSuffix("new") == false)
    }

    /// Without one (another inbox's host), Chats is its conversations alone.
    @Test func withoutAnEntryNothingChanges() async {
        let (screen, catalog) = chats(.rows([conversation("a")]), entry: nil)
        #expect(screen.debugLeadingTwin.isHidden)
        catalog.reload()
        #expect(await settle { screen.debugRowIDs.count == 1 })
        #expect(screen.debugTableView.numberOfSections == 1)
    }
}
