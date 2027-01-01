import CoreModels
import CoreNavigation
import CoreNetworking
import DesignSystem
import Foundation
import TestSupport
import Testing
import UIKit
@testable import Chat

// MARK: - Fixtures

private func conversation(
    _ id: String,
    peer: String? = "peer-1",
    peers: [String]? = nil,
    lastMessageIsMine: Bool = false,
    hasActivity: Bool = true,
    isUnread: Bool = false,
    unreadCount: Int = 0,
    activityAt: Date = Date(timeIntervalSince1970: 0)
) -> Conversation {
    Conversation(
        id: ConversationID(id),
        title: "Ava",
        lastMessage: "hi",
        lastActivityAt: hasActivity ? activityAt : nil,
        otherMemberIDs: (peers ?? [peer].compactMap(\.self)).map { ProfileID($0) },
        lastMessageIsMine: lastMessageIsMine,
        lastMessageID: "\(id)-latest",
        isUnread: isUnread,
        unreadCount: unreadCount
    )
}

private func displayModel(_ id: String, isUnread: Bool) -> ConversationDisplayModel {
    ConversationDisplayModel(
        conversation: conversation(id, isUnread: isUnread, unreadCount: isUnread ? 1 : 0),
        isUnread: isUnread,
        unreadCount: isUnread ? 1 : 0
    )
}

private actor StubInboxProvider: ChatProviding {
    var conversations: [Conversation]
    /// (conversation, message) pairs the inbox asked to mark read.
    private(set) var markReadCalls: [(ConversationID, String)] = []
    /// When true, a load keeps reporting rows as unread — the server ignoring
    /// (or not yet reflecting) the write.
    private var ignoresMarkRead = false
    private var failingMarkReads: Set<ConversationID> = []
    private var markReadGateIsOpen = true
    private var pendingMarkReads = 0

    /// The REQUESTS folder; `conversations` is the INBOX.
    var requests: [Conversation]
    private var failsRequests = false
    private var failsInbox = false
    /// Why the INBOX fails (#794); nil throws a plain error.
    private var inboxFailure: NetworkFailure?

    init(conversations: [Conversation], requests: [Conversation] = []) {
        self.conversations = conversations
        self.requests = requests
    }

    /// The REQUESTS folder can't be read.
    func setFailsRequests(_ fails: Bool) { failsRequests = fails }

    /// The INBOX folder can't be read: the network is gone.
    func setFailsInbox(_ fails: Bool, failure: NetworkFailure? = nil) {
        failsInbox = fails
        inboxFailure = failure
    }

    /// The write is accepted but never reflected by later loads — replication
    /// lag, the exact condition the read bridge exists for.
    func setIgnoresMarkRead(_ ignores: Bool) { ignoresMarkRead = ignores }

    /// The write itself fails for this conversation.
    func setMarkReadFailure(for id: ConversationID) { failingMarkReads.insert(id) }

    /// Holds every `markRead` open, so a test can observe what the inbox looks
    /// like while the write is still in flight.
    func setMarkReadGate(open isOpen: Bool) { markReadGateIsOpen = isOpen }
    var markReadIsPending: Bool { pendingMarkReads > 0 }

    /// Stands in for the server advancing every `last_read` cursor — the next
    /// load reports everything as read.
    func markEverythingRead() {
        conversations = conversations.map { $0.read() }
        requests = requests.map { $0.read() }
    }

    /// Payloads handed out one per `loadConversations` call, so a test can make
    /// an earlier (superseded) load resolve to a different, truncated inbox
    /// than the one that supersedes it.
    private var loadPayloads: [[Conversation]] = []
    private var loadGateIsOpen = true

    func setConversations(_ updated: [Conversation]) { conversations = updated }
    func setLoadPayloads(_ payloads: [[Conversation]]) { loadPayloads = payloads }
    func setLoadGate(open isOpen: Bool) { loadGateIsOpen = isOpen }

    func viewerProfileID() async throws -> ProfileID { ProfileID("me") }

    func loadInbox(_ folder: InboxFolder, after pageToken: String?) async throws -> InboxPage {
        switch folder {
        case .inbox:
            if failsInbox, let inboxFailure { throw ChatError.transport(message: "x", failure: inboxFailure) }
            if failsInbox { throw StubError() }
            return InboxPage(conversations: try await loadConversations(), nextPageToken: nil)
        case .requests:
            if failsRequests { throw StubError() }
            return InboxPage(conversations: requests, nextPageToken: nil)
        case .hiddenRequests:
            return InboxPage(conversations: [], nextPageToken: nil)
        }
    }

    func loadConversations() async throws -> [Conversation] {
        // The payload is claimed in call order, THEN the call blocks — so two
        // overlapping loads resolve to the payloads their order implies.
        let payload = loadPayloads.isEmpty ? conversations : loadPayloads.removeFirst()
        while !loadGateIsOpen {
            try? await Task.sleep(for: .milliseconds(5))
        }
        return payload
    }
    /// One inbound message, id-matched to the fixture's `lastMessageID`, so a
    /// thread opened over this stub has something to mark read.
    func loadMessages(in conversationID: ConversationID) async throws -> [ChatMessage] {
        [ChatMessage(
            id: "\(conversationID.rawValue)-latest",
            senderID: ProfileID("peer-1"),
            body: "hi",
            createdAt: Date(timeIntervalSince1970: 0),
            isMine: false
        )]
    }
    func send(_ body: String, to conversationID: ConversationID, replyingTo replyToID: String?) async throws -> ChatMessage {
        ChatMessage(id: "m", senderID: ProfileID("me"), body: body, createdAt: Date(), isMine: true)
    }
    func markRead(_ conversationID: ConversationID, upTo messageID: String) async throws {
        markReadCalls.append((conversationID, messageID))
        if !markReadGateIsOpen {
            pendingMarkReads += 1
            while !markReadGateIsOpen {
                try? await Task.sleep(for: .milliseconds(5))
            }
            pendingMarkReads -= 1
        }
        if failingMarkReads.contains(conversationID) { throw StubError() }
        guard !ignoresMarkRead else { return }
        // Only THIS conversation's cursor moves — a write that lands for one
        // row must not quietly mark its neighbours read too.
        conversations = conversations.map { $0.id == conversationID ? $0.read() : $0 }
        requests = requests.map { $0.id == conversationID ? $0.read() : $0 }
    }
    func directConversation(with profileID: ProfileID) async throws -> ConversationID { ConversationID("dm") }
}

private struct StubError: Error {}

/// A clock a test can move, for the view models that take `now` as a closure.
/// A frozen one cannot express "…and then the viewer came back", which is the
/// only interesting thing about a watermark.
private final class MovableClock: @unchecked Sendable {
    var now: Date
    init(_ now: Date) { self.now = now }
}

private extension Conversation {
    /// The same conversation with its unread flag cleared, as a server that
    /// advanced the read cursor would report it.
    func read() -> Conversation {
        Conversation(
            id: id,
            title: title,
            lastMessage: lastMessage,
            lastActivityAt: lastActivityAt,
            otherMemberIDs: otherMemberIDs,
            lastMessageIsMine: lastMessageIsMine,
            lastMessageID: lastMessageID,
            isUnread: false
        )
    }
}

@MainActor
private final class SpyRouter: Router {
    private(set) var routes: [AppRoute] = []
    func route(to route: AppRoute) { routes.append(route) }
}

private actor StubSuggestions: SuggestionsProviding {
    var accounts: [SuggestedAccount]
    var shouldFailFollow = false
    /// The server asks rather than follows (a private profile, #1454).
    var asks = false
    private(set) var followed: [ProfileID] = []
    private(set) var unfollowed: [ProfileID] = []
    private(set) var withdrawn: [ProfileID] = []

    init(accounts: [SuggestedAccount] = [], shouldFailFollow: Bool = false, asks: Bool = false) {
        self.accounts = accounts
        self.shouldFailFollow = shouldFailFollow
        self.asks = asks
    }

    func suggestions(limit: Int) async throws -> [SuggestedAccount] { accounts }
    func follow(_ profileID: ProfileID) async throws -> FollowOutcome {
        if shouldFailFollow { throw StubError() }
        followed.append(profileID)
        return asks ? .requested : .following
    }
    func cancelFollowRequest(_ profileID: ProfileID) async throws {
        if shouldFailFollow { throw StubError() }
        withdrawn.append(profileID)
    }
    func unfollow(_ profileID: ProfileID) async throws {
        if shouldFailFollow { throw StubError() }
        unfollowed.append(profileID)
    }
}

private func account(
    _ id: String, reason: SuggestedAccount.Reason = .followsYou, isPrivate: Bool = false
) -> SuggestedAccount {
    SuggestedAccount(
        id: ProfileID(id),
        handle: id,
        displayName: "Name \(id)",
        avatarURL: nil,
        reason: reason,
        isPrivate: isPrivate
    )
}

// MARK: - Request partition

// MARK: - Row ordering

struct ConversationOrderingTests {
    private func order(_ conversations: [Conversation]) -> [String] {
        conversations.sorted(by: Conversation.isOrderedBefore).map(\.id.rawValue)
    }

