import CoreNavigation
import DesignSystem
import Transitions
import UIKit

// The wallet's sheet: its swipes (#2843, design doc 0018), and how its pushed
// screens are left (#1144). Nothing of their own: at the root, ↓ is the
// sheet's; pushed, the container's back answers from anywhere, by the one
// back policy the stack adopts (the owner's decision 3).

extension WalletSheetViewController: SwipeDeclaring {
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}

extension WalletHistoryViewController: SwipeDeclaring, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}

extension WalletStakesViewController: SwipeDeclaring, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}

extension WalletHowItWorksViewController: SwipeDeclaring, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}
