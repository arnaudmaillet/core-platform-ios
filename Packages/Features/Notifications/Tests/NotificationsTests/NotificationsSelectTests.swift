import CoreModels
import CoreNavigation
import Foundation
import NotificationsInterface
import Testing
import UIKit
@testable import DesignSystem
@testable import Notifications

/// A drawer that records the chosen clears it is asked for (#2730), and the
/// clears up to a bound (#1574).
private actor ChosenClearingProvider: NotificationsProviding {
    private(set) var items: [NotificationItem]
    private(set) var chosenClears: [[String]] = []
    private(set) var boundClears: [NotificationsClearBound] = []
    private let clearError: Error?

    init(_ items: [NotificationItem], clearError: Error? = nil) {
        self.items = items
        self.clearError = clearError
    }

    func loadNotifications(limit: Int32, after pageToken: String?) async throws -> NotificationsPage {
        NotificationsPage(items: items, nextPageToken: nil)
    }
    func markAllRead() async throws {}
    func unreadCount() async throws -> Int { items.filter { !$0.isRead }.count }
    func clearAll(through bound: NotificationsClearBound) async throws {
        boundClears.append(bound)
        items.removeAll(where: bound.reaches)
    }
    func clear(_ chosen: [NotificationItem]) async throws {
        chosenClears.append(chosen.map(\.id))
        if let clearError { throw clearError }
        let ids = Set(chosen.map(\.id))
        items.removeAll { ids.contains($0.id) }
    }
}

@MainActor
private final class SpyRouter: Router {
    private(set) var routes: [AppRoute] = []
    func route(to route: AppRoute) { routes.append(route) }
}

private struct ClearRefused: Error {}

private let selectNow = Date(timeIntervalSince1970: 100_000)

/// A row about its own post, unless `post` folds it with another.
private func row(_ id: String, minutesAgo: Double, post: String? = nil, read: Bool = false) -> NotificationItem {
    NotificationItem(
        id: id, action: .reaction, senderID: ProfileID("prof-\(id)"), senderName: "Ava \(id)",
        otherSenderCount: 0, postSubjectID: PostID(post ?? "post-\(id)"), isRead: read,
        createdAt: selectNow.addingTimeInterval(-minutesAgo * 60)
    )
}

private func shownRowIDs(_ phase: NotificationsViewModel.Phase?) -> [String] {
    guard case .content(let sections) = phase else { return [] }
    return sections.flatMap(\.rows).map(\.id)
}

/// Clearing chosen rows (#2730): the rows hide at once, Undo brings them back
/// where they were, and only the toast running out reaches the repository —
/// with those notifications, and no other.
@MainActor
struct NotificationsClearRowsTests {
    private let rows = [row("n1", minutesAgo: 1), row("n2", minutesAgo: 3), row("n3", minutesAgo: 9)]

    private func loaded(
        _ provider: ChosenClearingProvider
    ) async -> (NotificationsViewModel, () -> NotificationsViewModel.Phase?) {
        let viewModel = NotificationsViewModel(repository: provider, now: { selectNow })
        viewModel.notificationCenter = NotificationCenter()
        var last: NotificationsViewModel.Phase?
        viewModel.onPhaseChange = { last = $0 }
        viewModel.viewDidLoad()
        for _ in 0..<2_000 where shownRowIDs(last).isEmpty { await Task.yield() }
        return (viewModel, { last })
    }

    @Test func clearedRowsHideAtOnceAndNothingReachesTheRepository() async throws {
        let provider = ChosenClearingProvider(rows)
        let (viewModel, phase) = await loaded(provider)
        try #require(shownRowIDs(phase()) == ["n1", "n2", "n3"])

        let token = try #require(viewModel.clearRows(["n1", "n3"]))

        #expect(shownRowIDs(phase()) == ["n2"])
        #expect(await provider.chosenClears.isEmpty, "nothing until the toast runs out")

        viewModel.commitClearRows(token)
        await viewModel.chosenClearCall?.value
        #expect(await provider.chosenClears == [["n1", "n3"]])
        #expect(await provider.boundClears.isEmpty, "not a clear up to a bound")
        #expect(shownRowIDs(phase()) == ["n2"])
    }