    @Test func newestActivityComesFirst() {
        let older = conversation("older", activityAt: Date(timeIntervalSince1970: 100))
        let newer = conversation("newer", activityAt: Date(timeIntervalSince1970: 200))
        #expect(order([older, newer]) == ["newer", "older"])
        #expect(order([newer, older]) == ["newer", "older"])
    }

    /// The bug: ordering on the timestamp ALONE is a partial order, and
    /// Swift's sort is not stable — so equal activity let rows swap places
    /// between two identical loads. The id tie-break makes it total, and the
    /// result independent of the input order.
    @Test func equalActivityIsBrokenByIdAndIsInputOrderIndependent() {
        let shared = Date(timeIntervalSince1970: 100)
        let a = conversation("a", activityAt: shared)
        let b = conversation("b", activityAt: shared)
        let c = conversation("c", activityAt: shared)

        // Every permutation must land on the same answer.
        #expect(order([a, b, c]) == ["a", "b", "c"])
        #expect(order([c, b, a]) == ["a", "b", "c"])
        #expect(order([b, a, c]) == ["a", "b", "c"])
        #expect(order([c, a, b]) == ["a", "b", "c"])
    }

    @Test func conversationsWithNoActivitySinkButStayOrdered() {
        let active = conversation("active", activityAt: Date(timeIntervalSince1970: 100))
        let quietB = conversation("quiet-b", hasActivity: false)
        let quietA = conversation("quiet-a", hasActivity: false)
        #expect(order([quietB, active, quietA]) == ["active", "quiet-a", "quiet-b"])
    }
}

// MARK: - Catalog

