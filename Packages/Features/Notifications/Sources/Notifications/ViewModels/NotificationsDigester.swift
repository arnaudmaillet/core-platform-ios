import CoreModels
import Foundation
import NotificationsInterface

/// What the app knows of the viewer's notifications outside their screen
/// (#3259). One per app, made with the feature.
///
/// The line is the first row of the sections the screen itself draws
/// (`NotificationSectionBuilder`), never a sentence written again. It opens on
/// the rows the device kept (#897), then follows the server and the screen.
@MainActor
final class NotificationsDigester: NotificationsDigesting {
    private(set) var digest = NotificationsDigest.empty
    var onUpdate: ((NotificationsDigest) -> Void)?

    private let repository: any NotificationsProviding
    private let deviceCache: NotificationsLocalCache?
    private let now: @Sendable () -> Date
    private let calendar: @Sendable () -> Calendar
    private var viewerObserver: ViewerEventSubscription?
    private var profileObserver: ViewerEventSubscription?

    /// The unread count when the line was last read; nil before it was.
    private var countAtLine: Int?
    /// The latest notification the viewer had on screen: a later one is new.
    private var seenDate: Date?
    private var hasOpened = false
    /// Between a profile switch and the viewer change that follows it: the
    /// device's rows are still the previous profile's.
    private var awaitsViewer = false
    /// One read at a time; asked again meanwhile, it goes round once more.
    private var reading: Task<Void, Never>?
    private var isAskedAgain = false
    private var rereadsLine = false

    init(
        repository: any NotificationsProviding, deviceCache: NotificationsLocalCache?, viewerEvents: ViewerEvents?,
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: @escaping @Sendable () -> Calendar = { Calendar.current }
    ) {
        self.repository = repository
        self.deviceCache = deviceCache
        self.now = now
        self.calendar = calendar
        viewerObserver = viewerEvents?.onViewerChange { [weak self] in self?.viewerDidChange() }
        profileObserver = viewerEvents?.onActiveProfileChange { [weak self] in self?.profileDidSwitch(to: $0) }
    }

    func refresh() {
        guard !awaitsViewer else { return }
        openOnDeviceRows()
        guard reading == nil else {
            isAskedAgain = true
            return
        }
        reading = Task { [weak self] in
            repeat {
                self?.isAskedAgain = false
                await self?.read()
            } while self?.isAskedAgain == true && !Task.isCancelled
            guard !Task.isCancelled else { return }
            self?.reading = nil
        }
    }

    func reload() {
        rereadsLine = true
        refresh()
    }

    /// The screen shows `phase`: its first row is the line. While it loads or
    /// has failed, it says nothing of the latest notification. What it shows is
    /// seen, read or not.
    func follow(_ phase: NotificationsViewModel.Phase) {
        guard !awaitsViewer else { return }
        switch phase {
        case .content(let sections):
            show(sections.first?.rows.first)
            markSeen()
        case .empty: show(nil)
        case .loading, .failed: return
        }
        onUpdate?(digest)
    }

    private func read() async {
        let writer = deviceCache?.viewer
        guard let count = try? await repository.unreadCount(), !Task.isCancelled else { return }
        if seenDate == nil { seenDate = deviceCache?.seenDate }
        digest.unreadCount = count
        tellNew()
        onUpdate?(digest)
        // Fewer unread is the viewer reading: the latest one is still the latest.
        guard rereadsLine || countAtLine.map({ count > $0 }) ?? true else {
            countAtLine = count
            return
        }
        // Before the read: one asked while it runs is another.
        rereadsLine = false
        guard let page = try? await repository.loadNotifications(limit: Self.pageSize, after: nil) else {
            if !Task.isCancelled { rereadsLine = true }
            return
        }
        guard !Task.isCancelled else { return }
        countAtLine = count
        deviceCache?.refreshFirstPage(page, as: writer)
        show(firstRow(of: page.items))
        onUpdate?(digest)
    }

    /// Enough rows for the first one to be folded as the screen folds it.
    private static let pageSize: Int32 = 20

    private func firstRow(of items: [NotificationItem]) -> NotificationDisplayModel? {
        NotificationSectionBuilder.sections(from: items, now: now(), calendar: calendar()).first?.rows.first
    }

    private func show(_ row: NotificationDisplayModel?) {
        digest.line = row?.text ?? NotificationsDigest.empty.line
        digest.date = row?.createdAt
        tellNew()
    }

    private func markSeen() {
        guard let date = digest.date, seenDate.map({ date > $0 }) ?? true else { return }
        seenDate = date
        deviceCache?.storeSeenDate(date, as: deviceCache?.viewer)
        tellNew()
    }

    private func tellNew() {
        guard digest.unreadCount > 0, let date = digest.date else { return digest.isNew = false }
        digest.isNew = seenDate.map { date > $0 } ?? true
    }

    /// The rows the device kept, once, before the first answer. Their unread
    /// ones too: the dot is there on the first frame.
    private func openOnDeviceRows() {
        guard !hasOpened else { return }
        hasOpened = true
        guard let items = deviceCache?.stored()?.items, !items.isEmpty else { return }
        seenDate = deviceCache?.seenDate
        digest.unreadCount = items.count { !$0.isRead }
        show(firstRow(of: items))
        onUpdate?(digest)
    }

    /// Another viewer: nothing of the previous one stays, and the device's
    /// rows may still be theirs, so the network answers.
    private func viewerDidChange() {
        awaitsViewer = false
        startOver()
        guard hasOpened else { return }
        reload()
    }

    /// The switch is told before the viewer change, as a rule
    /// (`ViewerEvents`): nothing is read in between, or a page would be stored
    /// for the previous profile. Told after it, the rows are already `profile`'s.
    private func profileDidSwitch(to profile: ProfileID) {
        if case .member(_, profile.rawValue) = deviceCache?.viewer { return }
        // With no store there is no previous profile's row to mind.
        awaitsViewer = deviceCache != nil
        hasOpened = true
        startOver()
    }

    private func startOver() {
        reading?.cancel()
        reading = nil
        isAskedAgain = false
        countAtLine = nil
        seenDate = nil
        digest = .empty
        onUpdate?(digest)
    }
}
