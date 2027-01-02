import CoreNavigation
import DesignSystem
import UIKit

// Its swipes (#2842, design doc 0018). → goes back, as on every pushed screen;
// ← on a row offering Clear is the row's (`+Select`). At the list's top, ↓
// refreshes it, with VoiceOver's "Refresh" (the owner's decision 8).
extension NotificationsViewController: SwipeDeclaring {
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        SwipeTable([.downward: .action(.refresh)])
    }

    /// A declared action, without its swipe: the list's pull to refresh.
    func performSwipeAction(_ kind: SwipeAction.Kind) -> Bool {
        guard kind == .refresh, let control = AppRefreshControl.first(in: view) else { return false }
        return control.refreshOnRequest()
    }
}

/// Pushed from Chats' first row (#3259).
extension NotificationsViewController: StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
}