@MainActor
struct InboxCatalogTests {
    /// ⚠️ Fixed-duration, and therefore a source of flakiness: it waits for the
    /// CLOCK, not for the work. 50ms was enough until it wasn't — on the first
    /// run after a build, four different tests in this file have been seen to
    /// fail with empty snapshots (the load simply had not landed yet), each
    /// passing on every re-run. The budget is now spread over several rounds,
    /// which covers the observed window with room to spare.
    ///
    /// Prefer `settle(until:)` for anything new: it waits for the condition the
    /// test is actually about, and returns as soon as it holds.
    private func pause() async {
        for _ in 0..<8 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// The Requests folder is the smaller half: failing to read it keeps the
    /// inbox on screen rather than failing the whole surface (#593).
    @Test func aRequestsFolderFailureKeepsTheInbox() async {
        let provider = StubInboxProvider(
            conversations: [conversation("active", peer: "friend")],
            requests: [conversation("request", peer: "stranger")]
        )
        await provider.setFailsRequests(true)
        let catalog = InboxCatalog(repository: provider)
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        #expect(latest?.phase == .loaded)
        #expect(latest?.active.map(\.id) == [ConversationID("active")])
        #expect(latest?.requests.isEmpty == true)
        _ = token
    }

    /// An inbox that failed offline says so; a server fault keeps "Couldn't
    /// load your messages." (#794).
    @Test(arguments: [
        (NetworkFailure.offline, FailureCopy.offline),
        (NetworkFailure.server(code: "unavailable"), "Couldn't load your messages."),
    ])
    func aFailedInboxIsWordedByWhyItFailed(failure: NetworkFailure, expected: String) async {
        let provider = StubInboxProvider(conversations: [conversation("active", peer: "friend")])
        await provider.setFailsInbox(true, failure: failure)
        let catalog = InboxCatalog(repository: provider)
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await settle(until: { @MainActor in
            if case .failed = latest?.phase { return true } else { return false }
        })

        #expect(latest?.phase == .failed(message: expected))
        _ = token
    }

    /// ⚠️ THE NETWORK COMES BACK, THE INBOX LOADS (#793): an inbox that failed
    /// while offline reloads on recovery, without a pull.
    ///
    /// ⚠️ ITS OWN MONITOR: the shared one is process-wide, and flipping it
    /// reloaded every store alive in the parallel suites.
    @Test func aFailedInboxReloadsWhenTheNetworkReturns() async {
        let provider = StubInboxProvider(conversations: [conversation("active", peer: "friend")])
        await provider.setFailsInbox(true)
        let monitor = ConnectivityMonitor(offlineGrace: 0)
        let catalog = InboxCatalog(repository: provider)
        catalog.connectivity = monitor
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await settle(until: { @MainActor in
            if case .failed = latest?.phase { return true } else { return false }
        })
        #expect(latest?.phase == .failed(message: "Couldn't load your messages."))

        await provider.setFailsInbox(false)
        monitor.report(online: false)
        monitor.report(online: true)
        await settle(until: { @MainActor in latest?.phase == .loaded })

        #expect(latest?.phase == .loaded)
        #expect(latest?.active.map(\.id) == [ConversationID("active")])
        _ = token
    }

    /// Replying answers a request: it leaves Requests for the inbox at once,
    /// as the server's next load will file it.
    @Test func replyingToARequestMovesItToTheInbox() async {
        let catalog = InboxCatalog(repository: StubInboxProvider(
            conversations: [conversation("active", peer: "friend")],
            requests: [conversation("request", peer: "stranger", activityAt: Date(timeIntervalSince1970: 10))]
        ))
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.recordSentMessage(
            ChatMessage(id: "m", senderID: ProfileID("me"), body: "hey", createdAt: Date(timeIntervalSince1970: 20), isMine: true),
            in: ConversationID("request")
        )

        #expect(latest?.active.map(\.id) == [ConversationID("request"), ConversationID("active")])
        #expect(latest?.requests.isEmpty == true)
        _ = token
    }

    @Test func loadReadsTheInboxAndTheRequestsFolders() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("active", peer: "friend", lastMessageIsMine: false)
            ], requests: [
                conversation("request", peer: "stranger")
            ])
        )
        var snapshots: [InboxCatalog.Snapshot] = []
        let token = catalog.observe { snapshots.append($0) }
        catalog.reload()
        await pause()

        #expect(snapshots.last?.active.map(\.id) == [ConversationID("active")])
        #expect(snapshots.last?.requests.map(\.id) == [ConversationID("request")])
        _ = token
    }

    @Test func acceptingARequestMovesItIntoTheActiveInbox() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("request", peer: "stranger")
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.accept(ConversationID("request"))
        #expect(latest?.active.map(\.id) == [ConversationID("request")])
        #expect(latest?.requests.isEmpty == true)
        _ = token
    }

    @Test func decliningARequestRemovesItFromBothLists() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("request", peer: "stranger")
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.decline(ConversationID("request"))
        #expect(latest?.active.isEmpty == true)
        #expect(latest?.requests.isEmpty == true)
        _ = token
    }

    /// Unread is a PROJECTION of the active list, not a separate one — so it
    /// inherits pin ordering and can never contain a request.
    /// The back-navigation flash: opening a thread starts a load (via the
    /// read report), popping starts another, and the first is cancelled.
    /// Cancellation is best-effort — the cancelled load can still resolve to a
    /// TRUNCATED inbox, because hydration skips conversations whose requests
    /// failed. Publishing that produced the half-state: badges at zero, one
    /// row, then everything snapping back.
    ///
    /// A superseded load must publish nothing at all.
    @Test func aSupersededLoadNeverPublishesItsTruncatedResult() async {
        let full = [
            conversation("a", peer: "friend"),
            conversation("b", peer: "friend"),
            conversation("c", peer: "friend", isUnread: true)
        ]
        let provider = StubInboxProvider(conversations: full)
        // The first (soon-superseded) load resolves to a single row.
        await provider.setLoadPayloads([[conversation("a", peer: "friend")], full])
        await provider.setLoadGate(open: false)
        let catalog = InboxCatalog(
            repository: provider
        )
        var loadedCounts: [Int] = []
        var loadedUnreadCounts: [Int] = []
        let token = catalog.observe { snapshot in
            guard snapshot.phase == .loaded else { return }
            loadedCounts.append(snapshot.active.count)
            loadedUnreadCounts.append(snapshot.unreadIDs.count)
        }

        catalog.reload()   // load A — claims the truncated payload
        catalog.reload()   // supersedes A; load B claims the full one
        await provider.setLoadGate(open: true)
        await pause()

        #expect(!loadedCounts.isEmpty)
        // The one-row inbox never reached anybody.
        #expect(loadedCounts.allSatisfy { $0 == 3 })
        #expect(loadedUnreadCounts.allSatisfy { $0 == 1 })
    _ = token
    }

    /// A sign-out (or another account) forgets the inbox at once: rows, pins
    /// and the loaded phase all go, so the next viewer never sees them.
    @Test func resetForgetsThePreviousViewersInbox() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [conversation("a", peer: "friend")])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()
        catalog.togglePin(ConversationID("a"))
        #expect(latest?.active.map(\.id) == [ConversationID("a")])

        catalog.reset()

        #expect(latest == InboxCatalog.Snapshot())
        _ = token
    }

    /// A load still in flight when the viewer changes belongs to the previous
    /// viewer: it must never land.
    @Test func aLoadInFlightAtResetNeverLands() async {
        let provider = StubInboxProvider(conversations: [conversation("a", peer: "friend")])
        await provider.setLoadGate(open: false)
        let catalog = InboxCatalog(
            repository: provider
        )
        var loaded = false
        let token = catalog.observe { if $0.phase == .loaded { loaded = true } }
        catalog.reload()

        catalog.reset()
        await provider.setLoadGate(open: true)
        await pause()

        #expect(!loaded)
        #expect(catalog.snapshot.active.isEmpty)
        _ = token
    }

    /// A reload over a populated inbox must not blank it first — the rows and
    /// the badge counts stay put for the whole fetch, which is what keeps a
    /// pop transition stable.
    @Test func aReloadKeepsTheCurrentRowsUntilTheNewOnesArrive() async {
        let provider = StubInboxProvider(conversations: [
            conversation("a", peer: "friend"),
            conversation("b", peer: "friend", isUnread: true)
        ], requests: [
            conversation("r1", peer: "stranger")
        ])
        let catalog = InboxCatalog(
            repository: provider
        )
        catalog.reload()
        await pause()

        var observed: [(active: Int, unread: Int, requests: Int)] = []
        let token = catalog.observe { snapshot in
            observed.append((snapshot.active.count, snapshot.unreadIDs.count, snapshot.requests.count))
        }
        await provider.setLoadGate(open: false)
        catalog.reload()
        await pause() // mid-flight: the fetch has not returned

        #expect(observed.allSatisfy { $0 == (2, 1, 1) })
        await provider.setLoadGate(open: true)
        await pause()
        #expect(observed.last! == (2, 1, 1))
        _ = token
    }

    /// Unread spans BOTH partitions. It was active-only while unread was a
    /// question only the All list asked; the Requests rows now wear the same
    /// bold preview and avatar count, and a request nobody has opened is unread
    /// by exactly the same test.
    @Test func unreadCoversRequestsAsWellAsActiveConversations() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("read", peer: "friend"),
                conversation("unread", peer: "friend", isUnread: true)
            ], requests: [
                conversation("unread-request", peer: "stranger", isUnread: true)
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        #expect(latest?.active.map(\.id) == [ConversationID("read"), ConversationID("unread")])
        #expect(latest?.requests.map(\.id) == [ConversationID("unread-request")])
        #expect(latest?.unreadIDs == [ConversationID("unread"), ConversationID("unread-request")])
        _ = token
    }

    /// The bug this covers: the inbox used to learn a thread had been read
    /// only by reloading on appear, which races the thread screen's own
    /// `markRead`. Pop back before that write lands — or run on a network
    /// slower than a mock — and the reload returns PRE-write state, so the
    /// row sits in Unread until something reloads again.
    ///
    /// Simulated here by a repository whose reads keep reporting the stale
    /// truth: the row must still leave Unread the moment the thread reports
    /// its cursor moved.
    @Test func aThreadReportingItsReadCursorLeavesUnreadEvenIfTheNextLoadIsStale() async {
        let provider = StubInboxProvider(conversations: [
            conversation("u1", peer: "friend", isUnread: true),
            conversation("u2", peer: "friend", isUnread: true)
        ])
        // The server hasn't caught up: every load still says both are unread.
        await provider.setIgnoresMarkRead(true)
        let catalog = InboxCatalog(
            repository: provider
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()
        #expect(latest?.unreadIDs.count == 2)

        // The thread screen reports that it moved the cursor.
        catalog.markRead(ConversationID("u1"))

        #expect(latest?.unreadIDs == [ConversationID("u2")])
        // And the row it left is still a conversation — only its unread state
        // changed.
        #expect(latest?.active.count == 2)

        // The confirming reload lands; the row must not reappear just because
        // this stub never advances its cursors.
        await pause()
        #expect(latest?.unreadIDs == [ConversationID("u2")])
        _ = token
    }

    /// The audit, as an executable spec: EVERY inbox action lands on the very
    /// next line, with no `await` in between.
    ///
    /// That is what makes a back swipe safe — the list underneath is already
    /// right, so the reveal has nothing left to update. A regression here
    /// (someone routing an action through a network round trip first) brings
    /// the post-animation jump straight back.
    @Test func everyInboxActionLandsSynchronously() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("a", peer: "friend"),
                conversation("b", peer: "friend"),
                conversation("unread", peer: "friend", isUnread: true)
            ], requests: [
                conversation("r1", peer: "stranger"),
                conversation("r2", peer: "stranger")
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        // Pin: reorders the active list, immediately.
        catalog.togglePin(ConversationID("b"))
        #expect(latest?.active.first?.id == ConversationID("b"))
        #expect(latest?.pinned.contains(ConversationID("b")) == true)

        catalog.togglePin(ConversationID("b"))
        #expect(latest?.active.first?.id == ConversationID("a"))

        // Mute: flags without reordering, immediately.
        catalog.toggleMute(ConversationID("a"))
        #expect(latest?.muted.contains(ConversationID("a")) == true)

        // Accept a request: leaves Requests and joins All, immediately.
        catalog.accept(ConversationID("r1"))
        #expect(latest?.requests.map(\.id) == [ConversationID("r2")])
        #expect(latest?.active.contains { $0.id == ConversationID("r1") } == true)

        // Refuse: leaves both lists, immediately.
        catalog.decline(ConversationID("r2"))
        #expect(latest?.requests.isEmpty == true)

        // Read: leaves Unread, immediately.
        catalog.markRead(ConversationID("unread"))
        #expect(latest?.unreadIDs.isEmpty == true)

        // Delete: leaves the inbox, immediately.
        catalog.delete([ConversationID("a")])
        #expect(latest?.active.contains { $0.id == ConversationID("a") } == false)
        _ = token
    }

    /// Sending changes the row's preview, time AND position. It was the one
    /// action with no optimistic path — the catalog only learned of it by
    /// reloading, so the list underneath a thread stayed stale until a fetch
    /// completed, which on any real network is after the swipe has finished.
    @Test func aSentMessageUpdatesItsRowImmediatelyAndHoistsIt() async {
        let older = Date(timeIntervalSince1970: 0)
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("top", peer: "friend"),
                conversation("bottom", peer: "friend", isUnread: true)
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()
        #expect(latest?.active.map(\.id) == [ConversationID("top"), ConversationID("bottom")])

        catalog.recordSentMessage(
            ChatMessage(
                id: "sent-1",
                senderID: ProfileID("me"),
                body: "on my way",
                createdAt: older.addingTimeInterval(500),
                isMine: true
            ),
            in: ConversationID("bottom")
        )

        // Same turn: hoisted, preview replaced, and no longer unread — you
        // cannot have unread mail from yourself.
        let rows = latest?.active ?? []
        #expect(rows.map(\.id) == [ConversationID("bottom"), ConversationID("top")])
        #expect(rows.first?.lastMessage == "on my way")
        #expect(rows.first?.lastMessageIsMine == true)
        #expect(latest?.unreadIDs.isEmpty == true)
        _ = token
    }

    @Test func aSentMessageInAnUnknownConversationIsIgnored() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [conversation("a", peer: "friend")])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.recordSentMessage(
            ChatMessage(id: "x", senderID: ProfileID("me"), body: "hi", createdAt: Date(), isMine: true),
            in: ConversationID("not-in-the-inbox")
        )

        #expect(latest?.active.map(\.id) == [ConversationID("a")])
        _ = token
    }

    /// The inbox must be correct *underneath* the thread, not after it closes.
    /// A back swipe reveals the list progressively, so a change that lands
    /// once the transition ends is a visible jump — the read has to be
    /// applied before the server write is even attempted.
    @Test func theInboxIsUpdatedBeforeTheServerWriteIsAttempted() async {
        let provider = StubInboxProvider(conversations: [
            conversation("u1", peer: "friend", isUnread: true),
            conversation("u2", peer: "friend", isUnread: true)
        ])
        await provider.setMarkReadGate(open: false) // the write cannot complete
        let catalog = InboxCatalog(
            repository: provider
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        let viewModel = ConversationViewModel(conversationID: ConversationID("u1"), repository: provider)
        viewModel.onDidMarkRead = { catalog.markRead($0) }
        viewModel.onMarkReadDidFail = { catalog.markReadDidFail($0) }
        viewModel.viewDidLoad()
        await pause()

        // The write is still blocked, yet the row is already gone.
        #expect(await provider.markReadIsPending)
        #expect(latest?.unreadIDs == [ConversationID("u2")])
        await provider.setMarkReadGate(open: true)
        _ = token
    }

    /// And if that write then fails, the row comes back — the optimism is
    /// bounded, not blind.
    @Test func aThreadWhoseWriteFailsPutsItsRowBack() async {
        let provider = StubInboxProvider(conversations: [conversation("u1", peer: "friend", isUnread: true)])
        await provider.setMarkReadFailure(for: ConversationID("u1"))
        let catalog = InboxCatalog(
            repository: provider
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        let viewModel = ConversationViewModel(conversationID: ConversationID("u1"), repository: provider)
        viewModel.onDidMarkRead = { catalog.markRead($0) }
        viewModel.onMarkReadDidFail = { catalog.markReadDidFail($0) }
        viewModel.viewDidLoad()
        await pause()

        #expect(latest?.unreadIDs == [ConversationID("u1")])
        _ = token
    }

    /// Reading the last unread conversation empties the projection, which is
    /// what makes the Unread tab disappear.
    @Test func readingTheLastUnreadConversationEmptiesTheProjection() async {
        let provider = StubInboxProvider(conversations: [conversation("u1", peer: "friend", isUnread: true)])
        await provider.setIgnoresMarkRead(true)
        let catalog = InboxCatalog(
            repository: provider
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.markRead(ConversationID("u1"))
        await pause()

        #expect(latest?.unreadIDs.isEmpty == true)
        _ = token
    }

    /// Reporting the same conversation twice (thread reloads, then a send)
    /// must not thrash the list or re-emit endlessly.
    @Test func reportingTheSameReadTwiceIsIdempotent() async {
        let provider = StubInboxProvider(conversations: [conversation("u1", peer: "friend", isUnread: true)])
        await provider.setIgnoresMarkRead(true)
        let catalog = InboxCatalog(
            repository: provider
        )
        var emissions = 0
        let token = catalog.observe { _ in emissions += 1 }
        catalog.reload()
        await pause()
        let before = emissions

        catalog.markRead(ConversationID("u1"))
        catalog.markRead(ConversationID("u1"))
        await pause()

        // One projection for the change, plus the confirming reload's own.
        #expect(emissions - before <= 2)
        _ = token
    }

    /// Toggling to the Requests tab must not reshuffle it. The rows here all
    /// share a timestamp — the degenerate case the mock's own seeds hit — so
    /// order rests entirely on the tie-break, and the repository is free to
    /// hand back a different arrangement each load.
    @Test func requestOrderIsIdenticalAcrossReloads() async {
        let shared = Date(timeIntervalSince1970: 500)
        let provider = StubInboxProvider(conversations: [], requests: [
            conversation("r-c", peer: "stranger-c", activityAt: shared),
            conversation("r-a", peer: "stranger-a", activityAt: shared),
            conversation("r-b", peer: "stranger-b", activityAt: shared)
        ])
        let catalog = InboxCatalog(repository: provider)
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }

        catalog.reload()
        await pause()
        let firstOrder = latest?.requests.map(\.id)
        #expect(firstOrder == [ConversationID("r-a"), ConversationID("r-b"), ConversationID("r-c")])

        // Each reload stands in for a return to the tab. The load is handed
        // the rows in a DIFFERENT arrangement every time; the projection must
        // not care.
        for arrangement in [["r-b", "r-c", "r-a"], ["r-c", "r-a", "r-b"], ["r-a", "r-c", "r-b"]] {
            await provider.setConversations(arrangement.map {
                conversation($0, peer: "stranger-\($0.suffix(1))", activityAt: shared)
            })
            catalog.reload()
            await pause()
            #expect(latest?.requests.map(\.id) == firstOrder)
        }
        _ = token
    }

    @Test func pinningHoistsWithinTheActiveListOnly() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("c1", peer: "friend"), conversation("c2", peer: "friend")
            ])
        )
        var latest: InboxCatalog.Snapshot?
        let token = catalog.observe { latest = $0 }
        catalog.reload()
        await pause()

        catalog.togglePin(ConversationID("c2"))
        #expect(latest?.active.map(\.id) == [ConversationID("c2"), ConversationID("c1")])
        #expect(catalog.isPinned(ConversationID("c2")))
        _ = token
    }
}