    @Test func undoPutsTheRowsBackInPlace() async throws {
        let provider = ChosenClearingProvider(rows)
        let (viewModel, phase) = await loaded(provider)
        let token = try #require(viewModel.clearRows(["n2"]))
        #expect(shownRowIDs(phase()) == ["n1", "n3"])

        viewModel.undoClearRows(token)

        #expect(shownRowIDs(phase()) == ["n1", "n2", "n3"])
        viewModel.commitClearRows(token)
        #expect(await provider.chosenClears.isEmpty, "an undone clear commits nothing")
    }

    /// A grouped row (two people on the same post) ticks and clears whole.
    @Test func aGroupedRowClearsAsAWhole() async throws {
        let provider = ChosenClearingProvider([
            row("g1", minutesAgo: 1, post: "shared"), row("g2", minutesAgo: 2, post: "shared"),
            row("solo", minutesAgo: 5)
        ])
        let (viewModel, phase) = await loaded(provider)
        try #require(shownRowIDs(phase()) == ["g1", "solo"], "guard: g2 folds into g1")

        let token = try #require(viewModel.clearRows(["g1"]))
        #expect(shownRowIDs(phase()) == ["solo"])

        viewModel.commitClearRows(token)
        await viewModel.chosenClearCall?.value
        #expect(await provider.chosenClears.map { Set($0) } == [["g1", "g2"]])
    }

    /// Two clears before a toast runs out: each commits or undoes its own.
    @Test func eachClearCommitsOrUndoesItsOwnRows() async throws {
        let provider = ChosenClearingProvider(rows)
        let (viewModel, phase) = await loaded(provider)
        let first = try #require(viewModel.clearRows(["n1"]))
        let second = try #require(viewModel.clearRows(["n3"]))
        #expect(shownRowIDs(phase()) == ["n2"])

        viewModel.commitClearRows(first)
        await viewModel.chosenClearCall?.value
        viewModel.undoClearRows(second)

        #expect(await provider.chosenClears == [["n1"]])
        #expect(shownRowIDs(phase()) == ["n2", "n3"])
    }

    @Test func clearingTheLastRowsEmptiesTheList() async throws {
        let provider = ChosenClearingProvider([row("n1", minutesAgo: 1)])
        let (viewModel, phase) = await loaded(provider)
        _ = try #require(viewModel.clearRows(["n1"]))
        #expect(phase() == .empty)
        #expect(!viewModel.canClearAll)
    }

    @Test func aRefusedClearSaysSoAndReloads() async throws {
        let provider = ChosenClearingProvider(rows, clearError: ClearRefused())
        let (viewModel, phase) = await loaded(provider)
        var failed = false
        viewModel.onClearFailed = { failed = true }
        let token = try #require(viewModel.clearRows(["n1"]))

        viewModel.commitClearRows(token)
        await viewModel.chosenClearCall?.value
        for _ in 0..<2_000 where shownRowIDs(phase()).count < 3 { await Task.yield() }

        #expect(failed)
        #expect(shownRowIDs(phase()) == ["n1", "n2", "n3"], "the server still holds it")
    }

    @Test func aRowNotOnShowClearsNothing() async {
        let provider = ChosenClearingProvider(rows)
        let (viewModel, _) = await loaded(provider)
        #expect(viewModel.clearRows(["gone"]) == nil)
    }
}

