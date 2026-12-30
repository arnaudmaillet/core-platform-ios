import CoreNavigation
import DesignSystem
import ThreadKit
import UIKit

// The conversation's swipes (#1525, #2843, design doc 0018): ← pushes the
// correspondent's profile; → is the stack's back, from anywhere.

extension ConversationThreadViewController: SwipeDeclaring {
    /// Read at each drag: the correspondent can resolve after the screen
    /// opened, and a group, or a channel, has none to push. The pill in the
    /// bar is the way there without the gesture.
    func swipeTable(at origin: CGPoint) -> SwipeTable {
        guard mode == .full, peer.id != nil else { return SwipeTable() }
        return SwipeTable([
            .leftward: .action(SwipeAction(.push, equivalent: .control(peer.name.isEmpty ? "Profile" : peer.name))),
        ])
    }
}

extension ConversationThreadViewController: SwipeContentClaiming {
    /// ⚠️ ONLY ←. Nothing on the thread keeps → from the stack's back today:
    /// over a strip or the composer it leaves, as it always has.
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool {
        slot.interior == .leftward && Self.ownsHorizontalDrag(at: point, in: space, composer: composeBar)
    }

    /// Whether the touch at `point` lands on something that keeps its own horizontal drag: the composer, a text
    /// view (selection), a scroll view that scrolls sideways, or a voice message — its waveform scrubs and its play
    /// button takes the tap, before the screen's swipe (the owner's device check, 2026-11-06).
    static func ownsHorizontalDrag(at point: CGPoint, in view: UIView, composer: UIView) -> Bool {
        guard let hit = view.hitTest(point, with: nil) else { return false }
        for current in sequence(first: hit, next: { $0.superview }) {
            if current === composer || current is UITextView { return true }
            if let voice = current as? ThreadVoiceView, voice.keepsDrag(at: current.convert(point, from: view)) { return true }
            if let scroll = current as? UIScrollView, scroll.contentSize.width > scroll.bounds.width + 1 { return true }
            if current === view { break }
        }
        return false
    }
}

extension ConversationThreadViewController: SwipeStageHosting {
    /// ⚠️ A LEFTWARD SWIPE PUSHES THE PEER'S PROFILE (#1525, the owner
    /// 2026-10-21), following the finger. Whether it may is the table's and
    /// the claims' (`SwipeStageArbiter`); this makes the screen.
    func swipeStage(for direction: SwipeDirection, at origin: CGPoint) -> SwipeStage? {
        guard direction == .leftward, let profile = driver.peerProfileDestination() else { return nil }
        return .push { profile }
    }

    var swipeNavigationController: UINavigationController? { navigationController }

    func swipePushDidEnd(committed: Bool) {}
}

// MARK: - How it is left (#1144)

extension ConversationThreadViewController: StackScreen {
    /// Natively, but for the one the hero flew in (#3229).
    var leaving: ScreenLeaving { self is any FlightDestination ? .ownGesture : .nativeBack }
}
