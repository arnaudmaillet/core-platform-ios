import CoreNavigation
import DesignSystem
import UIKit

// Select, Clear All / Clear (n) and the row swipe (#2730, the owner
// 2026-12-05), where the server can clear (`offersSelect`).
//
// ```
// at rest             ‹  Notifications                 [Select]
// Select tapped       ‹  Notifications       [Clear All] [Done]
// one or more ticked  ‹  Notifications       [Clear (2)] [Done]
// ```
//
// The select mode is the list's editing: each row slides for its circle
// (`NotificationCell+Select`) and a tap ticks it, never opening it. A
// grouped row ticks and clears whole. Done, or leaving the screen, ends the
// mode and clears nothing.
//
// Every clear hides its rows at once behind an Undo toast and asks nothing of
// the server until the toast runs out on its own (`NotificationsViewModel`);
// each toast commits or undoes its own rows.
extension NotificationsViewController {
    static let selectItemID = "notifications.select"
    static let clearItemID = "notifications.clear"
    /// One toast id for every clear: a second clear takes the first's
    /// capsule, which commits the first (one undo slot).
    static let clearToastID = "notifications.clear"

    /// Whether the rows wear their circles now.
    var isSelecting: Bool { collectionView.isEditing }

    /// The rows ticked now, in the list's order.
    var selectedRowIDs: [String] {
        guard isSelecting else { return [] }
        return (collectionView.indexPathsForSelectedItems ?? []).sorted().compactMap { path in
            if case .row(let id) = dataSource.itemIdentifier(for: path) { id } else { nil }
        }
    }

    /// "Clear All" with nothing ticked, "Clear (n)" past that.
    static func clearTitle(selected count: Int) -> String {
        count == 0 ? "Clear All" : "Clear (\(count))"
    }

    /// What VoiceOver reads of the clear: "Clear 2 notifications".
    static func clearAccessibilityLabel(selected count: Int) -> String {
        switch count {
        case 0: "Clear All"
        case 1: "Clear 1 notification"
        default: "Clear \(count) notifications"
        }
    }

    /// The corner (#2730, the bar contract #2331).
    ///
    /// ⚠️ KEPT BY IDENTIFIER, RE-MINTED WHEN THE WORD CHANGES: Select becomes
    /// Done, and Clear All "Clear (2)", under the same identifier, so the bar
    /// morphs one into the other in place. A bar measures a title item's
    /// width only when the item is made (`BarItemStore`'s `variant`); a word
    /// changed on the same instance keeps the old width. A state that leaves
    /// the word alone (enabling) is dressed on the kept instance.
    func updateCornerItems(animated: Bool) {
        guard offersSelect else { return }
        let selecting = isSelecting
        let canClear = viewModel.canClearAll
        let select = cornerBarStore.item(Self.selectItemID, variant: selecting, make: {
            let title = selecting ? "Done" : "Select"
            let word = BarItems.title(id: Self.selectItemID, title: title, prominent: selecting) { [weak self] in
                guard let self else { return }
                setSelecting(!isSelecting)
            }
            if selecting { word.tintColor = Palette.prominentGlassTint }
            return word
        }, update: { item in
            // Select waits for rows; Done is the only way out, always there.
            item.isEnabled = selecting || canClear
        })
        guard selecting else {
            cornerBarStore.apply(trailing: [select], to: self, animated: animated)
            return
        }
        let count = selectedRowIDs.count
        let clear = cornerBarStore.item(Self.clearItemID, variant: Self.clearTitle(selected: count), make: {
            let word = BarItems.title(id: Self.clearItemID, title: Self.clearTitle(selected: count)) { [weak self] in
                self?.clearTapped()
            }
            word.tintColor = .systemRed
            return word
        }, update: { item in
            item.isEnabled = canClear
            item.accessibilityLabel = Self.clearAccessibilityLabel(selected: count)
        })
        cornerBarStore.apply(
            trailing: [select, cornerBarStore.separator(before: Self.clearItemID), clear], to: self, animated: animated
        )
    }

    /// Enters or leaves the select mode. Entering needs rows; leaving drops
    /// the ticks and clears nothing.
    func setSelecting(_ selecting: Bool) {
        guard offersSelect, selecting != isSelecting else { return }
        guard !selecting || viewModel.canClearAll else { return }
        if !selecting {
            for path in collectionView.indexPathsForSelectedItems ?? [] {
                collectionView.deselectItem(at: path, animated: false)
            }
        }
        collectionView.isEditing = selecting
        updateCornerItems(animated: view.window != nil)
    }

    /// A row ticked or unticked, or a ticked row gone: the count in the word.
    func selectionDidChange() {
        guard isSelecting else { return }
        updateCornerItems(animated: view.window != nil)
    }

