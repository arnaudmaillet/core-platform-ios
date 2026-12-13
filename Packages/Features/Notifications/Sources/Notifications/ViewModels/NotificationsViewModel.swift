import AuthInterface
import CoreModels
import CoreNavigation
import CoreNetworking
import DesignSystem
import Foundation
import LocalStore
import NotificationsInterface

/// The notifications list: loads, splits into sections by day, holds the
/// "Show more" state, reads the rows the viewer sees, and routes a tap.
///
/// ## When a notification counts as read (#1572)
///
/// When the viewer has SEEN it: its row at least half on screen while the
/// drawer is settled open (`didReveal` … `didConceal`, rows reported by
/// `didSee`). The server is told at once, per id (`MarkRead`), so the bell's
/// badge falls while the drawer is still open (`.notificationsReadDidChange`).
/// The pink dot, though, stays for the rest of that visit — nothing changes
/// under the viewer's eye — and is gone on the next. A row never scrolled to,
/// or folded behind "Show more", keeps its dot; opening the drawer reads
/// nothing by itself, and a peek that never settles open sees nothing.
///
/// Rows never leave the list for being read: sections are by day.
///
/// ## Clear all (#1574)
///
/// The trash hides every row at once and asks nothing of the server: the
/// clear is PENDING while its Undo toast runs. Undo shows them again, as they
/// were. Only the toast running out commits — one call, bounded by the newest
/// row the viewer was shown, so a notification that arrives meanwhile is
/// neither hidden nor deleted.
///
/// ## Clearing chosen rows (#2730)
///
/// Select's Clear (n) and a row's swipe hide the rows they name at once — a
/// grouped row with every notification folded into it — and, as for Clear
/// All, ask nothing of the server while their Undo toast runs. Each clear
/// keeps its own rows under a token, so two clears before a toast runs out
/// each commit or undo their own. Only the toast running out commits: one
/// call naming those notifications, and no other.
///
/// ## Pages (#608)
///
/// The list loads a first page, then the next one as the viewer nears the
/// end, until the server has no more. A later page is appended, never
/// reordering what is shown, and a row already loaded is not shown twice. A
/// reload starts again from the first page.
@MainActor
public final class NotificationsViewModel {
    /// The shared four states (charter P11).
    public typealias Phase = Loadable<[NotificationSection]>

    public var onPhaseChange: ((Phase) -> Void)?

    /// What closes the list (#608): nothing, a spinner while there is another
    /// page to load, or "Try Again" after a page failed.
    public enum PageFooter: Equatable, Sendable {
        case none
        case loading
        case retry
    }

    public private(set) var pageFooter: PageFooter = .none {
        didSet { if pageFooter != oldValue { onPageFooterChange?(pageFooter) } }
    }
    public var onPageFooterChange: ((PageFooter) -> Void)?

    /// A page filtered down to nothing still carries a token; this many in a
    /// row are walked through before waiting for the next approach.
    static let maxEmptyPagesInARow = 5

    private let repository: any NotificationsProviding
    private let router: (any Router)?
    private let pageSize: Int32
    private let now: @Sendable () -> Date
    /// The viewer's calendar, asked at every build: a time-zone change
    /// re-sections on the next one (#1571).
    private let calendar: @Sendable () -> Calendar

