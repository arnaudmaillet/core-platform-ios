import CoreNavigation
import Transitions
import UIKit

/// A channel's thread opened out of its marker on the map (#3229): the thread,
/// flown by the hero as a text post's page is.
///
/// ⚠️ A CLASS OF ITS OWN, so that no other conversation is a flight's
/// destination: the tab bar's policy, the playback's share of the screen and
/// the stack's back swipe all read that off the type, and a thread opened from
/// Messages keeps every one of its answers.
final class ChannelFlownThreadViewController: ConversationThreadViewController {
    private let root = ZoomStageView()
    private lazy var page = ZoomRidingPage(view: root)

    override func loadView() { view = root }
}

extension ChannelFlownThreadViewController: ZoomTransitionDestination {
    // It covers the dock itself: `hidesBottomBarWhenPushed` does not follow a
    // close under the finger (`MapsViewController.presentSnapFeed`).
    var concealsAppTabBar: Bool { true }

    func zoomTargetFrame(in container: UICoordinateSpace) -> CGRect {
        view.convert(view.bounds, to: container)
    }

    func zoomFlightChrome() -> UIView? { nil }

    // MARK: The page of words

    func zoomWordsGround() -> UIColor? { view.backgroundColor }

    var zoomGrabCarriesLiveInterface: Bool { true }

    func setZoomDismissState(_ state: ZoomDismissState) {
        // The keyboard belongs to the screen, not to the page under the finger.
        if !page.isRiding { view.endEditing(true) }
        page.ride(state)
    }

    func setZoomWordsOpacity(_ opacity: CGFloat) -> Bool { page.setOpacity(opacity) }

    func animateZoomWords(_ fade: CAKeyframeAnimation?) { page.animateOpacity(fade) }

    /// The page is never stood in for: riding, it stays, at its own opacity.
    func setZoomContentHidden(_ hidden: Bool) {
        guard !page.isRiding else { return }
        view.alpha = hidden ? 0 : 1
    }

    func zoomTransitionDidEnd() { page.end() }

    // MARK: The grab

    var isReadyForInteractiveDismissal: Bool { true }

    /// A pull down is the history's, which scrolls — unless it is veiled
    /// (#3053): nothing scrolls there, and the pull closes as a post's does.
    func zoomVerticalDismissalPermitted(at location: CGPoint, in view: UIView) -> Bool {
        group?.channelCard != nil
    }

    func setContentScrollEnabled(_ enabled: Bool) { collectionView.isScrollEnabled = enabled }
}