// MARK: - Surfaces sharing one catalog

@MainActor
struct InboxSurfaceViewModelTests {
    /// ⚠️ Fixed-duration, and therefore a source of flakiness: it waits for the
    /// CLOCK, not for the work. 50ms was enough until it wasn't — on the first
    /// run after a build, four different tests in this file have been seen to
    /// fail with empty snapshots (the load simply had not landed yet), each
    /// passing on every re-run. The budget is now spread over several rounds,
    /// which covers the observed window with room to spare.
    ///
    /// Prefer `settle(until:)` for anything new: it waits for the condition the
    /// test is actually about, and returns as soon as it holds.
    private func pause() async {
        for _ in 0..<8 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// The whole point of the shared catalog: one load, two projections, and a
    /// decision on one surface lands on the other with no refetch.
    @Test func acceptingInRequestsPublishesToTheConversationList() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("request", peer: "stranger")
            ])
        )
        let list = ConversationListViewModel(catalog: catalog)
        let requests = MessageRequestsViewModel(catalog: catalog)
        var listPhase: ConversationListViewModel.Phase?
        var requestsPhase: MessageRequestsViewModel.Phase?
        list.onPhaseChange = { listPhase = $0 }
        requests.onPhaseChange = { requestsPhase = $0 }

        list.viewWillAppear()
        await pause()
        #expect(listPhase == .empty)
        guard case .content(let pending) = requestsPhase else {
            Issue.record("expected a pending request, got \(String(describing: requestsPhase))")
            return
        }
        #expect(pending.map(\.id) == [ConversationID("request")])

        requests.accept(ConversationID("request"))
        guard case .content(let rows) = listPhase else {
            Issue.record("expected content, got \(String(describing: listPhase))")
            return
        }
        #expect(rows.map(\.id) == [ConversationID("request")])
        #expect(requestsPhase == .empty)
    }

    /// Unread is marked IN the All list, not split into a tab: the rows stay
    /// put and carry a flag. That flag is what the row's avatar badge and bold
    /// text are drawn from — it is NOT what the tab badge counts, which is
    /// arrivals since the last visit (`InboxTabWatermark`).
    @Test func unreadRowsAreFlaggedInPlace() async {
        let provider = StubInboxProvider(conversations: [
            conversation("read", peer: "friend"),
            conversation("unread", peer: "friend", isUnread: true)
        ])
        let catalog = InboxCatalog(
            repository: provider
        )
        let list = ConversationListViewModel(catalog: catalog)
        var phase: ConversationListViewModel.Phase?
        list.onPhaseChange = { phase = $0 }

        list.viewWillAppear()
        await pause()

        guard case .content(let rows) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        // Both rows are present; only one is flagged.
        #expect(rows.map(\.id) == [ConversationID("read"), ConversationID("unread")])
        #expect(rows.map(\.isUnread) == [false, true])
    }

    /// Reading it clears the flag and the count without removing the row —
    /// the conversation never leaves the list it was always in.
    @Test func readingAConversationClearsItsFlagButKeepsTheRow() async {
        let provider = StubInboxProvider(conversations: [
            conversation("a", peer: "friend", isUnread: true),
            conversation("b", peer: "friend", isUnread: true)
        ])
        let catalog = InboxCatalog(
            repository: provider
        )
        let list = ConversationListViewModel(catalog: catalog)
        var phase: ConversationListViewModel.Phase?
        list.onPhaseChange = { phase = $0 }
        list.viewWillAppear()
        await pause()

        catalog.markRead(ConversationID("a"))

        guard case .content(let rows) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(rows.count == 2)
        #expect(rows.map(\.isUnread) == [false, true])
    }

    /// The Requests badge counts NEW REQUESTS (#2171, the owner 2026-11-07;
    /// it counted their messages, #1210): two requests of 3 and 2 messages
    /// are 2, falling by one as a request is opened; a reload leaves it be.
    @Test func theRequestsBadgeCountsRequestsAndFallsAsTheyAreRead() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("r1", peer: "a", isUnread: true, unreadCount: 3),
                conversation("r2", peer: "b", isUnread: true, unreadCount: 2)
            ])
        )
        let requests = MessageRequestsViewModel(
            catalog: catalog, now: { Date(timeIntervalSince1970: -1) }
        )
        var counts: [Int] = []
        requests.onNewCountChange = { counts.append($0) }
        requests.refresh()
        await pause()
        #expect(counts == [2], "the badge counted messages, not requests")
        #expect(requests.newCount == 2)

        catalog.markRead(ConversationID("r1"))
        #expect(requests.newCount == 1, "opening r1 left it on the badge")

        requests.refresh()
        await pause()
        #expect(requests.newCount == 1)
    }

    /// The Chats badge is the same count: unread messages, falling as a
    /// conversation is read (#1210). It used to count the conversations new
    /// since the visit — 3 on a tab holding 4 unread messages.
    @Test func theChatsBadgeCountsUnreadMessagesAndFallsAsTheyAreRead() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [
                conversation("c1", peer: "a", isUnread: true, unreadCount: 2),
                conversation("c2", peer: "b", isUnread: true, unreadCount: 1),
                conversation("c3", peer: "c", isUnread: true, unreadCount: 1),
                conversation("c4", peer: "d")
            ], requests: [])
        )
        let chats = ConversationListViewModel(catalog: catalog, now: { Date(timeIntervalSince1970: -1) })
        chats.refresh()
        await pause()
        #expect(chats.newCount == 4)

        catalog.markRead(ConversationID("c1"))
        #expect(chats.newCount == 2)
        #expect(MessagesCategory.all.title == "Chats")
    }

    /// The badge and the NEW MARK are the watermark's answer — what arrived
    /// since the app opened — and nothing in the session takes either away
    /// (#2292: the mark is carried on the row, not a section).
    ///
    /// ⚠️ Deliberately not asserted through `isUnread`. That flag is the READ
    /// CURSOR, the same as on the All list, so a request the fixtures never
    /// marked unread is not bold — and whether a row is new is a different
    /// question with a different answer.
    @Test func theNewMarkSurvivesWhileTheTabIsOpen() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("r1", peer: "a"),
                conversation("r2", peer: "b")
            ])
        )
        let clock = MovableClock(Date(timeIntervalSince1970: -1))
        let requests = MessageRequestsViewModel(catalog: catalog, now: { clock.now })
        var phase: MessageRequestsViewModel.Phase?
        requests.onPhaseChange = { phase = $0 }
        requests.refresh()
        await pause()

        guard case .content(let rows) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        // Nothing unread in these fixtures: no badge (#1210), the rows still
        // the arrivals'.
        #expect(requests.newCount == 0)
        #expect(rows.map(\.isNew) == [true, true])

        // Time passes, the tab reloads: still new for the session.
        clock.now = Date(timeIntervalSince1970: 10_000)
        requests.refresh()
        await pause()
        guard case .content(let later) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(later.map(\.isNew) == [true, true], "the session retired a new mark")
    }

    /// Opening a request is what un-bolds it: the thread moves the read cursor,
    /// the catalog drops it from the unread set, and the row comes back plain
    /// with no count on its avatar — exactly what an All row does.
    @Test func readingARequestClearsItsBoldPreviewAndCount() async {
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("r1", peer: "a", isUnread: true, unreadCount: 3),
                conversation("r2", peer: "b", isUnread: true, unreadCount: 2)
            ])
        )
        let requests = MessageRequestsViewModel(catalog: catalog)
        var phase: MessageRequestsViewModel.Phase?
        requests.onPhaseChange = { phase = $0 }
        requests.refresh()
        await pause()

        guard case .content(let before) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(before.map(\.isUnread) == [true, true])
        #expect(before.map(\.unreadCount) == [3, 2])

        // What the thread screen reports when it is opened.
        catalog.markRead(ConversationID("r1"))

        guard case .content(let after) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(after.map(\.isUnread) == [false, true])
        #expect(after.map(\.unreadCount) == [0, 2])
        // The row stays put: reading it is not the same as it never arriving.
        #expect(after.map(\.id) == before.map(\.id))

        // ⚠️ And because it stays put, the LIST has to be told. The row's id is
        // unchanged, so the diff between these two states is empty and a
        // diffable list re-renders nothing unless the changed row is named. A
        // correct projection that never reaches the cell is the bug this half
        // of the round trip exists to catch — it is what actually shipped on
        // Requests while every model-level assertion above passed.
        let previous = Dictionary(uniqueKeysWithValues: before.map { ($0.id, $0) })
        #expect(
            InboxRowDiff.changedRows(in: after, against: previous) == [ConversationID("r1")]
        )
    }

    @Test func anUnchangedRowIsNotReRendered() {
        let rows = [displayModel("r1", isUnread: true), displayModel("r2", isUnread: false)]
        let previous = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        #expect(InboxRowDiff.changedRows(in: rows, against: previous).isEmpty)
        // A row the list has never shown is inserted by the diff, not
        // reconfigured — asking for both is a UIKit exception waiting to happen.
        let arrival = rows + [displayModel("r3", isUnread: true)]
        #expect(InboxRowDiff.changedRows(in: arrival, against: previous).isEmpty)
    }

    @Test func openingARequestRoutesToItsThread() async {
        let router = SpyRouter()
        let catalog = InboxCatalog(
            repository: StubInboxProvider(conversations: [], requests: [
                conversation("r1", peer: "a")
            ])
        )
        let requests = MessageRequestsViewModel(catalog: catalog, router: router)
        requests.refresh()
        await pause()

        requests.didSelect(ConversationID("r1"))
        #expect(router.routes == [.conversation(ConversationID("r1"))])
    }
}

