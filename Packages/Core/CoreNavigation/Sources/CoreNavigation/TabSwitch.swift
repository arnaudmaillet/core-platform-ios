import DesignSystem
import LaunchArguments
import UIKit

// Swiping between the main tabs (#2821, the owner 2026-12-10, `-tab-swipe`),
// on the swipe contract since #2842 (design doc 0018).
//
// ONE CONTRACT FOR EVERY TAB ROOT:
// - a root DECLARES ITS SWIPES (`SwipeDeclaring`): what each slot does on it,
//   or `passThrough`. It never names the tab beside it: the Chat package
//   would depend on Maps, which the layering forbids;
// - the shell, which owns the tab bar, is the root's container: it says
//   whether the switch is available and which way a tab stands
//   (`TabSwitching.tabSwitchContext`, from `TabNeighbours`), and drives the
//   switch (`TabSwitchTransition`);
// - `SwipeResolver` decides, at the pull's start: the switch begins only
//   when the resolution names `switchTab` that way. With no tab beside,
//   nothing answers and the content's own rubber band shows (the owner,
//   2026-12-11, 0018 Q4) — never the screen alone on black;
// - a root's gesture reaches the shell through a `TabSwitchPull`, the same
//   `PagerEndPullTarget` its pager's end-pull already feeds, so the swipe is
//   the pager's OWN pan past its end, with the priority it has over the
//   page's content. A root with no pager joins from its whole surface
//   (`installTabSwitchSurface`, a guest's Settings, 0018 Q5); the map from
//   its right edge strip (`TabSwitchEdgeRecognizer`).

/// `-tab-swipe` (#2821): the swipe ships behind it until the owner's device
/// check; they then decide whether it becomes the default. Off, the roots
/// set no end-pull and the pagers rubber-band past their ends, as before.
public enum TabSwitchFlag {
    public static var isOn: Bool { DebugFlags.isOn("-tab-swipe") }
}

/// ⚠️ THE CONTRACT BEFORE #2842, KEPT AS A THIN ADAPTER FOR THE MAP ALONE: a
/// tab root that lists the ends it can be left by. The map's code is being
/// rewritten elsewhere; once it declares its table (`SwipeDeclaring`: its
/// trailing edge `switchTab(.next)`, its interior the canvas's block, 0018
/// § Step 2's tables), this protocol and `SwipeTable.tabSwitchExits` go.
/// Every other root declares a table.
@MainActor
public protocol TabSwitchParticipant: AnyObject {
    /// `leading`: a rightward swipe past its start; `trailing`: a leftward
    /// swipe past its end.
    var tabSwitchExits: Set<PagerEnd> { get }
}

public extension SwipeTable {
    /// The table a `TabSwitchParticipant` stands for: an end it is not left
    /// by is blocked, the others pass through to the shell.
    static func tabSwitchExits(_ exits: Set<PagerEnd>) -> SwipeTable {
        var table = SwipeTable()
        for end in [PagerEnd.leading, .trailing] where !exits.contains(end) {
            table[end.slot(fromEdge: false)] = .block(reason: "not an exit of this root")
            table[end.slot(fromEdge: true)] = .block(reason: "not an exit of this root")
        }
        return table
    }
}

public extension PagerEnd {
    /// The tab a pull past this end reaches: the previous one before the
    /// first page, the next one past the last.
    var tabStep: SwipeAction.Step {
        self == .leading ? .previous : .next
    }

    /// The slot of a pull past this end: a rightward drag past the leading
    /// end, a leftward one past the trailing end; from the edge strip, or
    /// from the interior (a pager's end-pull).
    func slot(fromEdge: Bool) -> SwipeSlot {
        switch (self, fromEdge) {
        case (.leading, false): .rightward
        case (.leading, true): .fromLeadingEdge
        case (.trailing, false): .leftward
        case (.trailing, true): .fromTrailingEdge
        }
    }

    /// The end a horizontal slot pulls past, nil for a vertical one.
    init?(pulling slot: SwipeSlot) {
        switch slot.interior {
        case .rightward: self = .leading
        case .leftward: self = .trailing
        default: return nil
        }
    }
}

/// The tab roots' side of the contract: which tab root takes part, and the
/// table it answers with.
@MainActor
public enum TabSwitchRoots {
    /// The table `root` declares at `origin` — its own, or the map's adapter
    /// — or nil: it takes no part, and the tab beside it is reached by the
    /// tab bar only.
    public static func table(of root: UIViewController, at origin: CGPoint) -> SwipeTable? {
        if let declaring = root as? any SwipeDeclaring { return declaring.swipeTable(at: origin).checked(at: .tabRoot) }
        if let participant = root as? any TabSwitchParticipant, !participant.tabSwitchExits.isEmpty {
            return .tabSwitchExits(participant.tabSwitchExits)
        }
        return nil
    }

