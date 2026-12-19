import DesignSystem
import UIKit

public extension SwipeContent {
    /// The content input for a drag in `slot` starting at `point`, in
    /// `space`'s coordinates (the screen's view): what the content under the
    /// finger does with a drag that way.
    ///
    /// The screen's claim comes first (a list row's native swipe, which no
    /// walk can see), then the ONE hit-test walk the tab pager yields by
    /// (`DragContentWalk`), from the view under the finger up to `space`.
    /// The slot's direction gives the walk its axis and sign: an edge slot
    /// asks as its interior slot.
    @MainActor
    static func probe(
        at point: CGPoint, slot: SwipeSlot, in space: UIView, claimer: (any SwipeContentClaiming)? = nil
    ) -> SwipeContent {
        if isClaimed(at: point, slot: slot, in: space, claimer: claimer) { return .owns }
        guard let hit = space.hitTest(point, with: nil) else { return .none }
        let drag = Self.drag(for: slot)
        switch DragContentWalk.hold(under: hit, within: space, velocity: drag.velocity, axis: drag.axis) {
        case .owns: return .owns
        case .scrolls: return .scrolls
        case nil: return isDraggedControl(hit, within: space) ? .owns : .none
        }
    }

    /// Whether content claims a drag in `slot` starting at `point` (in
    /// `space`'s coordinates): the screen's claimer, then — from the view
    /// under the finger up to `space` — a view, or a recogniser on one, that
    /// declares the claim (`SwipeContentClaiming`): a comment's reply swipe
    /// (#3043). A claimed drag is the content's: the screen's stages and its
    /// container never see it.
    @MainActor
    static func isClaimed(
        at point: CGPoint, slot: SwipeSlot, in space: UIView, claimer: (any SwipeContentClaiming)? = nil
    ) -> Bool {
        if claimer?.claimsSwipe(slot, at: point, in: space) == true { return true }
        var node = space.hitTest(point, with: nil)
        while let current = node, current !== space {
            if let claiming = current as? SwipeContentClaiming, claiming.claimsSwipe(slot, at: point, in: space) {
                return true
            }
            for recognizer in current.gestureRecognizers ?? [] where recognizer.isEnabled {
                if let claiming = recognizer as? SwipeContentClaiming,
                   claiming.claimsSwipe(slot, at: point, in: space) {
                    return true
                }
            }
            node = current.superview
        }
        return false
    }

    /// Whether `view`, or an ancestor below `space`, is a system control a
    /// finger drags: a switch flicked sideways, a slider (0018: "a slider"
    /// owns its drag). They track touches themselves, so no walk declares
    /// them; a swipe that began on one is the control's, never the screen's.
    @MainActor
    private static func isDraggedControl(_ view: UIView, within space: UIView) -> Bool {
        var node: UIView? = view
        while let current = node, current !== space {
            if current is UISwitch || current is UISlider { return true }
            node = current.superview
        }
        return false
    }

    /// A unit velocity in `slot`'s direction, and its axis, for the walk.
    ///
    /// ⚠️ LEFT-TO-RIGHT TERMS: the walk reads physical scroll offsets, and a
    /// slot is in reading terms. Mirroring them for right-to-left is left for
    /// the day the app supports it (0018's non-goals).
    private static func drag(for slot: SwipeSlot) -> (velocity: CGPoint, axis: DragContentWalk.Axis) {
        switch slot.interior {
        case .leftward: (CGPoint(x: -1, y: 0), .horizontal)
        case .rightward: (CGPoint(x: 1, y: 0), .horizontal)
        case .upward: (CGPoint(x: 0, y: -1), .vertical)
        default: (CGPoint(x: 0, y: 1), .vertical)
        }
    }
}
