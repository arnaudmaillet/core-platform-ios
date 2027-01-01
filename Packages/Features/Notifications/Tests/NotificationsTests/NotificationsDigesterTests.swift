import CoreModels
import Foundation
import LocalStore
import NotificationsInterface
import Synchronization
import Testing
@testable import Notifications

private struct Down: Error {}

private actor Server: NotificationsProviding {
    private var items: [NotificationItem]
    private var isDown = false
    private var gate: CheckedContinuation<Void, Never>?
    private var holdsPage = false
    private(set) var pageReads = 0
    private(set) var countReads = 0

    init(_ items: [NotificationItem]) { self.items = items }

    func become(_ items: [NotificationItem]) { self.items = items }
    func fail(_ isDown: Bool) { self.isDown = isDown }
    /// The next page waits for `release()`.
    func holdPage() { holdsPage = true }
    var isHolding: Bool { gate != nil }
    func release() {
        holdsPage = false
        gate?.resume()
        gate = nil
    }

    func loadNotifications(limit: Int32, after pageToken: String?) async throws -> NotificationsPage {
        pageReads += 1
        if isDown { throw Down() }
        let answer = items
        if holdsPage { await withCheckedContinuation { gate = $0 } }
        return NotificationsPage(items: answer, nextPageToken: nil)
    }
    func markAllRead() async throws { items = items.map { $0.markedRead() } }
    func unreadCount() async throws -> Int {
        countReads += 1
        if isDown { throw Down() }
        return items.count { !$0.isRead }
    }
}

private func item(_ id: String, sender: String = "Ava", read: Bool = false, minutesAgo: Double = 0) -> NotificationItem {
    NotificationItem(
        id: id, action: .reaction, senderID: ProfileID("prof-\(sender)"), senderName: sender,
        otherSenderCount: 0, postSubjectID: PostID("post-\(id)"), isRead: read,
        createdAt: Date(timeIntervalSince1970: 100_000 - minutesAgo * 60)
    )
}