    private var items: [NotificationItem] = [] {
        // New rows can fold into a row already looked at.
        didSet { lookedAtRowIDs = [] }
    }
    private var phase: Phase = .loading { didSet { onPhaseChange?(phase) } }
    private var recovery: RecoveryObservation?
    /// The monitor whose recoveries reload this store — the shared one; a
    /// test hands its own (the shared one is process-wide).
    var connectivity: ConnectivityMonitor = .shared
    private var load: Task<Void, Never>?
    private var hasLoaded = false
    /// Where the next page starts; nil when there are no more.
    private var nextPageToken: String?
    /// The page on its way — one at a time.
    private var pageLoad: Task<Void, Never>?
    /// The last page failed: it waits for "Try Again".
    private var pageFailed = false
    /// "Show more" was pressed this visit.
    /// The sections whose "Show more" the viewer pressed this visit.
    private var expandedSections: Set<NotificationSection.Kind> = []
    /// The drawer is open and settled.
    private var isRevealed = false
    /// The rows SEEN this visit (#1572), told to the server once each; their
    /// dots stay for the visit and go on the next.
    private var seenThisVisit: Set<String> = []
    /// The rows `didSee` already resolved since the rows last changed: it
    /// runs at every scroll frame, and a row looked at again costs nothing.
    private var lookedAtRowIDs: Set<String> = []
    /// Where the read rows are announced — the default center; a test hands
    /// its own, since posting on the shared one reaches every suite at once.
    var notificationCenter: NotificationCenter = .default
    /// Where viewer changes are heard: the app's channel (#2376), set by the
    /// builder; a test's own. Nil: none is heard.
    var viewerEvents: ViewerEvents?
    /// Ends when the model goes (#978).
    private var viewerObserver: ViewerEventSubscription?
    /// The drawer's last 100 rows on the device (#897): the list opens on
    /// them, offline included, and every page the network answers is written
    /// back. Nil keeps them in memory.
    var deviceCache: NotificationsLocalCache?
    /// The rows shown are the device's and no load has answered since.
    private var showsDeviceRows = false
    /// A clear waiting for its Undo toast to run out (#1574): the rows it
    /// reaches are hidden, and nothing has been asked of the server yet.
    private var pendingClear: NotificationsClearBound?
    /// The server's clear, once committed. Tests await it.
    private(set) var clearCall: Task<Void, Never>?
    /// The chosen rows' clears waiting for their toasts (#2730), by token:
    /// the notifications each hides.
    private var pendingChosen: [Int: Set<String>] = [:]
    private var nextChosenToken = 0
    /// The last chosen clear sent to the server. Tests await it.
    private(set) var chosenClearCall: Task<Void, Never>?
    /// The server refused the clear: the rows are back, and the list says so.
    public var onClearFailed: (() -> Void)?
    /// A refresh failed while rows were on show (#1767): the rows stay, and
    /// the host ends its pull and says so. Without it the phase never moved,
    /// so the pull's indicator spun on with no word.
    public var onRefreshFailed: ((String) -> Void)?

    public init(
        repository: any NotificationsProviding,
        router: (any Router)? = nil,
        pageSize: Int32 = 20,
        now: @escaping @Sendable () -> Date = { Date() },
        calendar: @escaping @Sendable () -> Calendar = { Calendar.current }
    ) {
        self.repository = repository
        self.router = router
        self.pageSize = pageSize
        self.now = now
        self.calendar = calendar
    }

    // MARK: - Inputs

    public func viewDidLoad() {
        armRecovery()
        observeViewer()
        restoreFromDevice()
        reload()
    }

    /// The rows the device stored for this viewer (#897), shown at once with
    /// the cursor past them, and revalidated by the load that follows. Only
    /// on an empty list.
    private func restoreFromDevice() {
        guard items.isEmpty, let stored = deviceCache?.stored(), !stored.items.isEmpty else { return }
        items = stored.items
        nextPageToken = stored.nextCursor
        showsDeviceRows = true
        updatePageFooter()
        emitContent()
    }

    /// ⚠️ THE LIST IS THE VIEWER'S (#892). The drawer lives as long as the
    /// shell, so after a profile switch — or a sign-out and a sign-in as
    /// someone else — it would open on the previous viewer's rows, and keep
    /// them if the reload failed. A viewer change empties it and loads the new
    /// viewer's first page.
    private func observeViewer() {
        guard viewerObserver == nil else { return }
        viewerObserver = viewerEvents?.onViewerChange { [weak self] in
            self?.viewerDidChange()
        }
    }

    /// The viewer subscription, for tests: it goes with the model, and ends
    /// as it goes.
    var viewerObservation: AnyObject? { viewerObserver }

    private func viewerDidChange() {
        load?.cancel()
        load = nil
        pageLoad?.cancel()
        pageLoad = nil
        items = []
        nextPageToken = nil
        pageFailed = false
        expandedSections = []
        seenThisVisit = []
        showsDeviceRows = false
        // The clears were the previous viewer's: their toasts commit nothing.
        pendingClear = nil
        pendingChosen = [:]
        updatePageFooter()
        phase = .loading
        // Not from the device: the wipe it gets on this same change may not
        // have run yet. The network answers for the new viewer.
        reload()
    }

    /// The list is about to show. Every visit after the first reloads, so a
    /// drawer opened an hour later is not an hour stale; the first visit's
    /// load is already running from `viewDidLoad`.
    public func willReveal() {
        guard hasLoaded, load == nil else { return }
        reload()
    }

    /// The list has settled on screen: the viewer is looking at it. Nothing
    /// is marked for being loaded — only for being seen (`didSee`).
    public func didReveal() {
        isRevealed = true
    }

