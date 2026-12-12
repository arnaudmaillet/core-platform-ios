import DesignSystem
import UIKit

// THE SWIPE CONTRACT (design doc 0018, epic #2840).
//
// A screen declares ONE swipe table: for each slot, an action, `passThrough`
// or `block`. One pure resolver (`SwipeResolver`) turns a drag's slot, the
// content under the finger, that table and the container's answer into one
// winner. Every recogniser that carries an action — UIKit's pops included,
// through the delegates we already hold — begins only when the resolution
// names its action. Native gestures are deferred to, never rebuilt.
//
// ⚠️ A TABLE IS READ WHEN A DRAG BEGINS, NEVER CACHED: a pager page, an edit
// mode or a flag changes it. It is a computed value and must not lay out.

/// Where a drag starts and which way it goes, in reading terms: leading and
/// trailing, not left and right, so a right-to-left layout mirrors them.
///
/// ← from the leading edge and → from the trailing edge cannot be drawn (the
/// finger leaves the glass at once): they fold into the interior slot of
/// their direction, as does a vertical drag from an edge strip. The top and
/// bottom edges are the system's and have no slot.
public enum SwipeSlot: CaseIterable, Hashable, Sendable {
    /// → from the leading strip.
    case fromLeadingEdge
    /// ← from the trailing strip.
    case fromTrailingEdge
    /// ← from the interior: towards the leading edge.
    case leftward
    /// → from the interior: towards the trailing edge.
    case rightward
    /// The finger moves up.
    case upward
    /// The finger moves down.
    case downward

    /// Whether the slot starts in an edge strip.
    public var isEdge: Bool {
        self == .fromLeadingEdge || self == .fromTrailingEdge
    }

    /// The interior slot of the slot's direction: an edge slot that passes
    /// through is read there (the owner's rule).
    public var interior: SwipeSlot {
        switch self {
        case .fromLeadingEdge: .rightward
        case .fromTrailingEdge: .leftward
        case .leftward, .rightward, .upward, .downward: self
        }
    }

    /// Whether the slot's direction is horizontal.
    public var isHorizontal: Bool {
        interior == .leftward || interior == .rightward
    }

    /// The slot of a drag that began at `origin` (in the screen's view, whose
    /// bounds are `bounds`) moving at `velocity`, or nil for a drag with no
    /// direction yet.
    ///
    /// The axis is the velocity's larger component, a tie vertical, as
    /// `SwipeStageArbiter` reads it. Both strips are 28 pt
    /// (`PagedScreenDismissalPolicy.edgeZone`, the owner 2026-12-11, Q3); a
    /// screen whose trailing column is its edge declares the wider strip
    /// (`trailingEdgeZone`, 44 pt): the full-screen post alone.
    ///
    /// ⚠️ `origin` IS THE DRAG'S START (location minus translation), as every
    /// edge strip here measures it: by the time a recogniser asks, the finger
    /// is past the strip it started in.
    public static func classify(
        origin: CGPoint,
        velocity: CGPoint,
        bounds: CGRect,
        layoutDirection: UIUserInterfaceLayoutDirection,
        trailingEdgeWidth: CGFloat = PagedScreenDismissalPolicy.edgeZone
    ) -> SwipeSlot? {
        let horizontalSpeed = abs(velocity.x)
        let verticalSpeed = abs(velocity.y)
        guard horizontalSpeed > verticalSpeed else {
            if velocity.y == 0 { return nil }
            return velocity.y < 0 ? .upward : .downward
        }
        let isRightToLeft = layoutDirection == .rightToLeft
        let towardsLeading = isRightToLeft ? velocity.x > 0 : velocity.x < 0
        let fromLeft = origin.x - bounds.minX
        let fromRight = bounds.maxX - origin.x
        let fromLeading = isRightToLeft ? fromRight : fromLeft
        let fromTrailing = isRightToLeft ? fromLeft : fromRight
        if towardsLeading {
            return fromTrailing <= trailingEdgeWidth ? .fromTrailingEdge : .leftward
        }
        return fromLeading <= PagedScreenDismissalPolicy.edgeZone ? .fromLeadingEdge : .rightward
    }
}

/// What a slot of a screen's table says.
public enum SwipeAnswer: Equatable, Sendable {
    /// The screen's own action for the slot.
    case action(SwipeAction)
    /// The default: the next level takes it.
    case passThrough
    /// Consumed: nothing below gets it. The reason shows in the overlay.
    case block(reason: String)
}