/// What the inbox's first row and the tab know of the notifications (#3259).
@MainActor
struct NotificationsDigesterTests {
    private let now = Date(timeIntervalSince1970: 100_000)
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
        return calendar
    }

    private func digester(_ server: Server, viewerEvents: ViewerEvents? = nil) -> NotificationsDigester {
        let (now, calendar) = (now, calendar)
        return NotificationsDigester(
            repository: server, deviceCache: nil, viewerEvents: viewerEvents, now: { now }, calendar: { calendar }
        )
    }

    private func list(_ server: Server) -> NotificationsViewModel {
        let (now, calendar) = (now, calendar)
        return NotificationsViewModel(repository: server, now: { now }, calendar: { calendar })
    }

    private func wait(until condition: () async -> Bool) async -> Bool {
        for _ in 0..<300 {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await condition()
    }

    @Test func withNothingReadItSaysWhatWillCome() {
        #expect(digester(Server([])).digest == .empty)
        #expect(NotificationsDigest.empty.line == "Likes, comments and mentions appear here")
    }

    /// Word for word, folded as the screen folds it.
    @Test func theLineIsTheScreensFirstRow() async throws {
        let server = Server([item("a"), item("b", sender: "Noah", minutesAgo: 1)])
        let viewModel = list(server)
        var first: NotificationDisplayModel?
        viewModel.onPhaseChange = { first = $0.content?.first?.rows.first }
        viewModel.viewDidLoad()
        #expect(await wait { first != nil })

        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        #expect(digester.digest.line == first?.text)
        #expect(digester.digest.date == first?.createdAt)
        #expect(digester.digest.unreadCount == 2)
    }

    /// A count that falls is the viewer reading: the line stays, unread anew
    /// it is read again.
    @Test func onlyANewNotificationReadsTheLineAgain() async {
        let server = Server([item("a")])
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        let line = digester.digest.line

        await server.become([item("a", read: true)])
        digester.refresh()
        #expect(await wait { digester.digest.unreadCount == 0 })
        #expect(digester.digest.line == line)
        #expect(await server.pageReads == 1)

        await server.become([item("b", sender: "Noah"), item("a", read: true, minutesAgo: 3)])
        digester.refresh()
        #expect(await wait { digester.digest.line != line })
        #expect(digester.digest.unreadCount == 1)
    }

    /// Never an error: what was known stays.
    @Test func aFailedReadKeepsWhatWasKnown() async {
        let server = Server([item("a")])
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        let known = digester.digest

        await server.fail(true)
        let reads = await server.countReads
        digester.reload()
        #expect(await wait { await server.countReads > reads })
        #expect(digester.digest == known)
    }

    /// The icon's badge is set from every answer, the same one included.
    @Test func everyAnswerIsTold() async {
        let server = Server([])
        let digester = digester(server)
        var told = 0
        digester.onUpdate = { _ in told += 1 }
        digester.refresh()
        #expect(await wait { told == 2 }, "the count, then the page")
        digester.refresh()
        #expect(await wait { told == 3 })
    }

    /// Cleared on the screen, gone from the row.
    @Test func itFollowsTheScreen() async {
        let server = Server([item("a")])
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        digester.follow(.loading)
        #expect(digester.digest.date != nil)
        digester.follow(.empty)
        #expect(digester.digest.line == NotificationsDigest.empty.line)
        #expect(digester.digest.date == nil)
    }

    /// Opening the screen puts the news out, read or not; the next one lights
    /// it again, and one read elsewhere does not.
    @Test func whatTheScreenShowedIsNoLongerNew() async {
        let server = Server([item("a", minutesAgo: 5), item("b", sender: "Noah", minutesAgo: 9)])
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.isNew })

        digester.follow(.loading)
        #expect(digester.digest.isNew, "nothing was shown yet")
        let viewModel = list(server)
        viewModel.digester = digester
        viewModel.viewDidLoad()
        #expect(await wait { !digester.digest.isNew })
        #expect(digester.digest.unreadCount == 2, "opening the screen reads nothing")

        digester.reload()
        #expect(await wait { await server.countReads == 2 })
        #expect(!digester.digest.isNew)

        await server.become([item("c", sender: "Mia"), item("a", minutesAgo: 5), item("b", sender: "Noah", minutesAgo: 9)])
        digester.refresh()
        #expect(await wait { digester.digest.isNew })
        await server.become([item("c", sender: "Mia", read: true)])
        digester.refresh()
        #expect(await wait { digester.digest.unreadCount == 0 })
        #expect(!digester.digest.isNew)
    }

    /// Seen stays seen at the next launch, from the first frame.
    @Test func seenIsKeptOnTheDevice() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("digester-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let cache = NotificationsLocalCache(
            store: try LocalStore(directory: folder, viewer: { .member(account: "acc", profile: "me") })
        )
        let server = Server([item("a")])
        func launched() -> NotificationsDigester {
            let (now, calendar) = (now, calendar)
            return NotificationsDigester(
                repository: server, deviceCache: cache, viewerEvents: nil, now: { now }, calendar: { calendar }
            )
        }
        let first = launched()
        first.refresh()
        #expect(await wait { first.digest.isNew })
        let viewModel = list(server)
        viewModel.digester = first
        viewModel.viewDidLoad()
        #expect(await wait { !first.digest.isNew })
        cache.waitForPendingWrites()

        let second = launched()
        second.refresh()
        #expect(second.digest.unreadCount == 1 && !second.digest.isNew)
    }

    /// A push came in: one read elsewhere meanwhile leaves the count as it was,
    /// and the line changes all the same.
    @Test func anArrivalIsNewWhateverTheCountSays() async {
        let server = Server([item("a", minutesAgo: 5)])
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        digester.follow(.content(NotificationSectionBuilder.sections(
            from: [item("a", minutesAgo: 5)], now: now, calendar: calendar
        )))
        #expect(!digester.digest.isNew)
        let line = digester.digest.line

        await server.become([item("b", sender: "Noah"), item("a", read: true, minutesAgo: 5)])
        digester.reload()
        #expect(await wait { digester.digest.isNew })
        #expect(digester.digest.line != line)
        #expect(digester.digest.unreadCount == 1)
    }

    /// The same, while the line is being read: it is read once more.
    @Test func anArrivalDuringAReadIsNotLost() async {
        let server = Server([item("a", minutesAgo: 5)])
        await server.holdPage()
        let digester = digester(server)
        digester.refresh()
        #expect(await wait { await server.isHolding })
        await server.become([item("b", sender: "Noah"), item("a", read: true, minutesAgo: 5)])
        digester.reload()
        await server.release()
        #expect(await wait { digester.digest.line.contains("Noah") })
        #expect(await server.pageReads == 2)
    }

    private final class Viewer: Sendable {
        private let profile = Mutex("me")
        var current: LocalStoreViewer { .member(account: "acc", profile: profile.withLock { $0 }) }
        func become(_ id: String) { profile.withLock { $0 = id } }
    }

    /// A switch of profile, told before the viewer change (the rule) or after
    /// it: never the previous profile's line, and nothing read in between.
    @Test(arguments: [true, false]) func aProfileSwitchShowsNothingOfThePrevious(isToldFirst: Bool) async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("digester-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let viewer = Viewer(), events = ViewerEvents(), server = Server([item("a")])
        let cache = NotificationsLocalCache(store: try LocalStore(directory: folder, viewer: { viewer.current }))
        let (now, calendar) = (now, calendar)
        let digester = NotificationsDigester(
            repository: server, deviceCache: cache, viewerEvents: events, now: { now }, calendar: { calendar }
        )
        digester.refresh()
        #expect(await wait { digester.digest.isNew })
        let previous = digester.digest.line
        // As the shell does on a switch: what it has now, then a read.
        var shown: [NotificationsDigest] = []
        let shell = events.onActiveProfileChange { _ in
            shown.append(digester.digest)
            digester.refresh()
        }
        await server.become([item("z", sender: "Mia")])
        let reads = await server.countReads
        if isToldFirst {
            events.publishActiveProfileChange(ProfileID("other"))
            for _ in 0..<20 { await Task.yield() }
            #expect(await server.countReads == reads, "read for the previous profile")
            viewer.become("other")
            events.publishViewerChange()
        } else {
            viewer.become("other")
            events.publishViewerChange()
            events.publishActiveProfileChange(ProfileID("other"))
        }
        #expect(shown == [.empty])
        #expect(await wait { digester.digest.isNew })
        #expect(digester.digest.line != previous)
        withExtendedLifetime(shell) {}
    }

    @Test func anotherViewerStartsOver() async {
        let server = Server([item("a")])
        let events = ViewerEvents()
        let digester = digester(server, viewerEvents: events)
        digester.refresh()
        #expect(await wait { digester.digest.date != nil })
        let line = digester.digest.line

        await server.become([item("z", sender: "Mia", read: true)])
        events.publishViewerChange()
        #expect(digester.digest == .empty, "the previous viewer's line stayed up")
        #expect(await wait { digester.digest.date != nil })
        #expect(digester.digest.line != line)
        #expect(digester.digest.unreadCount == 0)
    }
}