    /// ⚠️ READ PER ROW, ONCE SEEN (#1572, the owner 2026-10-22): rows the
    /// viewer had on screen — at least half visible, the drawer fully open —
    /// are told to the server (`MarkRead`, per id, the rows folded into them
    /// included). A row never scrolled to keeps its dot. The dots of the rows
    /// seen stay for the rest of the visit, so the viewer can still spot what
    /// was new, and go on the next.
    public func didSee(rowIDs: [String]) {
        guard isRevealed else { return }
        let newRows = rowIDs.filter { lookedAtRowIDs.insert($0).inserted }
        guard !newRows.isEmpty else { return }
        let viewerCalendar = calendar()
        let instant = now()
        let section = { (item: NotificationItem) in
            NotificationSection.Kind.of(item.createdAt, now: instant, calendar: viewerCalendar)
        }
        var fresh: [NotificationItem] = []
        for id in newRows {
            for member in NotificationGrouping.members(ofRow: id, in: items, section: section)
            where !member.isRead && seenThisVisit.insert(member.id).inserted {
                fresh.append(member)
            }
        }
        guard !fresh.isEmpty else { return }
        deviceCache?.markRead(fresh, as: deviceCache?.viewer)
        let repository = repository
        let center = notificationCenter
        Task {
            guard (try? await repository.markRead(fresh)) != nil else { return }
            center.post(name: .notificationsReadDidChange, object: nil)
        }
    }

    /// The list has gone. The rows seen this visit are read from now on.
    public func didConceal() {
        isRevealed = false
        lookedAtRowIDs = []
        let wasExpanded = !expandedSections.isEmpty
        expandedSections = []
        if !seenThisVisit.isEmpty {
            let seen = seenThisVisit
            seenThisVisit = []
            items = items.map { seen.contains($0.id) ? $0.markedRead() : $0 }
            emitContent()
        } else if wasExpanded {
            emitContent()
        }
    }

    /// Reloads after an outage (#793): what failed while the network was gone
    /// comes back on its own when it returns — the viewer no longer has to
    /// find a way to retry, screen by screen.
    private func armRecovery() {
        guard recovery == nil else { return }
        recovery = connectivity.onRecovery { [weak self] in self?.recoverFromOutage() }
    }

    private func recoverFromOutage() {
        // Only what failed, or rows still the device's: a refresh replaces the
        // list with its first page, collapsing a viewer three pages deep.
        if case .failed = phase {
            refresh()
        } else if showsDeviceRows {
            refresh()
        } else if pageFailed {
            retryPage()
        }
    }

    public func refresh() {
        guard load == nil else { return }
        reload()
    }

    /// Try Again (#1770): asks again whatever is in flight — past "taking
    /// longer" the first read is still out, and `refresh()` would wait on it.
    public func retry() {
        reload()
    }

    /// The viewer neared the end of the list: the next page, if there is one,
    /// none is already on the way, and the last one did not fail.
    public func loadNextPageIfNeeded() {
        guard pageLoad == nil, load == nil, !pageFailed, let token = nextPageToken else { return }
        loadPages(after: token)
    }

    /// "Try Again" under the list: the page that failed, once more.
    public func retryPage() {
        guard pageFailed, pageLoad == nil, load == nil, let token = nextPageToken else { return }
        pageFailed = false
        updatePageFooter()
        loadPages(after: token)
    }

    /// "Show more": the rest of `kind`'s rows, in place.
    public func showMore(in kind: NotificationSection.Kind) {
        guard expandedSections.insert(kind).inserted else { return }
        emitContent()
    }

    /// Opens a post notification's post from the list itself (#1577): the
    /// vertical feed ABOVE the drawer, which stays open. Answers false when it
    /// cannot (no opener, the list off screen), and the `.post` route goes
    /// instead. Set by the list.
    var opensPost: ((_ rowID: String, _ postID: PostID) -> Bool)?

    /// A followed post's row (#2715): the people it stands for, so its post
    /// opens on Recent at the first unseen comment. Nil for any other row.
    func newCommenters(ofRow id: String) -> Int? {
        guard let item = items.first(where: { $0.id == id }), item.action == .comment, item.subjectAuthor != nil else {
            return nil
        }
        return item.otherSenderCount + 1
    }