// MARK: - Suggestions

@MainActor
struct SuggestionsViewModelTests {
    /// ⚠️ Fixed-duration, and therefore a source of flakiness: it waits for the
    /// CLOCK, not for the work. 50ms was enough until it wasn't — on the first
    /// run after a build, four different tests in this file have been seen to
    /// fail with empty snapshots (the load simply had not landed yet), each
    /// passing on every re-run. The budget is now spread over several rounds,
    /// which covers the observed window with room to spare.
    ///
    /// Prefer `settle(until:)` for anything new: it waits for the condition the
    /// test is actually about, and returns as soon as it holds.
    private func pause() async {
        for _ in 0..<8 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    @Test func loadIsPerformedOnceOnFirstActivation() async {
        let repository = StubSuggestions(accounts: [account("p1")])
        let viewModel = SuggestionsViewModel(repository: repository)
        var phases: [SuggestionsViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }

        viewModel.loadIfNeeded()
        await pause()
        viewModel.loadIfNeeded()
        await pause()

        #expect(phases.count == 1)
        guard case .content(let rows) = phases.last else {
            Issue.record("expected content, got \(String(describing: phases.last))")
            return
        }
        #expect(rows.map(\.id) == [ProfileID("p1")])
        #expect(rows[0].reasonText == "Follows you")
    }

    @Test func followFlipsImmediatelyAndReachesTheRepository() async {
        let repository = StubSuggestions(accounts: [account("p1")])
        let viewModel = SuggestionsViewModel(repository: repository)
        var phases: [SuggestionsViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.loadIfNeeded()
        await pause()

        viewModel.toggleFollow(ProfileID("p1"))
        // Asserted before any await: an optimistic button doesn't wait.
        guard case .content(let rows) = phases.last else {
            Issue.record("expected content")
            return
        }
        #expect(rows[0].isFollowing)

        await pause()
        #expect(await repository.followed == [ProfileID("p1")])
    }

    @Test func aFailedFollowRollsTheRowBack() async {
        let repository = StubSuggestions(accounts: [account("p1")], shouldFailFollow: true)
        let viewModel = SuggestionsViewModel(repository: repository)
        var phases: [SuggestionsViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.loadIfNeeded()
        await pause()

        viewModel.toggleFollow(ProfileID("p1"))
        await pause()

        guard case .content(let rows) = phases.last else {
            Issue.record("expected content")
            return
        }
        #expect(!rows[0].isFollowing)
        #expect(!viewModel.isFollowing(ProfileID("p1")))
    }

    /// ⚠️ A DOUBLE TAP IS ONE FOLLOW (#802). The second tap used to send an
    /// unfollow racing the follow on the wire; while a profile's change is on
    /// its way, another tap on it is ignored.
    @Test func aDoubleTapIsIgnoredWhileTheFollowIsOnItsWay() async {
        let repository = StubSuggestions(accounts: [account("p1")])
        let viewModel = SuggestionsViewModel(repository: repository)
        viewModel.loadIfNeeded()
        await pause()

        #expect(viewModel.toggleFollow(ProfileID("p1")), "a follow is on (#1886)")
        #expect(!viewModel.toggleFollow(ProfileID("p1")), "an ignored tap plays nothing")
        // Asserted before any await: the second tap changed nothing.
        #expect(viewModel.isFollowing(ProfileID("p1")), "the second tap undid the follow")

        await pause()
        #expect(await repository.followed == [ProfileID("p1")])
        #expect(await repository.unfollowed.isEmpty, "the second tap reached the server")
    }

    /// ⚠️ A PRIVATE PROFILE IS ASKED (#1454): its row reads Requested from
    /// the tap — never Following — and stays so once the server asked.
    @Test func aPrivateSuggestionReadsRequestedNotFollowing() async {
        let repository = StubSuggestions(accounts: [account("p1", isPrivate: true)], asks: true)
        let viewModel = SuggestionsViewModel(repository: repository)
        var phases: [SuggestionsViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.loadIfNeeded()
        await pause()

        viewModel.toggleFollow(ProfileID("p1"))
        guard case .content(let rows) = phases.last else {
            Issue.record("expected content")
            return
        }
        #expect(rows[0].isRequested && !rows[0].isFollowing, "the tap read Following on a private profile")

        await pause()
        #expect(await repository.followed == [ProfileID("p1")])
        #expect(viewModel.isRequested(ProfileID("p1")) && !viewModel.isFollowing(ProfileID("p1")))
    }

    /// The server's answer wins over the row's guess: a profile the
    /// suggestion did not mark private, but the server asked for (or a
    /// request already pending, SGR-1005), ends on Requested.
    @Test func aRequestTheServerAnsweredEndsOnRequested() async {
        let repository = StubSuggestions(accounts: [account("p1")], asks: true)
        let viewModel = SuggestionsViewModel(repository: repository)
        viewModel.loadIfNeeded()
        await pause()

        viewModel.toggleFollow(ProfileID("p1"))
        await pause()
        #expect(viewModel.isRequested(ProfileID("p1")), "an ask read as a follow")
        #expect(!viewModel.isFollowing(ProfileID("p1")))
    }

    /// A tap on Requested withdraws it, as the profile's button does.
    @Test func aTapOnRequestedWithdrawsTheRequest() async {
        let repository = StubSuggestions(accounts: [account("p1", isPrivate: true)], asks: true)
        let viewModel = SuggestionsViewModel(repository: repository)
        viewModel.loadIfNeeded()
        await pause()
        // A request turns the follow on (`toggleOn`, #1886); its withdrawal
        // is silent.
        #expect(viewModel.toggleFollow(ProfileID("p1")))
        await pause()

        #expect(!viewModel.toggleFollow(ProfileID("p1")))
        #expect(!viewModel.isRequested(ProfileID("p1")), "the withdrawal waited on the network")
        await pause()
        #expect(await repository.withdrawn == [ProfileID("p1")])
        #expect(!viewModel.isRequested(ProfileID("p1")) && !viewModel.isFollowing(ProfileID("p1")))
    }

    /// A refused follow rolls back AND says so (#802), naming the account.
    @Test func aFailedFollowSaysSo() async {
        let repository = StubSuggestions(accounts: [account("p1")], shouldFailFollow: true)
        let viewModel = SuggestionsViewModel(repository: repository)
        var failures: [String] = []
        viewModel.onFollowFailure = { failures.append($0) }
        viewModel.loadIfNeeded()
        await pause()

        viewModel.toggleFollow(ProfileID("p1"))
        #expect(failures.isEmpty, "the failure was said before the server answered")
        await pause()

        #expect(failures == ["Couldn't follow @p1"])
        #expect(!viewModel.isFollowing(ProfileID("p1")))
        // The profile is free again: a retry goes through to the server.
        viewModel.toggleFollow(ProfileID("p1"))
        #expect(viewModel.isFollowing(ProfileID("p1")), "the retry was ignored")
    }

    @Test func dismissingRemovesTheRowAndEmptiesTheSurface() async {
        let viewModel = SuggestionsViewModel(repository: StubSuggestions(accounts: [account("p1")]))
        var phases: [SuggestionsViewModel.Phase] = []
        viewModel.onPhaseChange = { phases.append($0) }
        viewModel.loadIfNeeded()
        await pause()

        viewModel.dismiss(ProfileID("p1"))
        #expect(phases.last == .empty)
    }

    @Test func messagingASuggestionRoutesStraightToTheThread() async {
        let router = SpyRouter()
        let viewModel = SuggestionsViewModel(
            repository: StubSuggestions(accounts: [account("p1")]), router: router
        )
        viewModel.loadIfNeeded()
        await pause()

        viewModel.message(ProfileID("p1"))
        viewModel.didSelect(ProfileID("p1"))
        // The DM route carries the row's identity: the thread is pushed before
        // its conversation is known to exist, so the header has nothing else to
        // render from until the find-or-create lands.
        #expect(router.routes == [
            .messageUser(ProfileID("p1"), stub: ProfileIdentityStub(handle: "p1", displayName: "Name p1")),
            // The row's identity on the profile route too (#1860).
            .profile(ProfileID("p1"), stub: ProfileIdentityStub(handle: "p1", displayName: "Name p1"))
        ])
    }
}

// MARK: - Request row content

@MainActor
struct MessageRequestCellTests {
    private func model(
        preview: String,
        title: String = "Ava Moreau",
        hasActivity: Bool = true,
        activityAt: Date = Date(timeIntervalSince1970: 0)
    ) -> ConversationDisplayModel {
        ConversationDisplayModel(
            conversation: Conversation(
                id: ConversationID("c1"),
                title: title,
                lastMessage: preview,
                lastActivityAt: hasActivity ? activityAt : nil,
                otherMemberIDs: [ProfileID("peer-1")]
            ),
            now: activityAt.addingTimeInterval(3600)
        )
    }

    @Test func aRequestWithAMessageShowsIt() {
        #expect(MessageRequestCell.previewText(for: model(preview: "Any chance you sell prints?"))
            == "Any chance you sell prints?")
    }

    /// A request usually IS its first message. With nothing to show, the row
    /// says what it is rather than leaving the second line blank — the
    /// two-line silhouette is fixed, so an empty preview would read as a
    /// rendering bug.
    @Test func aRequestWithNoMessageStillFillsItsSecondLine() {
        #expect(MessageRequestCell.previewText(for: model(preview: "")) == "Wants to send you a message")
    }

    /// The timestamp reads as part of the name phrase ("Ava Moreau · 1h"), so
    /// it carries its own separator.
    /// The age is the minute clock's (#3028), read against now.
    @Test func theTimestampCarriesItsSeparator() {
        let cell = MessageRequestCell(style: .default, reuseIdentifier: nil)
        cell.configure(with: model(preview: "hi", activityAt: Date().addingTimeInterval(-3600)))
        #expect(cell.debugTimeText == "· 1h")
    }

    /// With no activity there is no timestamp — and therefore no orphaned
    /// separator dangling after the name.
    @Test func aConversationWithNoActivityHasNoTimestampAtAll() {
        let cell = MessageRequestCell(style: .default, reuseIdentifier: nil)
        cell.configure(with: model(preview: "hi", hasActivity: false))
        #expect(cell.debugTimeText == nil)
    }
}

// MARK: - One list per tab (#2292)

/// ONE LIST PER TAB (#2292, the owner 2026-11-11): no New / Recent sections
/// on Chats or on Requests. The watermark that split them now decides only
/// the ink of a row's unread count — the primary on a row new since the
/// visit and not muted, a neutral grey on every other unread row — and the
/// tab badges keep their own counts.
@MainActor
struct InboxOneListTests {
    private func pause() async {
        for _ in 0..<8 {
            await Task.yield()
            try? await Task.sleep(for: .milliseconds(25))
        }
    }