    /// Clear All with nothing ticked, the ticked rows past that.
    func clearTapped() {
        let rows = selectedRowIDs
        guard !rows.isEmpty else { return clearAll() }
        clearRows(rows, message: rows.count == 1 ? "Notification cleared" : "\(rows.count) notifications cleared")
    }

    /// Clear All (#1574), unchanged: the list empties at once, then the
    /// select mode ends. Nothing is deleted until the toast runs out.
    private func clearAll() {
        guard viewModel.clearAll() else { return }
        setSelecting(false)
        updateCornerItems(animated: view.window != nil)
        let viewModel = viewModel
        Feedback.undoable(
            "Notifications cleared",
            symbol: AppSymbol.trash.name(role: .mark),
            from: self,
            id: Self.clearToastID,
            // However the toast went, the corner follows the list.
            commit: { [weak self] in
                viewModel.commitClearAll()
                self?.cornerFollowsList()
            },
            undo: { [weak self] in
                viewModel.undoClearAll()
                self?.cornerFollowsList()
            }
        )
    }

    /// Clears `rowIDs` (Clear (n), or a swipe): the mode ends, the rows leave
    /// the list at once — a deletion the list animates — and their toast
    /// offers Undo, which puts them back where they were.
    func clearRows(_ rowIDs: [String], message: String) {
        setSelecting(false)
        guard let token = viewModel.clearRows(rowIDs) else { return }
        updateCornerItems(animated: view.window != nil)
        let viewModel = viewModel
        Feedback.undoable(
            message,
            symbol: AppSymbol.trash.name(role: .mark),
            from: self,
            id: Self.clearToastID,
            commit: { [weak self] in
                viewModel.commitClearRows(token)
                self?.cornerFollowsList()
            },
            undo: { [weak self] in
                viewModel.undoClearRows(token)
                self?.cornerFollowsList()
            }
        )
    }

    private func cornerFollowsList() {
        updateCornerItems(animated: view.window != nil)
    }

    /// A row's swipe from the trailing edge (#2730): one Clear, which a full
    /// swipe performs — the system's swipe, no gesture of ours. None in the
    /// select mode, and none on "Show more" or the page footer.
    func swipeActions(at indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        guard offersSelect, !collectionView.isEditing,
              case .row(let id) = dataSource.itemIdentifier(for: indexPath) else { return nil }
        let clear = UIContextualAction(style: .destructive, title: "Clear") { [weak self] _, _, done in
            self?.clearRows([id], message: "Notification cleared")
            done(true)
        }
        let configuration = UISwipeActionsConfiguration(actions: [clear])
        configuration.performsFirstActionWithFullSwipe = true
        return configuration
    }

    #if DEBUG
    /// Whether the drawer's drag back leaves a drag at `point` (in this
    /// screen's view) to the row's swipe. Tests.
    func debugClaimsDrag(at point: CGPoint) -> Bool { claimsSwipe(.leftward, at: point, in: view) }
    /// The corner's items as the bar holds them now. Tests.
    var debugSelectItem: UIBarButtonItem? { ownTrailingBarItems.first { $0.identifier == Self.selectItemID } }
    var debugClearItem: UIBarButtonItem? { ownTrailingBarItems.first { $0.identifier == Self.clearItemID } }
    /// Select, or Done. Tests.
    func debugTapSelect() { setSelecting(!isSelecting) }
    /// Clear All, or Clear (n). Tests.
    func debugTapClear() { clearTapped() }
    /// A tap on row `id`, through the list's own selection path. Tests.
    func debugTapRow(_ id: String) {
        guard let path = dataSource.indexPath(for: .row(id)) else { return }
        if isSelecting, collectionView.indexPathsForSelectedItems?.contains(path) == true {
            collectionView.deselectItem(at: path, animated: false)
            collectionView(collectionView, didDeselectItemAt: path)
        } else {
            collectionView.selectItem(at: path, animated: false, scrollPosition: [])
            collectionView(collectionView, didSelectItemAt: path)
        }
    }
    /// The swipe row `id` offers now. Tests.
    func debugSwipeActions(forRow id: String) -> UISwipeActionsConfiguration? {
        dataSource.indexPath(for: .row(id)).flatMap(swipeActions(at:))
    }
    #endif
}

// The row swipe beats the drawer's drag back (#2730): the drawer closes with a
// horizontal drag anywhere in it, which would take every row's swipe first.
// A drag that starts on a row offering Clear is the row's — content that
// owns its drag, for the swipe contract (#2842, design doc 0018); the drawer
// still closes from the sliver, a tap on it, or a drag on a title or past
// the rows.
extension NotificationsViewController: SwipeContentClaiming {
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        guard slot.isHorizontal, offersSelect, !isSelecting, isViewLoaded, view.window != nil else { return false }
        let local = space.convert(point, to: collectionView)
        guard collectionView.bounds.contains(local), let path = collectionView.indexPathForItem(at: local),
              case .row = dataSource.itemIdentifier(for: path) else { return false }
        return true
    }
}