/// A screen action a swipe performs, with the way to reach it without the
/// gesture.
///
/// ⚠️ NO INITIALIZER WITHOUT AN EQUIVALENT, AND NO `none` EQUIVALENT: a
/// gesture-only action does not compile (decision 7). Content is not an
/// action — a carousel, a map pan or a scrub scrolls natively, and VoiceOver's
/// own scrolling stands for it — so content needs none.
public struct SwipeAction: Equatable, Sendable {
    /// A previous or next step: a tab, a page.
    public enum Step: Hashable, Sendable {
        case previous
        case next
    }

    /// What the swipe does. Verbs only: a feature never names another
    /// screen (ADR 0002).
    public enum Kind: Equatable, Sendable {
        case back
        case close
        case switchTab(Step)
        case page(Step)
        case refresh
        /// Step 3 (#2843): executed by `SwipeStageArbiter`.
        case openPanel
        case closePanel
        case push
    }

    public let kind: Kind
    public let equivalent: SwipeEquivalent

    public init(_ kind: Kind, equivalent: SwipeEquivalent) {
        self.kind = kind
        self.equivalent = equivalent
    }
}

/// The way to reach a swipe's action without the gesture.
public enum SwipeEquivalent: Equatable, Sendable {
    /// UIKit's back button.
    case backButton
    /// The tab bar.
    case tabBar
    /// A visible button or menu item, by its accessibility label.
    case control(String)
    /// A VoiceOver custom action, by name.
    case accessibilityAction(String)
    /// VoiceOver's escape (the two-finger Z).
    case accessibilityEscape
}

/// A screen's swipe table: every slot `.passThrough` unless set. Only the
/// slots that say something are stored, so two tables that answer alike
/// are equal.
public struct SwipeTable: Equatable, Sendable {
    private var answers: [SwipeSlot: SwipeAnswer]

    /// Every slot passes through.
    public init() {
        answers = [:]
    }

    /// The given slots set, every other passing through.
    public init(_ answers: [SwipeSlot: SwipeAnswer]) {
        self.answers = answers.filter { $0.value != .passThrough }
    }

    public subscript(slot: SwipeSlot) -> SwipeAnswer {
        get { answers[slot] ?? .passThrough }
        set { answers[slot] = newValue == .passThrough ? nil : newValue }
    }

    /// The rules a table breaks where it stands, empty when none. The DEBUG
    /// check of each adopter fails a table that breaks one.
    public func violations(at place: SwipeContext.Place) -> [SwipeTableViolation] {
        var found: [SwipeTableViolation] = []
        if place == .pushed, self[.fromLeadingEdge] != .passThrough {
            found.append(.setsPushedLeadingEdge)
        }
        if place == .tabRoot {
            for slot in SwipeSlot.allCases where slot.isHorizontal {
                if case .action(let action) = self[slot], action.kind == .openPanel {
                    found.append(.opensPanelOnTabRoot(slot))
                }
            }
        }
        return found
    }
}

public extension SwipeTable {
    /// The table, once the DEBUG check of the rules it must keep where it
    /// stands has passed (`violations(at:)`): a DEBUG build stops at the
    /// first drag that reads a table breaking one. Every adopter's gate reads
    /// tables through it.
    func checked(at place: SwipeContext.Place) -> SwipeTable {
        #if DEBUG
        let found = violations(at: place)
        assert(found.isEmpty, "a swipe table breaks \(found) where it stands (\(place))")
        #endif
        return self
    }
}

/// A rule of the grammar a swipe table breaks.
public enum SwipeTableViolation: Equatable, Sendable {
    /// Fixed rule F1: a pushed screen's leading edge is back, and the table
    /// is not read there. A table that sets it states something false.
    case setsPushedLeadingEdge
    /// Decision 11: no swipe opens a panel that a tab swipe could own — the
    /// drawer opens by the bell only.
    case opensPanelOnTabRoot(SwipeSlot)
}

/// A screen that declares its swipes.
@MainActor
public protocol SwipeDeclaring: AnyObject {
    /// Read when a drag begins: never cached, so a pager page, an edit mode or
    /// a flag changes it. Cheap: no layout. `origin` is in the screen's view,
    /// for a screen whose table differs by region.
    func swipeTable(at origin: CGPoint) -> SwipeTable
}

/// A screen whose own content takes a drag that a hit-test walk cannot see:
/// a list row's native swipe actions. Such content OWNS the drag (it keeps
/// even an edge).
@MainActor
public protocol SwipeContentClaiming: AnyObject {
    /// Whether the screen's content takes a drag in `slot` starting at
    /// `point`, in `space`'s coordinates.
    func claimsSwipe(_ slot: SwipeSlot, at point: CGPoint, in space: UIView) -> Bool
}
