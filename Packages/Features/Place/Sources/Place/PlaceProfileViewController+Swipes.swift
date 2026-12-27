import CoreNavigation
import DesignSystem
import HeroPage
import UIKit

// MARK: - Its swipes (#2843, design doc 0018)

/// One tab, so → is the stack's back from anywhere. At the top, ↓ refreshes
/// the place, with VoiceOver's "Refresh" (the owner's decision 8).
extension PlaceProfileViewController: SwipeDeclaring {
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        SwipeTable([.downward: .action(.refresh)])
    }

    /// A declared action, without its swipe. The rows' own shelves scroll
    /// natively.
    func performSwipeAction(_ kind: SwipeAction.Kind) -> Bool {
        kind == .refresh && pullIndicator.refreshOnRequest()
    }
}

// MARK: - How it is left (#1144)

extension PlaceProfileViewController: StackScreen {
    /// UIKit's back button and swipe: the page has no gesture of its own.
    var leaving: ScreenLeaving { .nativeBack }
}
