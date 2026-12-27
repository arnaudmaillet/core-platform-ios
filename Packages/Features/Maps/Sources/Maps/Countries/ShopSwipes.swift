import CoreNavigation
import DesignSystem
import UIKit

// The Shop's two screens: how they are left (#1144), and their swipes (#2843,
// design doc 0018). Nothing of their own: pushed, the container's back answers
// from anywhere. A shelf keeps its drag by its own rule, as content does
// (`ShopShelfRowScrollView.keepsDrag`): past its first card, → scrolls it back.

extension ShopStorefrontViewController: SwipeDeclaring, StackScreen {
    public var leaving: ScreenLeaving { .nativeBack }
    public func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}

extension CountryShopViewController: SwipeDeclaring, StackScreen {
    public var leaving: ScreenLeaving { .nativeBack }
    public func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }
}