/// The bar's Select, the rows' select mode and the swipe (#2730).
@MainActor
@Suite(.serialized)
struct NotificationsSelectModeTests {
    private func hosting(
        _ provider: ChosenClearingProvider,
        router: SpyRouter? = nil,
        _ body: (NotificationsViewController, NotificationsViewModel, UICollectionView) async throws -> Void
    ) async throws {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 874))
        let viewModel = NotificationsViewModel(repository: provider, router: router, now: { selectNow })
        viewModel.notificationCenter = NotificationCenter()
        let controller = NotificationsViewController(viewModel: viewModel, imagePipeline: nil, offersClearAll: true)
        window.rootViewController = UINavigationController(rootViewController: controller)
        window.isHidden = false
        window.layoutIfNeeded()
        let (clock, _) = ToastClock.manual()
        let previousClock = ToastClock.current
        ToastClock.current = clock
        defer {
            ToastClock.current = previousClock
            window.rootViewController = nil
            window.isHidden = true
        }
        let list = try #require(controller.view.subviews.lazy.compactMap { $0 as? UICollectionView }.first)
        let expected = await provider.items.count
        if expected > 0 {
            // The rows land on the kit's timing (#1770).
            for _ in 0..<300 where list.isHidden || list.numberOfSections == 0 {
                try? await Task.sleep(for: .milliseconds(10))
            }
            try #require(!list.isHidden, "guard: rows shown")
            list.layoutIfNeeded()
        } else {
            for _ in 0..<2_000 where viewModel.canClearAll || controller.debugSelectItem == nil { await Task.yield() }
        }
        try await Haptics.$recorder.withValue(HapticRecorder()) { try await body(controller, viewModel, list) }
    }

    private var threeRows: ChosenClearingProvider {
        ChosenClearingProvider([row("n1", minutesAgo: 1), row("n2", minutesAgo: 3), row("n3", minutesAgo: 9)])
    }

    private static func rowCount(_ list: UICollectionView) -> Int {
        (0..<list.numberOfSections).reduce(0) { $0 + list.numberOfItems(inSection: $1) }
    }

    /// The trash is gone: a plain Select word stands in its place.
    @Test func selectStandsWhereTheTrashWas() async throws {
        try await hosting(threeRows) { controller, _, _ in
            let bar = controller.navigationItem.rightBarButtonItems ?? []
            #expect(bar.count == 1)
            let select = try #require(controller.debugSelectItem)
            #expect(bar.first === select)
            #expect(select.title == "Select")
            #expect(select.image == nil, "a word, not the trash")
            #expect(select.style != .prominent)
            #expect(select.isEnabled)
        }
    }

    @Test func selectIsDisabledOnAnEmptyList() async throws {
        try await hosting(ChosenClearingProvider([])) { controller, _, _ in
            let select = try #require(controller.debugSelectItem)
            #expect(!select.isEnabled)
            controller.debugTapSelect()
            #expect(!controller.isSelecting, "no select mode without rows")
        }
    }

    /// Select: the circles come in, Done stands where Select stood, Clear
    /// All beside it.
    @Test func selectBringsDoneAndClearAll() async throws {
        try await hosting(threeRows) { controller, _, list in
            controller.debugTapSelect()

            #expect(list.isEditing)
            let done = try #require(controller.debugSelectItem)
            #expect(done.title == "Done")
            #expect(done.identifier == NotificationsViewController.selectItemID, "the same place, morphed")
            let clear = try #require(controller.debugClearItem)
            #expect(clear.title == "Clear All")
            let bar = controller.navigationItem.rightBarButtonItems ?? []
            #expect(bar.first === done, "Done at the corner")
            #expect(bar.last === clear)
            list.layoutIfNeeded()
            let cell = try #require(controller.cell(forRow: "n1"))
            #expect(cell.debugSelectionMark == (shown: true, checked: false))
            #expect(cell.debugFaceSlide == NotificationCell.selectionShift)
            #expect(cell.accessibilityValue == "Not selected")
        }
    }

    /// Ticking: Clear (1), Clear (2), and back to Clear All. Done stays the
    /// same instance; the clear keeps its identifier.
    @Test func tickingCountsInTheClearWord() async throws {
        try await hosting(threeRows) { controller, _, list in
            controller.debugTapSelect()
            let done = try #require(controller.debugSelectItem)

            controller.debugTapRow("n1")
            #expect(controller.debugClearItem?.title == "Clear (1)")
            controller.debugTapRow("n3")
            let clear = try #require(controller.debugClearItem)
            #expect(clear.title == "Clear (2)")
            #expect(clear.accessibilityLabel == "Clear 2 notifications")
            #expect(clear.identifier == NotificationsViewController.clearItemID)
            list.layoutIfNeeded()
            let ticked = try #require(controller.cell(forRow: "n3"))
            #expect(ticked.debugSelectionMark == (shown: true, checked: true))
            #expect(ticked.accessibilityValue == "Selected")

            controller.debugTapRow("n1")
            controller.debugTapRow("n3")
            #expect(controller.debugClearItem?.title == "Clear All")
            #expect(controller.debugSelectItem === done, "Done is never rebuilt")
        }
    }

    /// In the select mode a tap ticks the row and never opens it.
    @Test func aTapInTheSelectModeNeverOpensTheRow() async throws {
        let router = SpyRouter()
        try await hosting(threeRows, router: router) { controller, _, _ in
            controller.debugTapSelect()
            controller.debugTapRow("n2")
            #expect(controller.selectedRowIDs == ["n2"])
            #expect(router.routes.isEmpty)

            // Outside it, the same tap opens its post.
            controller.debugTapSelect()
            controller.debugTapRow("n2")
            #expect(router.routes.count == 1)
        }
    }

    /// Clear (n): the rows leave, the mode ends, the toast offers Undo —
    /// which puts them back — and nothing reaches the repository.
    @Test func clearTheTickedRowsThenUndo() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, _, list in
            controller.debugTapSelect()
            controller.debugTapRow("n1")
            controller.debugTapRow("n2")

            controller.debugTapClear()

            #expect(!controller.isSelecting)
            #expect(Self.rowCount(list) == 1)
            let toast = try #require(Self.firstToast(under: controller.view))
            #expect(toast.message == "2 notifications cleared")
            #expect(controller.debugSelectItem?.title == "Select")
            try #require(toast.undoButton).sendActions(for: .primaryActionTriggered)

            #expect(Self.rowCount(list) == 3)
            #expect(await provider.chosenClears.isEmpty)
        }
    }

    /// The toast running out commits the ticked rows, and only them.
    @Test func theToastRunningOutClearsTheTickedRows() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, viewModel, _ in
            controller.debugTapSelect()
            controller.debugTapRow("n3")
            controller.debugTapClear()
            let toast = try #require(Self.firstToast(under: controller.view))
            #expect(toast.message == "Notification cleared")

            toast.dismiss(animated: false)
            await viewModel.chosenClearCall?.value
            #expect(await provider.chosenClears == [["n3"]])
        }
    }

    /// Clear All in the select mode: today's clear and toast, then the mode
    /// ends.
    @Test func clearAllInTheSelectModeIsTodaysClear() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, viewModel, list in
            controller.debugTapSelect()
            controller.debugTapClear()

            #expect(!controller.isSelecting)
            #expect(list.isHidden, "the list empties at once")
            let toast = try #require(Self.firstToast(under: controller.view))
            #expect(toast.message == "Notifications cleared")
            #expect(controller.debugSelectItem?.isEnabled == false, "nothing left to select")

            toast.dismiss(animated: false)
            await viewModel.clearCall?.value
            #expect(await provider.boundClears.count == 1)
            #expect(await provider.chosenClears.isEmpty)
        }
    }

    /// Undo on Clear All's toast: the rows are back, Select enabled, and
    /// nothing is asked of the server.
    @Test func undoOnClearAllShowsTheRowsAgain() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, _, list in
            controller.debugTapSelect()
            controller.debugTapClear()
            let toast = try #require(Self.firstToast(under: controller.view))
            try #require(toast.undoButton).sendActions(for: .primaryActionTriggered)

            #expect(!list.isHidden, "the rows are back")
            #expect(Self.rowCount(list) == 3)
            #expect(controller.debugSelectItem?.isEnabled == true)
            #expect(await provider.boundClears.isEmpty)
        }
    }

    /// Done, or leaving the screen, ends the mode with nothing cleared.
    @Test func doneOrLeavingEndsTheModeClearingNothing() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, _, list in
            controller.debugTapSelect()
            controller.debugTapRow("n1")
            controller.debugTapSelect()
            #expect(!controller.isSelecting)
            #expect(controller.selectedRowIDs.isEmpty)
            #expect((list.indexPathsForSelectedItems ?? []).isEmpty)

            controller.debugTapSelect()
            controller.debugTapRow("n2")
            controller.beginAppearanceTransition(false, animated: false)
            controller.endAppearanceTransition()
            #expect(!controller.isSelecting)
            #expect(Self.rowCount(list) == 3)
            #expect(await provider.chosenClears.isEmpty)
            #expect(await provider.boundClears.isEmpty)
        }
    }

    /// The swipe: one Clear, with the toast and Undo; none in the select
    /// mode.
    @Test func swipeClearsOneRowAndNoneInTheSelectMode() async throws {
        let provider = threeRows
        try await hosting(provider) { controller, _, list in
            let swipe = try #require(controller.debugSwipeActions(forRow: "n2"))
            #expect(swipe.actions.count == 1)
            let clear = try #require(swipe.actions.first)
            #expect(clear.title == "Clear")
            #expect(clear.style == .destructive)
            #expect(swipe.performsFirstActionWithFullSwipe)

            var completed: Bool?
            clear.handler(clear, UIView()) { completed = $0 }
            #expect(completed == true)
            #expect(Self.rowCount(list) == 2)
            let toast = try #require(Self.firstToast(under: controller.view))
            #expect(toast.message == "Notification cleared")
            try #require(toast.undoButton).sendActions(for: .primaryActionTriggered)
            #expect(Self.rowCount(list) == 3)
            #expect(await provider.chosenClears.isEmpty)

            controller.debugTapSelect()
            #expect(controller.debugSwipeActions(forRow: "n2") == nil)
        }
    }

    /// A drag to the left that starts on a row is the row's swipe; one to the
    /// right is the stack's back (#3259). Neither on a title, nor in the
    /// select mode, where no row swipes.
    @Test func aRowClaimsItsSwipeAndLeavesTheWayBack() async throws {
        try await hosting(threeRows) { controller, _, list in
            let cell = try #require(controller.cell(forRow: "n1"))
            let onRow = cell.convert(CGPoint(x: cell.bounds.midX, y: cell.bounds.midY), to: controller.view)
            #expect(controller.debugClaimsDrag(at: onRow))
            #expect(!controller.claimsSwipe(.rightward, at: onRow, in: controller.view))
            #expect(!controller.claimsSwipe(.downward, at: onRow, in: controller.view),
                    "a vertical drag is the list's scroll, never claimed (#2842)")
            let header = try #require(list.supplementaryView(
                forElementKind: UICollectionView.elementKindSectionHeader, at: IndexPath(item: 0, section: 0)
            ))
            let onTitle = header.convert(CGPoint(x: header.bounds.midX, y: header.bounds.midY), to: controller.view)
            #expect(!controller.debugClaimsDrag(at: onTitle))

            controller.debugTapSelect()
            #expect(!controller.debugClaimsDrag(at: onRow))
        }
    }

    /// VoiceOver's "Refresh" (#2842, the owner's decision 8): the list's
    /// pull to refresh, without the pull.
    @Test func voiceOversRefreshRefreshesTheList() async throws {
        try await hosting(threeRows) { controller, _, list in
            let refresh = try #require(controller.view.accessibilityCustomActions?.first { $0.name == "Refresh" })
            #expect(controller.swipeTable(at: .zero)[.downward] == .action(.refresh))
            #expect(refresh.actionHandler?(refresh) == true)
            #expect(list.refreshControl?.isRefreshing == true, "the loader turns as for a pull")
        }
    }

    /// The first toast up in `view`'s tree: in a package test host,
    /// `Feedback` draws it in the screen (no scene overlay).
    private static func firstToast(under view: UIView) -> ToastView? {
        if let toast = view as? ToastView, !toast.isDismissing { return toast }
        for subview in view.subviews {
            if let toast = firstToast(under: subview) { return toast }
        }
        return nil
    }
}

/// How the circles come and go (#2730): the spring, a fade under Reduce
/// Motion, at once off screen.
struct NotificationSelectTransitionTests {
    @Test func reduceMotionFades() {
        #expect(NotificationCell.selectTransition(onScreen: true, reducesMotion: false) == .spring)
        #expect(NotificationCell.selectTransition(onScreen: true, reducesMotion: true) == .fade)
        #expect(NotificationCell.selectTransition(onScreen: false, reducesMotion: true) == .none)
    }

    @Test func theClearWordsCount() {
        #expect(NotificationsViewController.clearTitle(selected: 0) == "Clear All")
        #expect(NotificationsViewController.clearTitle(selected: 3) == "Clear (3)")
        #expect(NotificationsViewController.clearAccessibilityLabel(selected: 1) == "Clear 1 notification")
        #expect(NotificationsViewController.clearAccessibilityLabel(selected: 2) == "Clear 2 notifications")
    }
}
