import DesignSystem
import LaunchArguments
import UIKit

// Swiping between the main tabs (#2821, the owner 2026-12-10, `-tab-swipe`).
//
// ONE CONTRACT FOR EVERY TAB ROOT:
// - a root declares only WHICH WAY IT CAN BE LEFT (`TabSwitchParticipant`):
//   Messages and Profile at both ends of their pager, the map at its right
//   edge strip. It never names the tab beside it: the Chat package would
//   depend on Maps, which the layering forbids;
// - the shell, which owns the tab bar, links it to the previous and the next
//   tab (`TabNeighbours`), and drives the switch (`TabSwitching`,
//   `TabSwitchTransition`);
// - a root's gesture reaches the shell through a `TabSwitchPull`, the same
//   `PagerEndPullTarget` its pager's end-pull already feeds, so the swipe is
//   the pager's OWN pan past its end, with the priority it has over the
//   page's content.

/// `-tab-swipe` (#2821): the swipe ships behind it until the owner's device
/// check; they then decide whether it becomes the default. Off, the roots
/// set no end-pull and the pagers rubber-band past their ends, as before.
public enum TabSwitchFlag {
    public static var isOn: Bool { DebugFlags.isOn("-tab-swipe") }
}

/// A tab root that can be left sideways (#2821): the ends of the screen a
/// swipe leaves it by. A root without one (a guest's Settings) takes no part:
/// the tab bar only.
@MainActor
public protocol TabSwitchParticipant: AnyObject {
    /// `leading`: a rightward swipe past its start; `trailing`: a leftward
    /// swipe past its end.
    var tabSwitchExits: Set<PagerEnd> { get }
}

public extension TabSwitchParticipant where Self: UIViewController {
    /// THE ONE WAY A ROOT JOINS THE SWIPE: what its gesture feeds — its
    /// pager's end-pull (`HorizontalPagerView`, `HeroPagePager`), the map's
    /// edge recogniser (`TabSwitchEdgeRecognizer`). Nil with the swipe off:
    /// the gesture stays as it was. The exits are read at each pull, so a
    /// root that is pushed later, or not yet in its stack, needs nothing
    /// else.
    ///
    /// Everything else is shared, for every root alike: the neighbours come
    /// from the shell's tab order, and `TabSwitchTransition` moves the
    /// screens (the incoming tab appears as it comes in, the corners are laid
    /// over, never clipped, the bar's selection moves at the release).
    func makeTabSwitchPull() -> TabSwitchPull? {
        TabSwitchFlag.isOn ? TabSwitchPull(root: self) : nil
    }
}

/// The shell side of the contract (#2821): given the root a swipe leaves and
/// the end it leaves by, the switch to the tab beside it — or nil (the swipe
/// is off, the root is not a tab's root, or nothing stands that way), and
/// the pager rubber-bands as usual.
@MainActor
public protocol TabSwitching: AnyObject {
    func tabSwitch(from root: UIViewController, end: PagerEnd) -> (any PagerEndPullTarget)?
}

/// The neighbours of a tab, from the tab bar's order alone (#2821): leading =
/// the previous tab, trailing = the next, nil at the ends. A neighbour that
/// takes no part (a guest's Settings) is nil too: Map ↔ Settings goes
/// through the tab bar only. Reordering the tabs, or adding one, touches no
/// screen. Pure, for tests.
public enum TabNeighbours {
    public static func neighbour<Tab: Equatable>(
        of tab: Tab, end: PagerEnd, order: [Tab], participates: (Tab) -> Bool
    ) -> Tab? {
        guard let index = order.firstIndex(of: tab) else { return nil }
        let next = end == .leading ? index - 1 : index + 1
        guard order.indices.contains(next) else { return nil }
        let neighbour = order[next]
        return participates(neighbour) ? neighbour : nil
    }
}

/// What a tab root's gestures feed (#2821): a `PagerEndPullTarget` that finds
/// the shell up the responder chain when a pull starts, and forwards the pull
/// to the switch it answers. Owned by the root, set as its pager's
/// `endPullTarget` (the map's edge recogniser feeds it too).
///
/// The shell is looked up at each pull, never kept: the root may not be in a
/// window when it builds this, and a pushed screen above it is not a root.
@MainActor
public final class TabSwitchPull: PagerEndPullTarget {
    private weak var root: UIViewController?
    private var underWay: (any PagerEndPullTarget)?

    public init(root: UIViewController) {
        self.root = root
    }

    /// Whether a pull is being forwarded.
    public var isSwitching: Bool { underWay != nil }

    public func beginEndPull(_ end: PagerEnd) -> Bool {
        guard underWay == nil, let root, root.view.window != nil,
              let exits = (root as? any TabSwitchParticipant)?.tabSwitchExits, exits.contains(end),
              let shell = root.firstController(as: (any TabSwitching).self),
              let target = shell.tabSwitch(from: root, end: end),
              target.beginEndPull(end)
        else { return false }
        underWay = target
        return true
    }

    public func updateEndPull(_ end: PagerEnd, distance: CGFloat) {
        underWay?.updateEndPull(end, distance: distance)
    }

    public func endEndPull(_ end: PagerEnd, velocity: CGFloat) {
        let target = underWay
        underWay = nil
        target?.endEndPull(end, velocity: velocity)
    }

    public func cancelEndPull(_ end: PagerEnd) {
        let target = underWay
        underWay = nil
        target?.cancelEndPull(end)
    }
}