    /// Tap on a row: open its subject — a post when the notification is about
    /// one (above the drawer, `opensPost`), otherwise the sender's profile.
    /// Notifications never imports Feed or Profile; it only emits routes (and
    /// the shell, receiving one, closes the drawer to show where it went) or
    /// hands the post to the shell's opener.
    public func didSelect(_ id: String) {
        guard let item = items.first(where: { $0.id == id }) else { return }
        if item.action.isSupervision, let account = item.subjectAccountID {
            // Family and Teens, on that link when it still exists (#1106).
            router?.route(to: .supervision(otherAccountID: account))
        } else if let postID = item.postSubjectID {
            if opensPost?(id, postID) != true { router?.route(to: .post(postID)) }
        } else {
            // The row shows the sender's name and face, not the raw handle
            // (#1860): the stub carries what it shows, never an invented
            // handle; the app's store completes the rest.
            router?.route(to: .profile(item.senderID, stub: Self.senderStub(of: item)))
        }
    }

    // MARK: - Clear all (#1574)

    /// Whether the trash has something to clear: rows on show, and no clear
    /// already pending.
    public var canClearAll: Bool { pendingClear == nil && !shownItems.isEmpty }

    /// The trash: every row shown is hidden at once, nothing is deleted yet.
    /// False when there is nothing to clear.
    @discardableResult
    public func clearAll() -> Bool {
        guard canClearAll, let bound = NotificationsClearBound(newestOf: shownItems) else { return false }
        pendingClear = bound
        emitContent()
        return true
    }

    /// Undo: the rows come back as they were, dots included. Nothing was
    /// asked of the server.
    public func undoClearAll() {
        guard pendingClear != nil else { return }
        pendingClear = nil
        emitContent()
    }

    /// The toast ran out: the rows the clear reaches leave for good, and the
    /// server deletes them — once, up to the newest row the viewer was shown.
    /// Older pages went with them. Refused, the list reloads what the server
    /// still holds.
    public func commitClearAll() {
        guard let bound = pendingClear else { return }
        pendingClear = nil
        items.removeAll(where: bound.reaches)
        nextPageToken = nil
        pageFailed = false
        updatePageFooter()
        deviceCache?.storeFirstPage(NotificationsPage(items: items, nextPageToken: nil), as: deviceCache?.viewer)
        if items.isEmpty { phase = .empty } else { emitContent() }
        let repository = repository
        let center = notificationCenter
        clearCall = Task { [weak self] in
            do {
                try await repository.clearAll(through: bound)
                // The bell's badge follows (#1574): it reloads its count.
                center.post(name: .notificationsReadDidChange, object: nil)
            } catch {
                guard let self else { return }
                self.onClearFailed?()
                self.reload()
            }
        }
    }

    // MARK: - Clearing chosen rows (#2730)

    /// Hides the rows `rowIDs` name — each with the notifications folded into
    /// it — and nothing is deleted yet. The token names this clear for its
    /// toast's commit or undo; nil when none of the rows is on show.
    @discardableResult
    public func clearRows(_ rowIDs: [String]) -> Int? {
        let shown = shownItems
        let viewerCalendar = calendar()
        let instant = now()
        let section = { (item: NotificationItem) in
            NotificationSection.Kind.of(item.createdAt, now: instant, calendar: viewerCalendar)
        }
        let members = Set(rowIDs.flatMap {
            NotificationGrouping.members(ofRow: $0, in: shown, section: section).map(\.id)
        })
        guard !members.isEmpty else { return nil }
        let token = nextChosenToken
        nextChosenToken += 1
        pendingChosen[token] = members
        emitContent()
        return token
    }

    /// Undo: the rows of clear `token` come back where they were. Nothing
    /// was asked of the server.
    public func undoClearRows(_ token: Int) {
        guard pendingChosen.removeValue(forKey: token) != nil else { return }
        emitContent()
    }

    /// The toast of clear `token` ran out: its rows leave for good, and the
    /// server deletes those notifications, and only those. Refused, the list
    /// reloads what the server still holds.
    public func commitClearRows(_ token: Int) {
        guard let ids = pendingChosen.removeValue(forKey: token) else { return }
        let cleared = items.filter { ids.contains($0.id) }
        items.removeAll { ids.contains($0.id) }
        let remaining = NotificationsPage(items: items, nextPageToken: nextPageToken)
        deviceCache?.storeFirstPage(remaining, as: deviceCache?.viewer)
        if shownItems.isEmpty { phase = .empty } else { emitContent() }
        guard !cleared.isEmpty else { return }
        let repository = repository
        let center = notificationCenter
        chosenClearCall = Task { [weak self] in
            do {
                try await repository.clear(cleared)
                // The bell's badge follows: an unread row may have gone.
                center.post(name: .notificationsReadDidChange, object: nil)
            } catch {
                guard let self else { return }
                self.onClearFailed?()
                self.reload()
            }
        }
    }