    /// The visit opened at 500: rows after it are new, rows before are not.
    private nonisolated static let opened = Date(timeIntervalSince1970: 500)

    private static func at(_ seconds: TimeInterval) -> Date { Date(timeIntervalSince1970: seconds) }

    /// Two new conversations and two older ones, newest first; one of each
    /// unread.
    private func chatsCatalog() -> InboxCatalog {
        InboxCatalog(repository: StubInboxProvider(conversations: [
            conversation("new-1", peer: "a", isUnread: true, unreadCount: 2, activityAt: Self.at(1_000)),
            conversation("new-2", peer: "b", activityAt: Self.at(900)),
            conversation("old-1", peer: "c", isUnread: true, unreadCount: 3, activityAt: Self.at(100)),
            conversation("old-2", peer: "d", activityAt: Self.at(50))
        ], requests: []))
    }

    private func requestsCatalog() -> InboxCatalog {
        InboxCatalog(repository: StubInboxProvider(conversations: [], requests: [
            conversation("r1", peer: "a", isUnread: true, unreadCount: 3, activityAt: Self.at(1_000)),
            conversation("r2", peer: "b", activityAt: Self.at(900)),
            conversation("r3", peer: "c", isUnread: true, unreadCount: 1, activityAt: Self.at(100))
        ]))
    }

    private func row(
        new isNew: Bool, muted: Bool = false, unread: Int
    ) -> ConversationDisplayModel {
        ConversationDisplayModel(
            conversation: conversation("c", isUnread: unread > 0, unreadCount: unread),
            isMuted: muted,
            isUnread: unread > 0,
            unreadCount: unread,
            isNew: isNew
        )
    }

    // MARK: The lists

    /// Chats: one list in recency order, the pinned rows first — a pinned
    /// row older than the visit leads the new ones, where the split put it
    /// under "Recent".
    @Test func chatsIsOneListInRecencyOrderPinnedFirst() async {
        let catalog = chatsCatalog()
        let chats = ConversationListViewModel(catalog: catalog, now: { Self.opened })
        var phase: ConversationListViewModel.Phase?
        chats.onPhaseChange = { phase = $0 }
        chats.refresh()
        await pause()

        guard case .content(let shown) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(shown.map(\.id.rawValue) == ["new-1", "new-2", "old-1", "old-2"])
        #expect(shown.map(\.isNew) == [true, true, false, false], "the watermark no longer marks the rows")

        chats.togglePin(ConversationID("old-2"))
        guard case .content(let pinnedFirst) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(pinnedFirst.map(\.id.rawValue) == ["old-2", "new-1", "new-2", "old-1"])
    }

    /// Requests: one list in recency order too, the new requests and the
    /// older ones together.
    @Test func requestsIsOneListInRecencyOrder() async {
        let requests = MessageRequestsViewModel(catalog: requestsCatalog(), now: { Self.opened })
        var phase: MessageRequestsViewModel.Phase?
        requests.onPhaseChange = { phase = $0 }
        requests.refresh()
        await pause()

        guard case .content(let shown) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(shown.map(\.id.rawValue) == ["r1", "r2", "r3"])
        #expect(shown.map(\.isNew) == [true, true, false])
    }

    /// The tab badges keep their own counts (#2292: no headers left to add
    /// up to them). Chats: every unread message, the older rows' too.
    /// Requests: every unread request, one each, new or not.
    @Test func theTabBadgesKeepTheirCounts() async {
        let chats = ConversationListViewModel(catalog: chatsCatalog(), now: { Self.opened })
        let requests = MessageRequestsViewModel(catalog: requestsCatalog(), now: { Self.opened })
        chats.refresh()
        requests.refresh()
        await pause()
        #expect(chats.newCount == 5, "2 on a new row and 3 on an older one")
        #expect(requests.newCount == 2, "r1 and r3, one each")
    }

    // MARK: The count's ink

    /// New and not muted → the primary; not new → grey; muted → grey, new
    /// or not; read → none.
    @Test func theCountsInkFollowsTheRow() {
        #expect(row(new: true, unread: 2).unreadInk == .primary)
        #expect(row(new: false, unread: 2).unreadInk == .neutral)
        #expect(row(new: true, muted: true, unread: 2).unreadInk == .neutral)
        #expect(row(new: false, muted: true, unread: 2).unreadInk == .neutral)
        #expect(row(new: true, unread: 0).unreadInk == nil)
        #expect(row(new: false, unread: 0).unreadInk == nil)
    }

