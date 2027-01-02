import CoreNavigation
import DesignSystem
import UIKit

// The upload flow's swipes (#2843, design doc 0018) and how its steps are left
// (#1144). Pushed, → goes back from anywhere (the owner's decisions 3 and 4);
// what scrolls that way, or owns its drag, keeps it.

// MARK: - The gallery

extension MediaPickerViewController: SwipeDeclaring, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }

    /// The flow's first screen has nothing to go back to. Over the camera it
    /// is pushed: → is the previous album, then the camera.
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        guard isPushed, let pager else { return SwipeTable() }
        return SwipeTable([.rightward: .previousTab(before: pager.activeIndex, titles: albums.map(\.title))])
    }

    var isPushed: Bool { navigationController?.viewControllers.first !== self }

    /// The pager's leading edge, and its turn after the back swipes, for where
    /// this gallery stands.
    func settleSwipes() {
        guard let pager else { return }
        pager.reservesLeadingEdge = isPushed
        guard isPushed else { return }
        backSwipeOrder.apply(to: pager.horizontalPan, in: navigationController)
    }

    /// A finger on the album strip is the strip's.
    func holdBackSwipe(_ isTouching: Bool) { backSwipePause.set(isTouching: isTouching, on: self) }

    /// Over a conversation, a sheet with something picked is not pulled away:
    /// it asks (`UploadNavigationController`, the owner's decision 6).
    func holdSheet() {
        guard let stack = navigationController, stack.modalPresentationStyle != .fullScreen else { return }
        stack.isModalInPresentation = !selection.isEmpty
    }
}

// MARK: - The editor and the last step

extension MediaEditorViewController: SwipeDeclaring, SwipeContentClaiming, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }

    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        SwipeContent.probe(at: point, slot: slot, in: space) != .none
    }
}

extension NewPostViewController: SwipeDeclaring, SwipeContentClaiming, StackScreen {
    var leaving: ScreenLeaving { .nativeBack }
    func swipeTable(at origin: CGPoint) -> SwipeTable { SwipeTable() }

    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        SwipeContent.probe(at: point, slot: slot, in: space) != .none
    }
}