    /// The rows on show: all of them, but those a pending clear reaches.
    private var shownItems: [NotificationItem] {
        let hidden = pendingChosen.values.reduce(into: Set<String>()) { $0.formUnion($1) }
        guard pendingClear != nil || !hidden.isEmpty else { return items }
        return items.filter { item in
            !hidden.contains(item.id) && pendingClear?.reaches(item) != true
        }
    }

    // MARK: - Loading

    private func reload() {
        load?.cancel()
        // The first page replaces the list, and its token the cursor: a page
        // still on its way belongs to the list being replaced.
        pageLoad?.cancel()
        pageLoad = nil
        // Whose rows these are, asked before the fetch (#897).
        let writer = deviceCache?.viewer
        load = Task { [weak self] in
            guard let self else { return }
            do {
                let page = try await self.repository.loadNotifications(limit: self.pageSize, after: nil)
                let loaded = page.items
                self.deviceCache?.storeFirstPage(page, as: writer)
                self.showsDeviceRows = false
                self.items = loaded
                self.nextPageToken = page.nextPageToken
                self.pageFailed = false
                self.hasLoaded = true
                self.updatePageFooter()
                if loaded.isEmpty {
                    self.phase = .empty
                } else {
                    self.emitContent()
                }
            } catch is CancellationError {
                // Superseded; leave the phase alone.
            } catch {
                // "You're offline" when that is why: the one cause the viewer
                // can fix themselves (#794).
                let message = FailureCopy.message(for: error, fallback: "Couldn't load your notifications.")
                if case .content = self.phase {
                    self.onRefreshFailed?(message)
                } else {
                    self.phase = .failed(message: message)
                }
            }
            self.load = nil
        }
    }

    /// The next page from `token`, appended. A page whose rows are all
    /// already loaded leaves nothing on screen to ask again, so the one after
    /// it is asked at once (at most `maxEmptyPagesInARow`).
    private func loadPages(after token: String) {
        let writer = deviceCache?.viewer
        pageLoad = Task { [weak self] in
            guard let self else { return }
            var token = token
            var fresh: [NotificationItem] = []
            for _ in 0..<Self.maxEmptyPagesInARow {
                let page: NotificationsPage
                do {
                    page = try await self.repository.loadNotifications(limit: self.pageSize, after: token)
                } catch {
                    // A reload cancelled this page: the list it belonged to is gone.
                    guard !Task.isCancelled else { return }
                    self.pageLoad = nil
                    self.pageFailed = true
                    self.updatePageFooter()
                    return
                }
                guard !Task.isCancelled else { return }
                // Stored where it follows the stored pages, up to the last 100.
                self.deviceCache?.storeNextPage(page, after: token, as: writer)
                self.nextPageToken = page.nextPageToken
                let known = Set(self.items.map(\.id))
                fresh = page.items.filter { !known.contains($0.id) }
                guard fresh.isEmpty, let next = page.nextPageToken else { break }
                token = next
            }
            // ⚠️ The slot frees BEFORE the rows render: rendering them can show
            // the end of the list again, which asks for the next page from the
            // rows' `willDisplay` — an ask that must find the slot free, or the
            // list stops short under its spinner.
            self.pageLoad = nil
            self.items += fresh
            self.updatePageFooter()
            self.emitContent()
        }
    }

    private func updatePageFooter() {
        pageFooter = nextPageToken == nil ? .none : (pageFailed ? .retry : .loading)
    }

    private func emitContent() {
        let shown = shownItems
        guard !shown.isEmpty else {
            // Rows hidden by a pending clear (#1574): the list is empty to the
            // viewer.
            if !items.isEmpty { phase = .empty }
            return
        }
        phase = .content(NotificationSectionBuilder.sections(
            from: shown, expanded: expandedSections, now: now(), calendar: calendar()
        ))
    }

    #if DEBUG
    /// Every row read at once, in place, on screen: what the next visit
    /// shows, brought into this one so the dots can be filmed going while
    /// nothing else moves (`-notifications-read-demo`, #2891). QA only.
    func debugReadEveryRowInPlace() {
        items = items.map { $0.markedRead() }
        emitContent()
    }
    #endif
}

extension NotificationsViewModel {
    /// What a row shows of its sender (#1860). Pure, for tests.
    nonisolated static func senderStub(of item: NotificationItem) -> ProfileIdentityStub? {
        guard !item.senderName.isEmpty else { return nil }
        return ProfileIdentityStub(handle: nil, displayName: item.senderName, avatarURL: item.senderAvatarURL)
    }
}