    /// The view model carries it: the new unread row is primary, the older
    /// one grey, the read ones none.
    @Test func theListCarriesEachRowsInk() async {
        let chats = ConversationListViewModel(catalog: chatsCatalog(), now: { Self.opened })
        var phase: ConversationListViewModel.Phase?
        chats.onPhaseChange = { phase = $0 }
        chats.refresh()
        await pause()
        guard case .content(let shown) = phase else {
            Issue.record("expected content, got \(String(describing: phase))")
            return
        }
        #expect(shown.map(\.unreadInk) == [.primary, nil, .neutral, nil])
    }

    /// The pill draws the row's ink — the primary under white, the grey
    /// under the text colour — in the same shape, and none on a read row.
    @Test func thePillDrawsTheRowsInk() throws {
        let view = ConversationRowView()
        view.configure(with: row(new: true, unread: 3))
        let pill = try #require(view.debugUnreadPill)
        #expect(!pill.isHidden)
        #expect(pill.ink == .primary)
        #expect(pill.backgroundColor == Palette.counter)
        #expect(pill.textColor == UnreadCountPill.primaryText)
        let primarySize = pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)

        view.configure(with: row(new: false, unread: 3))
        #expect(!pill.isHidden)
        #expect(pill.ink == .neutral)
        #expect(pill.backgroundColor == UnreadCountPill.neutralFill)
        #expect(pill.textColor == UnreadCountPill.neutralText)
        #expect(pill.shownText == "3")
        #expect(pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize) == primarySize, "the grey changed shape")

        view.configure(with: row(new: true, muted: true, unread: 3))
        #expect(pill.ink == .neutral, "a muted row's count in the primary")

        view.configure(with: row(new: true, unread: 0))
        #expect(pill.isHidden, "a read row kept a count")
    }

    /// The bold stays on every unread row, grey or primary: a grey count is
    /// still unread — waiting, not news.
    @Test func everyUnreadRowIsBold() {
        let view = ConversationRowView()
        view.configure(with: row(new: true, unread: 2))
        #expect(view.debugWearsUnreadStyle, "a new unread row is not bold")
        view.configure(with: row(new: false, unread: 2))
        #expect(view.debugWearsUnreadStyle, "an older unread row lost its bold with its primary")
        view.configure(with: row(new: true, muted: true, unread: 2))
        #expect(view.debugWearsUnreadStyle, "a muted unread row is not bold")
        view.configure(with: row(new: true, unread: 0))
        #expect(!view.debugWearsUnreadStyle, "a read row is bold")
    }

    /// A conversation's name is regular on a read row and semibold with
    /// unread (#2420, Instagram's and TikTok's inboxes), at `headline`'s size
    /// either way; Bold Text steps each up once.
    @Test func theNameIsRegularReadAndSemiboldUnread() {
        #expect(ConversationRowView.nameWeight(isUnread: false, boldText: false) == .regular)
        #expect(ConversationRowView.nameWeight(isUnread: true, boldText: false) == .semibold)
        #expect(ConversationRowView.nameWeight(isUnread: false, boldText: true) == .semibold)
        #expect(ConversationRowView.nameWeight(isUnread: true, boldText: true) == .bold)

        let view = ConversationRowView()
        view.configure(with: row(new: true, unread: 0))
        let read = view.debugTitleFont
        view.configure(with: row(new: true, unread: 2))
        let unread = view.debugTitleFont
        #expect(read.fontName == ConversationRowView.nameFont(isUnread: false).fontName, "a read name is not regular")
        #expect(unread.fontName == ConversationRowView.nameFont(isUnread: true).fontName, "an unread name is not semibold")
        #expect(read.fontName != unread.fontName, "read and unread names wear one weight")
        #expect(read.pointSize == unread.pointSize, "the weight moved the size")
        #expect(read.pointSize == UIFont.appFont(forTextStyle: .headline).pointSize, "the name left headline's size")
    }

    /// The row stands on the people rows' pitch: the 56 pt face with 8 pt
    /// above and below at the default size (#2420), read or unread alike.
    @Test func aConversationRowStandsOnThePeoplePitch() {
        for unread in [0, 2] {
            let view = ConversationRowView()
            view.configure(with: row(new: true, unread: unread))
            let height = view.systemLayoutSizeFitting(
                CGSize(width: 402, height: 0),
                withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
            ).height
            #expect(abs(height - PersonRowMetrics.rowHeight) < 0.5, "the row is \(height), the pitch \(PersonRowMetrics.rowHeight)")
        }
        #expect(MonogramAvatarView.rowDiameter == 56)
    }

    /// VoiceOver says "new" only for a count in the primary.
    @Test func unreadWordsSayNewOnlyForAPrimaryCount() {
        #expect(ConversationRowView.unreadWords(row(new: true, unread: 3)) == "3 new unread")
        #expect(ConversationRowView.unreadWords(row(new: false, unread: 3)) == "3 unread")
        #expect(ConversationRowView.unreadWords(row(new: true, muted: true, unread: 3)) == "3 unread")
        #expect(ConversationRowView.unreadWords(row(new: true, unread: 0)) == nil)
        let muted = ConversationRowView().configure(with: row(new: true, muted: true, unread: 3))
        #expect(muted.contains("3 unread") && muted.contains("Muted") && !muted.contains("new unread"))
    }

    // MARK: The grey's contrast

    /// The resolved colours' WCAG contrast.
    private static func contrast(_ first: UIColor, _ second: UIColor) -> CGFloat {
        func luminance(_ color: UIColor) -> CGFloat {
            var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
            color.getRed(&red, green: &green, blue: &blue, alpha: &alpha)
            func linear(_ channel: CGFloat) -> CGFloat {
                channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
            }
            return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
        }
        let lighter = max(luminance(first), luminance(second))
        let darker = min(luminance(first), luminance(second))
        return (lighter + 0.05) / (darker + 0.05)
    }

    private static func traits(_ style: UIUserInterfaceStyle, _ contrast: UIAccessibilityContrast) -> UITraitCollection {
        UITraitCollection { mutable in
            mutable.userInterfaceStyle = style
            mutable.accessibilityContrast = contrast
        }
    }

    /// The grey pill's count passes 4.5:1 in light and dark, with and
    /// without Increased Contrast — measured off the resolved colours.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark], [UIAccessibilityContrast.normal, .high])
    func theGreysCountPassesAA(_ style: UIUserInterfaceStyle, _ level: UIAccessibilityContrast) {
        let resolved = Self.traits(style, level)
        let fill = UnreadCountPill.neutralFill.resolvedColor(with: resolved)
        let text = UnreadCountPill.neutralText.resolvedColor(with: resolved)
        let ratio = Self.contrast(fill, text)
        #expect(ratio >= 4.5, "\(style.rawValue)/\(level.rawValue): \(ratio):1")
    }

    /// Increased Contrast deepens the grey: the pill stands further off the
    /// row's ground, in light and in dark.
    @Test(arguments: [UIUserInterfaceStyle.light, .dark])
    func increasedContrastDeepensTheGrey(_ style: UIUserInterfaceStyle) {
        let normal = Self.traits(style, .normal)
        let high = Self.traits(style, .high)
        let ground = UIColor.systemBackground
        let normalLift = Self.contrast(UnreadCountPill.neutralFill.resolvedColor(with: normal), ground.resolvedColor(with: normal))
        let highLift = Self.contrast(UnreadCountPill.neutralFill.resolvedColor(with: high), ground.resolvedColor(with: high))
        #expect(highLift > normalLift, "\(style.rawValue): \(highLift) ≤ \(normalLift)")
    }

    // MARK: The screens

    private func screen(_ controller: UIViewController) {
        controller.loadViewIfNeeded()
        controller.view.frame = CGRect(x: 0, y: 0, width: 390, height: 844)
        controller.view.layoutIfNeeded()
    }

    /// Chats draws one section with no header, in the list's order.
    @Test func theChatsListIsOneSectionWithNoHeader() async {
        let catalog = chatsCatalog()
        let chats = ConversationListViewModel(catalog: catalog, now: { Self.opened })
        chats.refresh()
        await pause()
        let list = ConversationListViewController(viewModel: chats)
        screen(list)

        let table = list.debugTableView
        #expect(table.numberOfSections == 1)
        #expect(list.debugRowIDs.map(\.rawValue) == ["new-1", "new-2", "old-1", "old-2"])
        let headerHeight = table.delegate?.tableView?(table, heightForHeaderInSection: 0) ?? 0
        #expect(headerHeight < 1, "a header over the one list: \(headerHeight)")
    }

    /// Requests draws one unheaded list too.
    @Test func theRequestsListIsOneSectionWithNoHeader() async {
        let requests = MessageRequestsViewModel(catalog: requestsCatalog(), now: { Self.opened })
        requests.refresh()
        await pause()
        let list = MessageRequestsViewController(viewModel: requests)
        screen(list)

        #expect(list.debugSections == [.conversations])
        #expect(list.debugHeadedSections.isEmpty, "a header over the requests")
        #expect(list.debugRowIDs(in: .conversations).map(\.rawValue) == ["r1", "r2", "r3"])
    }
}

// MARK: - Avatar badge

/// The unread pill's shape (#2088: it left the avatar for the row, the
/// tests with it): a circle for one digit, a capsule beyond, "99+" past 99.
@MainActor
struct UnreadCountPillShapeTests {
    private func laidOut(_ count: Int?) -> CGSize {
        let pill = UnreadCountPill()
        pill.show(count: count)
        return pill.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
    }