    /// Whether a tab's root takes part: it declares its swipes.
    public static func participates(_ root: UIViewController) -> Bool {
        table(of: root, at: .zero) != nil
    }
}

public extension UIViewController {
    /// THE ONE WAY A ROOT JOINS THE SWIPE: what its gesture feeds — its
    /// pager's end-pull (`HorizontalPagerView`, `HeroPagePager`), the map's
    /// edge recogniser and a surface's (`TabSwitchEdgeRecognizer`). Nil with
    /// the swipe off: the gesture stays as it was. The table is read at each
    /// pull, so a root that is pushed later, or not yet in its stack, needs
    /// nothing else.
    ///
    /// Everything else is shared, for every root alike: the neighbours come
    /// from the shell's tab order, and `TabSwitchTransition` moves the
    /// screens (the incoming tab appears as it comes in, the corners are laid
    /// over, never clipped, the bar's selection moves at the release).
    func makeTabSwitchPull() -> TabSwitchPull? {
        TabSwitchFlag.isOn ? TabSwitchPull(root: self) : nil
    }
}

/// The shell side of the contract (#2821, #2842): the tab roots' container.
@MainActor
public protocol TabSwitching: AnyObject {
    /// The container's answer for `root` (`place` `.tabRoot`): the switch
    /// unavailable — the swipe off, something presented, a switch under way,
    /// `root` not its tab's shown root — or available, with the steps a tab
    /// stands at.
    func tabSwitchContext(for root: UIViewController) -> SwipeContext
    /// The switch to the tab beside `root` past `end`, once the resolver
    /// named it — or nil if it cannot start after all.
    func tabSwitch(from root: UIViewController, end: PagerEnd) -> (any PagerEndPullTarget)?
}

/// The neighbours of a tab, from the tab bar's order alone (#2821): leading =
/// the previous tab, trailing = the next, nil at the ends. A neighbour that
/// takes no part is nil too: it is reached by the tab bar only. Reordering
/// the tabs, or adding one, touches no screen. Pure, for tests.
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

    /// The steps at which a tab stands beside `tab`: the shell's
    /// `SwipeContext.TabSwitchAnswer`.
    public static func steps<Tab: Equatable>(
        of tab: Tab, order: [Tab], participates: (Tab) -> Bool
    ) -> Set<SwipeAction.Step> {
        Set([PagerEnd.leading, .trailing].compactMap { end in
            neighbour(of: tab, end: end, order: order, participates: participates).map { _ in end.tabStep }
        })
    }
}

/// What a tab root's gestures feed (#2821): a `PagerEndPullTarget` that finds
/// the shell up the responder chain when a pull starts, asks the resolver,
/// and forwards the pull to the switch the shell answers. Owned by the root,
/// set as its pager's `endPullTarget` (the edge and surface recognisers feed
/// it too).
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

    /// The root's view, the space a pull's origin is given in.
    public var rootView: UIView? { root?.viewIfLoaded }

    /// A pager's end-pull: the pager has no travel left that way, so nothing
    /// under the finger scrolls, and the drag is its direction's interior
    /// slot. An end-pull has no origin of its own: step 2's tables do not
    /// differ by region, and the root's centre stands for it.
    public func beginEndPull(_ end: PagerEnd) -> Bool {
        beginPull(end, slot: end.slot(fromEdge: false), content: .none, origin: nil)
    }

    /// A pull past `end` from a drag in `slot` that began at `origin` (in the
    /// root's view; nil: its centre), over `content`: begins when the
    /// resolver names `switchTab` that way and the shell starts it.
    public func beginPull(_ end: PagerEnd, slot: SwipeSlot, content: SwipeContent, origin: CGPoint?) -> Bool {
        guard underWay == nil, let root, root.view.window != nil,
              let shell = root.firstController(as: (any TabSwitching).self)
        else { return false }
        let point = origin ?? CGPoint(x: root.view.bounds.midX, y: root.view.bounds.midY)
        guard let table = TabSwitchRoots.table(of: root, at: point) else { return false }
        let resolution = SwipeResolver.resolve(
            slot, content: content, screen: table, context: shell.tabSwitchContext(for: root)
        )
        SwipeTrace.log("tab switch", slot: slot, resolution: resolution)
        guard resolution.winner == .action(.switchTab(end.tabStep)),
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