    /// One digit is a CIRCLE: the height floor wins, because a capsule narrower
    /// than it is tall has a corner radius exceeding half its width and
    /// degenerates — the same floor the tab capsule's lens states.
    @Test func aSingleDigitDrawsACircle() {
        let size = laidOut(3)
        #expect(size.width == size.height)
    }

    /// Two digits WIDEN it — that is the whole reason it is a capsule — without
    /// changing its height, so a row whose count crosses ten does not move.
    @Test func aSecondDigitWidensThePillWithoutHeighteningIt() {
        let one = laidOut(3)
        let two = laidOut(11)
        #expect(two.width > one.width)
        #expect(two.height == one.height)
    }

    /// Past 99 the text stops growing, so the pill stops too.
    @Test func theCountSaturatesRatherThanGrowingWithoutBound() {
        #expect(laidOut(100).width == laidOut(4_000).width)
    }

    /// A dot is a circle smaller than a count (#3259): it says there is
    /// something new, never how many.
    @Test func aDotIsACircleSmallerThanACount() {
        #expect(laidOut(nil).height < laidOut(1).height)
        #expect(laidOut(nil).width == laidOut(nil).height)
    }
}

// MARK: - Tab watermark

/// The rule the tab badges are built on, in isolation from any view model.
struct InboxTabWatermarkTests {
    private let opened = Date(timeIntervalSince1970: 1_000)

    private func conversationAt(_ seconds: TimeInterval) -> Conversation {
        conversation("c", activityAt: Date(timeIntervalSince1970: seconds))
    }

    /// A first sight is never "all new": whatever was already there when the
    /// app opened is not an arrival. The trap For You's unread count documented
    /// (removed in #2453), and the
    /// reason the baseline starts at the opening moment rather than at zero.
    @Test func nothingAlreadyOnScreenCountsAsNew() {
        let watermark = InboxTabWatermark(openedAt: opened)
        #expect(watermark.newCount(in: [conversationAt(500), conversationAt(999)]) == 0)
    }

    @Test func anArrivalAfterTheBaselineCounts() {
        let watermark = InboxTabWatermark(openedAt: opened)
        #expect(watermark.newCount(in: [conversationAt(1_001), conversationAt(500)]) == 1)
    }

    /// A conversation with no activity has no arrival time, so it is a row that
    /// has always been there rather than a new one.
    @Test func aConversationWithNoActivityIsNeverNew() {
        let watermark = InboxTabWatermark(openedAt: opened)
        #expect(watermark.newCount(in: [conversation("c", hasActivity: false)]) == 0)
    }

    /// The count and the row marks are one question asked of one instant, so
    /// they always agree about a given row.
    @Test func theCountAndTheRowMarksAgree() {
        let watermark = InboxTabWatermark(openedAt: opened)
        let arrival = conversationAt(1_500)
        let old = conversationAt(500)

        #expect(watermark.newCount(in: [arrival, old]) == 1)
        #expect(watermark.isNewOnRow(arrival))
        #expect(!watermark.isNewOnRow(old))
    }

    /// ⚠️ There is NO way to move the baseline, and that is the design: nothing
    /// in a session retires a badge, so the only reset is a cold launch
    /// building a new watermark. This asserts the absence of the mutation two
    /// earlier designs had — clearing on selection, then on leaving the screen —
    /// both of which took the count away as a side effect of an action the
    /// viewer took for some other reason.
    @Test func anArrivalStaysNewForTheWholeSession() {
        let watermark = InboxTabWatermark(openedAt: opened)
        let arrival = conversationAt(1_500)

        #expect(watermark.newCount(in: [arrival]) == 1)
        #expect(watermark.isNewOnRow(arrival))
        #expect(watermark.newCount(in: [arrival]) == 1)
    }
}

// MARK: - Pager

@MainActor
struct InboxPagerTests {
    private func makePager(pages: Int = 3, width: CGFloat = 300) -> HorizontalPagerView {
        let pager = HorizontalPagerView(pages: (0..<pages).map { _ in UIView() })
        pager.frame = CGRect(x: 0, y: 0, width: width, height: 600)
        pager.layoutIfNeeded()
        return pager
    }

    /// A header tap sets the TARGET page up front. Settling must still be
    /// reported, or the destination surface is never woken and never publishes
    /// its chrome — the whole tab would page visually and do nothing else.
    @Test func programmaticPagingReportsItsSettle() {
        let pager = makePager()
        var settled: [Int] = []
        pager.onSettled = { settled.append($0) }

        pager.setActivePage(1, animated: false)

        #expect(settled == [1])
        #expect(pager.activeIndex == 1)
    }

    /// ⚠️ A page chosen BEFORE the pager has ever been laid out — which is
    /// every launch-time route, `-open-messages requests` and push payloads
    /// alike — still has to be the page on screen once there is a screen.
    ///
    /// A zero-width pager has no offset to scroll to, so `setActivePage` can
    /// only record the index and wait. Nothing used to pick it back up: the
    /// header's lens sat on the routed tab while the first tab's list stayed
    /// visible, and only a manual swipe reconciled them.
    @Test func aPageChosenBeforeLayoutIsTheOneShownAfterIt() {
        let pager = HorizontalPagerView(pages: (0..<3).map { _ in UIView() })
        var reported: [CGFloat] = []
        pager.onProgress = { reported.append($0) }

        pager.setActivePage(1, animated: false)
        #expect(pager.pagingScrollView.contentOffset.x == 0)

        pager.frame = CGRect(x: 0, y: 0, width: 300, height: 600)
        pager.layoutIfNeeded()

        #expect(pager.pagingScrollView.contentOffset.x == 300)
        // The lens is told too — a page the header disagrees with is the same
        // bug wearing the other half of its face.
        #expect(reported.last == 1)
    }

    /// Rotation moves the offset a page index does not: the same index is a
    /// different number of points at a different width.
    @Test func aWidthChangeKeepsTheActivePageAligned() {
        let pager = makePager(width: 300)
        pager.setActivePage(2, animated: false)
        #expect(pager.pagingScrollView.contentOffset.x == 600)

        pager.frame = CGRect(x: 0, y: 0, width: 500, height: 600)
        pager.layoutIfNeeded()

        #expect(pager.pagingScrollView.contentOffset.x == 1000)
    }

    /// Progress is continuous, not stepped: it is what the header interpolates
    /// the lens's frame against.
    @Test func progressReportsFractionalPositions() {
        let pager = makePager(width: 300)
        var reported: [CGFloat] = []
        pager.onProgress = { reported.append($0) }

        pager.pagingScrollView.contentOffset = CGPoint(x: 150, y: 0)

        #expect(reported.last == 0.5)
    }

    @Test func settleIsNotRepeatedForTheSamePage() {
        let pager = makePager()
        var settled: [Int] = []
        pager.setActivePage(2, animated: false)
        pager.onSettled = { settled.append($0) }

        // Landing on the page it is already on reports nothing.
        pager.setActivePage(2, animated: false)

        #expect(settled.isEmpty)
    }
}

// MARK: - Display

struct SuggestionDisplayModelTests {
    @Test func reasonReadsAsASentence() {
        #expect(SuggestionDisplayModel.reasonText(.followsYou) == "Follows you")
        #expect(SuggestionDisplayModel.reasonText(.suggestedForYou) == "Suggested for you")
        #expect(SuggestionDisplayModel.reasonText(.followedBy(names: ["Ava"], total: 1)) == "Followed by Ava")
        #expect(SuggestionDisplayModel.reasonText(.followedBy(names: ["Ava"], total: 3)) == "Followed by Ava + 2")
        // A connector list that never resolved a name is not a reason.
        // `SuggestProfiles` gives a count, not names (#644).
        #expect(SuggestionDisplayModel.reasonText(.followedBy(names: [], total: 4)) == "4 mutual connections")
        #expect(SuggestionDisplayModel.reasonText(.followedBy(names: [], total: 1)) == "1 mutual connection")
        #expect(SuggestionDisplayModel.reasonText(.followedBy(names: [], total: 0)) == "Suggested for you")
    }

    @Test func handleIsPrefixedAndEmptyHandlesStayEmpty() {
        let named = SuggestionDisplayModel(account: account("p1"), isFollowing: false)
        #expect(named.handleText == "@p1")
        #expect(named.monogram == "NP") // "Name p1"

        let anonymous = SuggestedAccount(
            id: ProfileID("p2"), handle: "", displayName: "Zed", avatarURL: nil, reason: .suggestedForYou
        )
        #expect(SuggestionDisplayModel(account: anonymous, isFollowing: true).handleText.isEmpty)
    }

    /// A nameless account reads its handle's initial, exactly as the compose
    /// picker draws the same account (#811) — it used to be "?" here.
    @Test func aNamelessAccountTakesItsHandlesInitialLikeTheComposePicker() {
        let nameless = SuggestedAccount(
            id: ProfileID("p3"), handle: "grace", displayName: "", avatarURL: nil, reason: .suggestedForYou
        )
        let suggestion = SuggestionDisplayModel(account: nameless, isFollowing: false)
        #expect(suggestion.monogram == "G")
        #expect(suggestion.monogram == PersonDisplayModel(account: nameless).monogram)
    }
}
